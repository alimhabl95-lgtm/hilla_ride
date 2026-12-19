const { isWithinBoundary, distanceKm } = require("./geo");
const { assertCustomerCanBook } = require("./service_area_gate");
const { assertClientVersionAllowed, readAppConfig } = require("./app_version_gate");
const {
  assertDriverBuildAllowed,
  isDriverBuildBlocked,
} = require("./driver_version_gate");
const bundledAreas = require("./data/five_area_boundaries.json");
const { pointInsideSub } = require("./driver_work_area");
const { isDriverDispatchEligible } = require("./driver_dispatch_freshness");
const { applyDriverCancellationPenalty } = require("./driver_cancellation_penalty");
const { planDriverCancel } = require("./ride_redistribute");
const {
  applyDriverAction,
  applyDriverActions,
  resolveCustomerCancel,
} = require("./ride_offline_sync");
const {
  resolvePrivateTestingMode,
  privateTestingStamp,
  restrictOfferCandidates,
  privateTestingAcceptAllowed,
  skipsCommercialAccounting,
} = require("./private_testing");
const {
  normalizeConfig: normalizeFareEscalation,
  featureCanRun: fareEscalationCanRun,
  consentDecision: fareEscalationConsent,
  escalationDecision: fareEscalationDecision,
  commissionSettlement: fareEscalationSettlement,
} = require("./fare_escalation");
const {
  acceptanceMonitoringFields,
  cancellationMonitoringFields,
  customerBookingLocationFields,
} = require("./ride_monitoring");
const {
  quoteFareFromDistanceKm,
  quoteDistanceKm,
  resolveMaxTripDistanceKm,
  pricingCategory,
  DEFAULT_MAX_TRIP_KM,
} = require("./fare_quote");
const { noteCustomerRideRequested } = require("./inactive_followup_runtime");
const { createdAtMillis } = require("./ride_request_expiry");
const { promoConfigFromDoc, promoDiscountFor } = require("./promo_math");
const { VERSION: REFERRAL_VERSION, bookingKey, bookingFingerprint, parseReferralFare } = require("./referrals");
const { prepareReferralSettlement } = require("./referral_settlement");
const {
  campaignOwnsCustomerFreeRide,
  loyaltyCyclesOwed,
} = require("./promotions");
const {
  createCampaignOps,
  discountForFare,
  eligibility,
  campaignForMath,
  customerPays,
  countCompletedPaidRides,
  MIN_BUILD: PROMOTIONAL_MIN_BUILD,
} = require("./promotional_campaigns");

/**
 * Server-authoritative ride lifecycle mutations.
 */
function createRidesModule({
  admin,
  functions,
  assertAdminPermissionAny,
  sendToToken,
  promotionsRuntime,
  rewardsRuntime,
  referrals,
  referralWalletConfig,
}) {
  const db = () => admin.firestore();

  async function readPrivateTestingMode() {
    try {
      const snap = await db().collection("config").doc("privateTesting").get();
      return resolvePrivateTestingMode(snap.exists ? snap.data() : null, Date.now());
    } catch (error) {
      functions.logger.warn("private testing config unreadable", {
        message: error && error.message ? error.message : String(error),
      });
      return resolvePrivateTestingMode(null, Date.now());
    }
  }

  const campaignOps = createCampaignOps({ admin, functions });
  const FieldValue = admin.firestore.FieldValue;

  function driverOfflinePatch(original, next) {
    const patch = {};
    if (String(next.status || "") !== String(original.status || "")) {
      patch.status = next.status;
    }
    if (next.driverArrivedAtPickupAt && !original.driverArrivedAtPickupAt) {
      patch.driverArrivedAtPickupAt = FieldValue.serverTimestamp();
    }
    if (next.startedAt && !original.startedAt) {
      patch.startedAt = FieldValue.serverTimestamp();
    }
    if (next.endedAt && !original.endedAt) {
      patch.endedAt = FieldValue.serverTimestamp();
    }
    if (String(original.status || "") === "cancelled" &&
        next.status && next.status !== "cancelled") {
      patch.cancelledAt = FieldValue.delete();
      patch.cancelledBy = FieldValue.delete();
      patch.cancelReason = FieldValue.delete();
    }
    return patch;
  }

  function driverStatusForRide(status) {
    if (status === "accepted") return "atPickup";
    if (status === "inProgress" || status === "awaitingCashPayment") return "onTrip";
    if (status === "completed") return "available";
    return "";
  }

  /** Global + optional per-subdistrict platform commission percent (0–100). */
  async function resolveCommissionPercent(subDistrictId, { tx } = {}) {
    const { resolveStoredPlatformPercent } = require("./commission_config");
    const commissionRef = db().collection("config").doc("commission");
    const commissionDoc = tx ? await tx.get(commissionRef) : await commissionRef.get();
    let percent = resolveStoredPlatformPercent(commissionDoc.data() || {});
    const subId = String(subDistrictId || "").trim();
    if (subId) {
      const subRef = db().collection("serviceSubDistricts").doc(subId);
      const subSnap = tx ? await tx.get(subRef) : await subRef.get();
      if (subSnap.exists) {
        const sub = subSnap.data() || {};
        if (
          sub.useGlobalCommission === false &&
          Number.isFinite(Number(sub.commissionPercent))
        ) {
          percent = Number(sub.commissionPercent);
        }
      }
    }
    return Math.min(100, Math.max(0, percent));
  }

  function commissionFromFare(fareIqd, commissionPercent) {
    const fare = Math.max(0, Math.trunc(Number(fareIqd) || 0));
    const percent = Math.min(100, Math.max(0, Number(commissionPercent) || 0));
    const platformCommissionIqd = Math.round((fare * percent) / 100);
    return {
      commissionPercent: percent,
      platformCommissionIqd,
      driverEarningsIqd: Math.max(0, fare - platformCommissionIqd),
    };
  }

  function rideCommissionSplit(ride, fare, commissionPercent, referralRide) {
    const settled = fareEscalationSettlement(
      ride,
      commissionPercent,
      commissionFromFare,
    );
    if (settled) return settled;
    return {
      blocked: false,
      ...commissionFromFare(
        referralRide ? ride.originalFareIqd : fare,
        commissionPercent,
      ),
    };
  }

  /**
   * Soft area check for booking — selected ناحية (+ buffer), or any active
   * ناحية in the same district. Avoid unique/nearest rejects when Admin
   * circles overlap (common for الشوملي / مركز الهاشمية).
   */
  async function assertWithinServiceArea({
    districtId,
    subDistrictId,
    pickup,
    destination,
    legacyClient = false,
  }) {
    if (!subDistrictId) return;
    const subSnap = await db().collection("serviceSubDistricts").doc(subDistrictId).get();
    const knownArea = (bundledAreas.areas || []).some((area) => area.id === subDistrictId);
    if (!subSnap.exists && !knownArea) {
      throw new functions.https.HttpsError("failed-precondition", "area_inactive");
    }
    const sub = subSnap.exists
      ? (subSnap.data() || {})
      : { districtId: "hashimiya", provinceId: "babil", countryId: "iq", status: "active" };
    if (String(sub.status || "inactive") !== "active") {
      throw new functions.https.HttpsError("failed-precondition", "area_inactive");
    }
    const provinceId = String(sub.provinceId || "").trim();
    const countryId = String(sub.countryId || "iq").trim();
    const resolvedDistrictId = String(districtId || sub.districtId || "").trim();
    const [provinceSnap, countrySnap, districtSnap] = await Promise.all([
      provinceId
        ? db().collection("serviceProvinces").doc(provinceId).get()
        : Promise.resolve(null),
      countryId
        ? db().collection("serviceCountries").doc(countryId).get()
        : Promise.resolve(null),
      resolvedDistrictId
        ? db().collection("serviceDistricts").doc(resolvedDistrictId).get()
        : Promise.resolve(null),
    ]);
    const parentOff = (snap) =>
      snap && (!snap.exists || String(snap.data()?.status || "") !== "active");
    if (parentOff(provinceSnap) || parentOff(countrySnap) || parentOff(districtSnap)) {
      throw new functions.https.HttpsError("failed-precondition", "area_inactive");
    }
    const selected = {
      center: { lat: Number(sub.latitude) || 0, lng: Number(sub.longitude) || 0 },
      radiusKm: Number(sub.searchRadiusKm) || 18,
      boundary: Array.isArray(sub.boundary) ? sub.boundary : undefined,
    };

    function pointAllowed(point, usePolygon) {
      if (usePolygon && selected.boundary && selected.boundary.length >= 3) {
        return isWithinBoundary(point, selected.center, selected.radiusKm, selected.boundary);
      }
      const radius = Number(selected.radiusKm) || 18;
      return distanceKm(selected.center, point) <= radius + 2;
    }

    const points = legacyClient ? [pickup, destination] : [pickup];
    for (const point of points) {
      if (!point) continue;
      // Published apps keep the radius check they already use. A stored
      // polygon must not start rejecting those bookings.
      if (legacyClient) {
        if (!pointAllowed(point, false)) {
          throw new functions.https.HttpsError("failed-precondition", "outside_area");
        }
        continue;
      }
      if (!(selected.boundary && selected.boundary.length >= 3)) continue;
      if (!pointAllowed(point, true)) {
        throw new functions.https.HttpsError("failed-precondition", "outside_area");
      }
    }
  }

  function haversineKm(lat1, lng1, lat2, lng2) {
    const toRad = (d) => (d * Math.PI) / 180;
    const R = 6371;
    const dLat = toRad(lat2 - lat1);
    const dLng = toRad(lng2 - lng1);
    const a =
      Math.sin(dLat / 2) ** 2 +
      Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
    return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  }

  const DEFAULT_PRICING = {
    maxDistanceKm: DEFAULT_MAX_TRIP_KM,
    brackets: [
      { minKm: 0, maxKm: 1.25, priceIqd: 1000 },
      { minKm: 1.26, maxKm: 2.0, priceIqd: 2000 },
      { minKm: 2.01, maxKm: 3.5, priceIqd: 3000 },
      { minKm: 3.51, maxKm: 5.0, priceIqd: 5000 },
    ],
  };

  async function resolveActiveAreaId(lat, lng) {
    try {
      const snap = await db()
        .collection("serviceSubDistricts")
        .where("status", "==", "active")
        .limit(30)
        .get();
      for (const doc of snap.docs) {
        if (pointInsideSub(doc.data() || {}, lat, lng)) return doc.id;
      }
    } catch (_) {
      return "";
    }
    return "";
  }

  async function loadCrossAreaPricing(pickupSubDistrictId, destinationSubDistrictId) {
    const sub = String(pickupSubDistrictId || "").trim();
    const dest = String(destinationSubDistrictId || "").trim();
    const ids = [];
    if (sub && dest && sub !== dest) ids.push(`cross_area_pricing_${sub}_to_${dest}`);
    if (sub) ids.push(`cross_area_pricing_${sub}`);
    ids.push("cross_area_pricing");
    for (const id of ids) {
      const snap = await db().collection("config").doc(id).get();
      if (!snap.exists) continue;
      const data = snap.data() || {};
      const brackets = Array.isArray(data.brackets) ? data.brackets : [];
      if (brackets.length === 0) continue;
      const globalMax = await loadGlobalMaxTripDistanceKm();
      const maxDistanceKm = resolveMaxTripDistanceKm({
        areaMaxDistanceKm: data.maxDistanceKm,
        globalMaxTripDistanceKm: globalMax || data.maxTripDistanceKm,
        fallback: DEFAULT_MAX_TRIP_KM,
      });
      return {
        maxDistanceKm,
        maxTripDistanceKm: maxDistanceKm,
        brackets: brackets.map((bracket) => ({
          minKm: Number(bracket.minKm) || 0,
          maxKm: Number(bracket.maxKm) || 0,
          priceIqd: Math.trunc(Number(bracket.priceIqd) || 0),
        })).filter((bracket) => bracket.priceIqd > 0 && bracket.maxKm >= bracket.minKm),
      };
    }
    return null;
  }

  async function loadGlobalMaxTripDistanceKm() {
    const snap = await db().collection("config").doc("pricing").get();
    const data = snap.exists ? snap.data() || {} : {};
    return resolveMaxTripDistanceKm({
      globalMaxTripDistanceKm: data.maxTripDistanceKm,
      areaMaxDistanceKm: 0,
      fallback: 0,
    });
  }

  async function loadPricingConfig(districtId, subDistrictId) {
    const district = String(districtId || "").trim();
    const sub = String(subDistrictId || "").trim();
    const candidates = [];
    if (district && sub) {
      candidates.push(`pricing_${district}_${sub}`);
    }
    if (district) {
      candidates.push(`pricing_${district}`);
    }
    candidates.push("pricing");
    const globalMax = await loadGlobalMaxTripDistanceKm();
    for (const id of candidates) {
      const snap = await db().collection("config").doc(id).get();
      if (!snap.exists) continue;
      const data = snap.data() || {};
      const maxDistanceKm = resolveMaxTripDistanceKm({
        areaMaxDistanceKm: data.maxDistanceKm,
        globalMaxTripDistanceKm: globalMax || data.maxTripDistanceKm,
        fallback: DEFAULT_PRICING.maxDistanceKm,
      });
      const rawBrackets = Array.isArray(data.brackets) ? data.brackets : DEFAULT_PRICING.brackets;
      const brackets = rawBrackets
        .map((b) => ({
          minKm: Number(b.minKm) || 0,
          maxKm: Number(b.maxKm) || 0,
          priceIqd: Math.trunc(Number(b.priceIqd) || 0),
        }))
        .filter((b) => b.priceIqd > 0 && b.maxKm >= b.minKm);
      if (brackets.length === 0) continue;
      return { maxDistanceKm, maxTripDistanceKm: maxDistanceKm, brackets };
    }
    return {
      ...DEFAULT_PRICING,
      maxDistanceKm: resolveMaxTripDistanceKm({
        globalMaxTripDistanceKm: globalMax,
        areaMaxDistanceKm: DEFAULT_PRICING.maxDistanceKm,
      }),
    };
  }


  async function expectedPromoDiscountIqd({ customerId, promoCode, districtId, baseFareIqd }) {
    const code = String(promoCode || "").trim();
    if (!customerId || !code) return 0;
    const userSnap = await db().collection("users").doc(customerId).get();
    const user = userSnap.data() || {};
    if (String(user.promoCode || "") !== code) return 0;
    const configSnap = await db().collection("config").doc(`promo_${code}`).get();
    return promoDiscountFor({
      user,
      config: promoConfigFromDoc(configSnap.exists ? configSnap.data() : null),
      baseFareIqd,
      districtId: String(districtId || ""),
    });
  }

  async function assertFareMatchesQuote({
    districtId,
    subDistrictId,
    pickupLat,
    pickupLng,
    destinationLat,
    destinationLng,
    distanceKm,
    fareAmountIqd,
    originalFareIqd,
    promoDiscountIqd,
    loyaltyFreeRide,
    customerId = "",
    promoCode = "",
  }) {
    if (loyaltyFreeRide) {
      await assertFareMatchesQuote({
        districtId,
        subDistrictId,
        pickupLat,
        pickupLng,
        destinationLat,
        destinationLng,
        distanceKm,
        fareAmountIqd: originalFareIqd,
        originalFareIqd: 0,
        promoDiscountIqd: 0,
        loyaltyFreeRide: false,
      });
      return;
    }

    const localPricing = await loadPricingConfig(districtId, subDistrictId);
    const destinationAreaId = await resolveActiveAreaId(destinationLat, destinationLng);
    const category = pricingCategory({
      pickupAreaId: subDistrictId,
      destinationAreaId,
    });
    const crossArea = category === "cross_area"
      ? await loadCrossAreaPricing(subDistrictId, destinationAreaId)
      : null;
    const pricing = crossArea || localPricing;

    const straightKm = haversineKm(pickupLat, pickupLng, destinationLat, destinationLng);
    const clientKm = Number(distanceKm) || 0;
    const quoteKm = quoteDistanceKm({
      clientKm,
      straightKm,
      maxTripKm: resolveMaxTripDistanceKm({
        areaMaxDistanceKm: pricing && pricing.maxDistanceKm,
        globalMaxTripDistanceKm: pricing && pricing.maxTripDistanceKm,
      }),
    });
    if (quoteKm == null) {
      throw new functions.https.HttpsError("invalid-argument", "invalid_distance");
    }

    const quote = quoteFareFromDistanceKm(quoteKm, pricing);
    if (!quote.ok) {
      throw new functions.https.HttpsError("failed-precondition", "out_of_service");
    }

    const expectedFare = quote.fareIqd;
    const discount = Math.max(0, Math.trunc(Number(promoDiscountIqd) || 0));
    const original = Math.trunc(Number(originalFareIqd) || 0);
    if (discount > 0) {
      const base = original > 0 ? original : expectedFare;
      if (base !== expectedFare) {
        throw new functions.https.HttpsError("invalid-argument", "invalid_fare");
      }
      const expectedNet = Math.max(0, base - discount);
      if (Math.trunc(Number(fareAmountIqd) || 0) !== expectedNet) {
        throw new functions.https.HttpsError("invalid-argument", "invalid_fare");
      }
      const allowedDiscount = await expectedPromoDiscountIqd({
        customerId,
        promoCode,
        districtId,
        baseFareIqd: base,
      });
      if (discount !== allowedDiscount) {
        throw new functions.https.HttpsError("failed-precondition", "promo_invalid");
      }
      return;
    }

    if (Math.trunc(Number(fareAmountIqd) || 0) !== expectedFare) {
      throw new functions.https.HttpsError("invalid-argument", "invalid_fare");
    }
  }

  async function getWalletConfig() {
    const doc = await db().collection("config").doc("wallet").get();
    const data = doc.data() || {};
    return {
      minBalanceIqd: Math.max(1, Number(data.minBalanceIqd) || 1),
    };
  }

  async function allocateRideNumber(tx) {
    const counterRef = db().collection("config").doc("rideCounter");
    const snap = await tx.get(counterRef);
    const next = (Number(snap.data()?.nextNumber) || 1000) + 1;
    tx.set(counterRef, { nextNumber: next }, { merge: true });
    return next;
  }

  async function driverMatchingPoint(driverData) {
    const d = driverData || {};
    let lat = Number(d.latitude ?? d.lastLat ?? d.lat);
    let lng = Number(d.longitude ?? d.lastLng ?? d.lng);
    if (Number.isFinite(lat) && Number.isFinite(lng)) {
      return { lat, lng };
    }
    const subId = String(d.assignedSubDistrictId || "").trim();
    if (!subId) return null;
    const subSnap = await db().collection("serviceSubDistricts").doc(subId).get();
    if (!subSnap.exists) return null;
    const sub = subSnap.data() || {};
    lat = Number(sub.latitude);
    lng = Number(sub.longitude);
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
    return { lat, lng };
  }

  function baghdadKeys(date = new Date()) {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: "Asia/Baghdad",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).formatToParts(date);
    const part = (type) => parts.find((item) => item.type === type).value;
    const dayKey = `${part("year")}-${part("month")}-${part("day")}`;
    return { dayKey, monthKey: dayKey.slice(0, 7) };
  }

  function rejectionDashboardPatch(driverData) {
    const keys = baghdadKeys();
    const data = driverData || {};
    const dayCount =
      data.rejectedDayKey === keys.dayKey ? Number(data.rejectedDayCount) || 0 : 0;
    const monthCount =
      data.rejectedMonthKey === keys.monthKey
        ? Number(data.rejectedMonthCount) || 0
        : 0;
    return {
      rejectedDayKey: keys.dayKey,
      rejectedDayCount: dayCount + 1,
      rejectedMonthKey: keys.monthKey,
      rejectedMonthCount: monthCount + 1,
    };
  }

  function dashboardCounterPatch(driverData, earningsIqd) {
    const keys = baghdadKeys();
    const data = driverData || {};
    const dayCount =
      data.completedDayKey === keys.dayKey ? Number(data.completedDayCount) || 0 : 0;
    const monthCount =
      data.completedMonthKey === keys.monthKey
        ? Number(data.completedMonthCount) || 0
        : 0;
    const monthEarnings =
      data.earningsMonthKey === keys.monthKey ? Number(data.earningsMonthIqd) || 0 : 0;
    return {
      completedDayKey: keys.dayKey,
      completedDayCount: dayCount + 1,
      completedMonthKey: keys.monthKey,
      completedMonthCount: monthCount + 1,
      // Leaderboard filters on monthlyMonthKey; keep it in sync with Baghdad month.
      monthlyMonthKey: keys.monthKey,
      monthlyRideCount: monthCount + 1,
      earningsMonthKey: keys.monthKey,
      earningsMonthIqd: monthEarnings + Math.max(0, Math.trunc(earningsIqd) || 0),
    };
  }

  function subContainsPoint(data, lat, lng) {
    const centerLat = Number(data.latitude);
    const centerLng = Number(data.longitude);
    if (!Number.isFinite(centerLat) || !Number.isFinite(centerLng)) return false;
    const radius = Number(data.searchRadiusKm) || 18;
    const boundary = Array.isArray(data.boundary) ? data.boundary : undefined;
    const center = { lat: centerLat, lng: centerLng };
    const point = { lat, lng };
    if (boundary && boundary.length >= 3) {
      return isWithinBoundary(point, center, radius, boundary);
    }
    return haversineKm(lat, lng, centerLat, centerLng) <= radius + 2;
  }

  async function resolvePickupSubDistrictId(lat, lng, fallbackId) {
    const requested = String(fallbackId || "").trim();
    if (requested) {
      const requestedSnap = await db().collection("serviceSubDistricts").doc(requested).get();
      const requestedData = requestedSnap.data() || {};
      if (
        requestedSnap.exists &&
        String(requestedData.status || "") === "active" &&
        subContainsPoint(requestedData, lat, lng)
      ) {
        return requested;
      }
    }
    const snap = await db()
      .collection("serviceSubDistricts")
      .where("status", "==", "active")
      .get();
    let bestId = "";
    let bestKm = Infinity;
    for (const doc of snap.docs) {
      const data = doc.data() || {};
      if (!subContainsPoint(data, lat, lng)) continue;
      const km = haversineKm(lat, lng, Number(data.latitude), Number(data.longitude));
      if (km < bestKm) {
        bestKm = km;
        bestId = doc.id;
      }
    }
    return bestId || requested;
  }

  async function driverStillBusy(driverId) {
    const snap = await db()
      .collection("rides")
      .where("driverId", "==", driverId)
      .where("status", "in", ["accepted", "inProgress", "awaitingCashPayment"])
      .limit(1)
      .get();
    return !snap.empty;
  }

  async function assignNearestDriverInternal(rideId, excludeDriverIds = [], options = {}) {
    const rideRef = db().collection("rides").doc(rideId);
    const rideSnap = await rideRef.get();
    if (!rideSnap.exists) {
      throw new functions.https.HttpsError("not-found", "ride_not_found");
    }
    const ride = rideSnap.data() || {};
    const status = String(ride.status || "");
    if (status !== "searching" && status !== "matched") {
      throw new functions.https.HttpsError("failed-precondition", "ride_unavailable");
    }
    if (ride.driverId) {
      return { rideId, status: ride.status, driverId: ride.driverId };
    }

    const districtId = String(ride.districtId || "");
    const pickupLat = Number(ride.pickupLat);
    const pickupLng = Number(ride.pickupLng);
    const referralRide = ride.referralVersion === REFERRAL_VERSION;
    let subDistrictId = referralRide ? ride.subDistrictId : await resolvePickupSubDistrictId(
      pickupLat,
      pickupLng,
      ride.subDistrictId,
    );
    if (subDistrictId && subDistrictId !== String(ride.subDistrictId || "").trim()) {
      await rideRef.set(
        { subDistrictId },
        { merge: true },
      );
    }
    const walletConfig = await getWalletConfig();
    const exclude = new Set(excludeDriverIds.map(String));
    const rideRejected = Array.isArray(ride.rejectedDriverIds)
      ? ride.rejectedDriverIds.map(String)
      : [];
    const escalationStage = Math.trunc(Number(ride.fareEscalationStage) || 0);
    const requireFareSupport =
      options.requireFareEscalationSupport === true || escalationStage > 0;
    const reconsiderRejected = options.reconsiderRejected === true;
    if (!reconsiderRejected) {
      rideRejected.forEach((id) => exclude.add(id));
    }

    // Only drivers approved for this exact ناحية (service area).
    if (!subDistrictId) {
      await rideRef.set(
        {
          status: "searching",
          offeredDriverIds: [],
          notifyDrivers: false,
          fareEscalationHoldDispatch: false,
        },
        { merge: true },
      );
      throw new functions.https.HttpsError("failed-precondition", "no_service_area");
    }

    const subSnap = await db().collection("serviceSubDistricts").doc(subDistrictId).get();
    const searchRadiusKm = Number(subSnap.data()?.searchRadiusKm) || 18;
    const driverDocs = [];
    let driverQuery = db()
      .collection("drivers")
      .where("isOnline", "==", true)
      .where("approvalStatus", "==", "approved")
      .where("assignedSubDistrictId", "==", subDistrictId)
      .orderBy(admin.firestore.FieldPath.documentId())
      .limit(100);
    while (driverDocs.length < 400) {
      const page = await driverQuery.get();
      if (page.empty) break;
      driverDocs.push(...page.docs);
      if (page.size < 100) break;
      driverQuery = driverQuery.startAfter(page.docs[page.docs.length - 1]);
    }
    const driversSnap = { docs: driverDocs, size: driverDocs.length };
    const appConfig = await readAppConfig(db());
    const userBuildCache = new Map();

    let candidates = [];
    for (const doc of driversSnap.docs) {
      if (exclude.has(doc.id)) continue;
      const d = doc.data() || {};
      if (appConfig.driverUpdateEnforcementEnabled === true) {
        let userData = userBuildCache.get(doc.id);
        if (!userData) {
          const userSnap = await db().collection("users").doc(doc.id).get();
          userData = userSnap.data() || {};
          userBuildCache.set(doc.id, userData);
        }
        const platform = String(userData.appPlatform || "").toLowerCase();
        const build = Number(userData.appBuild);
        if (isDriverBuildBlocked(appConfig, platform, build)) continue;
      }
      if (requireFareSupport && d.supportsFareEscalation !== true) continue;
      if (
        reconsiderRejected &&
        rideRejected.includes(doc.id) &&
        d.supportsFareEscalation !== true
      ) {
        continue;
      }
      if (referralRide &&
          (d.isFakeDriver === true || d.isRemoved === true || doc.id.startsWith("fake_") || doc.id === ride.customerId)) continue;
      if (d.isBlocked === true) continue;
      if (d.hasActiveRide === true) {
        // Repair stale busy flag so eligible drivers are not skipped forever.
        const stillBusy = await driverStillBusy(doc.id);
        if (stillBusy) continue;
        await doc.ref.set({ hasActiveRide: false }, { merge: true });
      }
      const balance = Number(d.walletBalanceIqd) || 0;
      const walletStatus = String(d.walletStatus || "active");
      // Zero/negative/blocked wallets cannot receive new offers. Active rides
      // are unaffected because matching only runs for searching/matched rides.
      if (
        walletStatus === "blocked" ||
        balance <= 0 ||
        balance < walletConfig.minBalanceIqd
      ) {
        continue;
      }
      if (String(d.assignedSubDistrictId || "").trim() !== subDistrictId) {
        continue;
      }
      if (!isDriverDispatchEligible(d)) continue;
      const lat = Number(d.latitude);
      const lng = Number(d.longitude);
      if (!Number.isFinite(lat) || !Number.isFinite(lng)) continue;
      if (!pointInsideSub(subSnap.data() || {}, lat, lng)) continue;
      const km = haversineKm(pickupLat, pickupLng, lat, lng);
      if (km > searchRadiusKm) continue;
      candidates.push({ id: doc.id, km });
    }
    candidates.sort((a, b) => a.km - b.km);
    candidates = restrictOfferCandidates(
      candidates,
      ride,
      await readPrivateTestingMode(),
    );
    if (options.dryRun === true) return { count: candidates.length };
    if (candidates.length === 0) {
      functions.logger.info("assignNearestDriver no candidates", {
        rideId,
        districtId,
        subDistrictId,
        onlineInQuery: driversSnap.size,
        minBalanceIqd: walletConfig.minBalanceIqd,
      });
    }
    if (candidates.length === 0) {
      if (referralRide) {
        await db().runTransaction(async (tx) => {
          const current = (await tx.get(rideRef)).data();
          if (!current || current.driverId || !["searching", "matched"].includes(current.status)) return;
          tx.update(rideRef, {
            status: "searching",
            offeredDriverIds: [],
            notifyDrivers: false,
            fareEscalationHoldDispatch: false,
          });
        });
        throw new functions.https.HttpsError("failed-precondition", "no_drivers");
      }
      await rideRef.set(
        {
          status: "searching",
          offeredDriverIds: [],
          notifyDrivers: false,
          fareEscalationHoldDispatch: false,
        },
        { merge: true },
      );
      throw new functions.https.HttpsError("failed-precondition", "no_drivers");
    }

    const offered = candidates.map((c) => c.id);
    await db().runTransaction(async (tx) => {
      const freshSnap = await tx.get(rideRef);
      if (!freshSnap.exists) return;
      const fresh = freshSnap.data() || {};
      if (String(fresh.driverId || "").trim()) return;
      const freshStatus = String(fresh.status || "");
      if (freshStatus !== "searching" && freshStatus !== "matched") return;
      const rejected = new Set(exclude);
      const freshRejected = Array.isArray(fresh.rejectedDriverIds)
        ? fresh.rejectedDriverIds.map(String)
        : [];
      if (!reconsiderRejected) {
        freshRejected.forEach((id) => rejected.add(id));
      }
      const safeOffered = offered.filter((id) => !rejected.has(id));
      if (reconsiderRejected) {
        const previousOffered = Array.isArray(fresh.offeredDriverIds)
          ? fresh.offeredDriverIds.map(String)
          : [];
        previousOffered
          .filter((id) => !safeOffered.includes(id))
          .forEach((id) => rejected.add(id));
        safeOffered.forEach((id) => rejected.delete(id));
      }
      if (safeOffered.length === 0) {
        tx.set(
          rideRef,
          {
            status: "searching",
            offeredDriverIds: [],
            rejectedDriverIds: Array.from(rejected),
            notifyDrivers: false,
            fareEscalationHoldDispatch: false,
          },
          { merge: true },
        );
        return;
      }
      tx.set(
        rideRef,
        {
          status: "matched",
          offeredDriverIds: safeOffered,
          rejectedDriverIds: Array.from(rejected),
          notifyDrivers: true,
          fareEscalationHoldDispatch: false,
          ...(fresh.fareEscalationConsent === true
            ? { fareEscalationHadOffers: true }
            : {}),
          matchedAt: admin.firestore.FieldValue.serverTimestamp(),
          dispatchDiagnostics: {
            stage: "offer_created",
            eligibleCount: candidates.length,
            offeredCount: safeOffered.length,
            atMs: Date.now(),
          },
        },
        { merge: true },
      );
    });
    return { rideId, status: "matched", offeredDriverIds: offered };
  }

  async function getLoyaltyConfig() {
    const doc = await db().collection("config").doc("loyalty").get();
    const data = doc.data() || {};
    return {
      enabled: data.enabled === true,
      ridesRequired: Math.max(1, Math.trunc(Number(data.ridesRequired) || 10)),
      repeats: data.repeats !== false,
    };
  }

  function bookingFailureCategory(code) {
    const value = String(code || "");
    if (value.includes("location_")) return "gps";
    if (value.includes("outside_area") || value.includes("area_")) return "service_area";
    if (value.includes("unauthenticated") || value.includes("permission")) return "authentication";
    if (value.includes("duplicate_request")) return "duplicate";
    if (value.includes("update_required")) return "app_version";
    if (value.includes("invalid_distance") || value.includes("fare")) return "routing";
    return "server";
  }

  async function createRideInternal(data, context, referralBooking = false) {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const customerId = context.auth.uid;
    const privateStamp = privateTestingStamp(
      await readPrivateTestingMode(),
      customerId,
    );
    const pickupLabel = String(data.pickupLabel || "").trim();
    const destinationLabel = String(data.destinationLabel || "").trim();
    const pickupLat = Number(data.pickupLat);
    const pickupLng = Number(data.pickupLng);
    const destinationLat = Number(data.destinationLat);
    const destinationLng = Number(data.destinationLng);
    const districtId = String(data.districtId || "").trim();
    const subDistrictId = String(data.subDistrictId || "").trim();
    let fareAmountIqd = Math.trunc(Number(data.fareAmountIqd) || 0);
    const distanceKm = Number(data.distanceKm) || 0;
    let originalFareIqd = Math.trunc(Number(data.originalFareIqd) || 0);
    let promoDiscountIqd = Math.trunc(Number(data.promoDiscountIqd) || 0);
    let promoCode = String(data.promoCode || "").trim();
    let loyaltyFreeRide =
      data.loyaltyFreeRide === true ||
      promoCode.toUpperCase() === "LOYALTY";
    let loyaltyCompensationIqd = 0;
    let booking;
    if (referralBooking) {
      try {
        parseReferralFare(data);
      } catch (_) {
        throw new functions.https.HttpsError("invalid-argument", "referral_invalid_booking");
      }
      if (loyaltyFreeRide || promoCode || promoDiscountIqd !== 0) {
        throw new functions.https.HttpsError("failed-precondition", "referral_cannot_stack");
      }
      booking = {
        rideId: bookingKey(customerId, data.requestId),
        rewardId: data.referralRewardId,
        fingerprint: bookingFingerprint([
          data.referralRewardId, pickupLabel, destinationLabel, pickupLat, pickupLng,
          destinationLat, destinationLng, districtId, subDistrictId, distanceKm,
          originalFareIqd, fareAmountIqd,
        ]),
      };
      const previous = await referrals.bookingRef(booking.rideId).get();
      if (previous.exists) {
        if (previous.get("fingerprint") !== booking.fingerprint) {
          throw new functions.https.HttpsError("already-exists", "referral_request_id_reused");
        }
        return referralBookingResult(db().collection("rides").doc(booking.rideId), previous.data());
      }
    }

    if (promotionsRuntime && promotionsRuntime.mod && promotionsRuntime.mod.settleCustomerFreeRides) {
      try {
        await promotionsRuntime.mod.settleCustomerFreeRides(customerId);
      } catch (error) {
        functions.logger.warn("free ride settle failed", {
          customerId,
          message: error.message,
        });
      }
    }
    if (!privateStamp && !loyaltyFreeRide && !referralBooking) {
      const earnedSnap = await db().collection("users").doc(customerId).get();
      const waiting = Math.trunc(
        Number(earnedSnap.data()?.loyaltyFreeRidesRemaining) || 0,
      );
      if (waiting > 0) loyaltyFreeRide = true;
    }

    if (
      !pickupLabel ||
      !destinationLabel ||
      !Number.isFinite(pickupLat) ||
      !Number.isFinite(pickupLng) ||
      !Number.isFinite(destinationLat) ||
      !Number.isFinite(destinationLng)
    ) {
      throw new functions.https.HttpsError("invalid-argument", "Invalid ride payload.");
    }

    let campaignId = privateStamp ? "" : String(data.campaignId || "").trim();
    let campaignDiscountIqd = privateStamp
      ? 0
      : Math.trunc(Number(data.campaignDiscountIqd) || 0);
    if (privateStamp) {
      loyaltyFreeRide = false;
      promoCode = "";
      promoDiscountIqd = 0;
      if (fareAmountIqd <= 0 && originalFareIqd > 0) {
        fareAmountIqd = originalFareIqd;
      }
    }
    let campaignFields = {};
    const otherDiscount = referralBooking || loyaltyFreeRide || Boolean(promoCode) || promoDiscountIqd > 0;
    if (!campaignId || campaignDiscountIqd <= 0) {
      campaignId = "";
      campaignDiscountIqd = 0;
    } else if (!Number.isFinite(Number(data.appBuild)) || Number(data.appBuild) < PROMOTIONAL_MIN_BUILD) {
      throw new functions.https.HttpsError("failed-precondition", "campaign_version");
    }

    if (loyaltyFreeRide) {
      const userSnap = await db().collection("users").doc(customerId).get();
      const userData = userSnap.data() || {};
      const remaining = Math.trunc(Number(userData.loyaltyFreeRidesRemaining) || 0);
      if (remaining <= 0) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "loyalty_free_unavailable",
        );
      }
      const quoted =
        originalFareIqd > 0
          ? originalFareIqd
          : Math.max(fareAmountIqd, promoDiscountIqd, 0);
      if (quoted <= 0) {
        throw new functions.https.HttpsError("invalid-argument", "Invalid ride payload.");
      }
      originalFareIqd = quoted;
      promoDiscountIqd = quoted;
      fareAmountIqd = 0;
      promoCode = "LOYALTY";
      loyaltyFreeRide = true;
      const loyaltySnap = await db().collection("config").doc("loyalty").get();
      const configured = Math.max(
        0,
        Math.trunc(Number(loyaltySnap.data()?.compensationIqd) || 0),
      );
      loyaltyCompensationIqd = configured > 0 ? configured : originalFareIqd;
    } else if (fareAmountIqd <= 0 && !referralBooking && campaignDiscountIqd <= 0) {
      throw new functions.https.HttpsError("invalid-argument", "Invalid ride payload.");
    }

    if (
      Math.abs(pickupLat - destinationLat) < 1e-5 &&
      Math.abs(pickupLng - destinationLng) < 1e-5
    ) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "pickup_destination_same",
      );
    }

    let areaGate;
    try {
      if (referralBooking) {
        const areaId = /^[A-Za-z0-9_-]{1,128}$/;
        if (!areaId.test(districtId) || !areaId.test(subDistrictId) ||
            Math.abs(pickupLat) > 90 || Math.abs(destinationLat) > 90 ||
            Math.abs(pickupLng) > 180 || Math.abs(destinationLng) > 180) {
          throw new functions.https.HttpsError("invalid-argument", "referral_invalid_area");
        }
        const selected = await db().collection("serviceSubDistricts").doc(subDistrictId).get();
        const canonicalDistrict = selected.exists ? selected.get("districtId") :
          ((bundledAreas.areas || []).some((area) => area.id === subDistrictId) ? "hashimiya" : "");
        if (districtId !== canonicalDistrict) {
          throw new functions.https.HttpsError("failed-precondition", "area_mismatch");
        }
      }
      await assertClientVersionAllowed(db(), data);
      areaGate = await assertCustomerCanBook({
        db: db(),
        customerId,
        data,
        subDistrictId,
        pickup: { lat: pickupLat, lng: pickupLng },
        destination: { lat: destinationLat, lng: destinationLng },
        referralBooking,
      });

      await assertWithinServiceArea({
        districtId,
        subDistrictId,
        pickup: { lat: pickupLat, lng: pickupLng },
        destination: { lat: destinationLat, lng: destinationLng },
        legacyClient: areaGate.legacyClient === true,
      });

      await assertFareMatchesQuote({
        districtId,
        subDistrictId,
        pickupLat,
        pickupLng,
        destinationLat,
        destinationLng,
        distanceKm,
        fareAmountIqd: referralBooking || campaignId ? originalFareIqd : fareAmountIqd,
        originalFareIqd: campaignId ? 0 : originalFareIqd,
        promoDiscountIqd: campaignId ? 0 : promoDiscountIqd,
        loyaltyFreeRide: campaignId ? false : loyaltyFreeRide,
        customerId,
        promoCode: campaignId ? "" : promoCode,
      });
      if (campaignId) {
        const master = await db().collection("config").doc("promotionalCampaigns").get();
        const campaignSnap = await db().collection("promotionalCampaigns").doc(campaignId).get();
        const customerSnap = await db().collection("users").doc(customerId).get();
        const usageSnap = await db()
          .collection("promotionalCampaigns")
          .doc(campaignId)
          .collection("customers")
          .doc(customerId)
          .get();
        const campaign = campaignForMath(
          campaignSnap.exists ? campaignSnap.data() || {} : {},
          master.exists && master.get("enabled") === true,
        );
        if (otherDiscount && campaign.allowStacking !== true) {
          throw new functions.https.HttpsError("failed-precondition", "campaign_stacking");
        }
        const destinationAreaId = await resolveActiveAreaId(destinationLat, destinationLng);
        let paidRides = 0;
        if (
          Math.trunc(Number(campaign.requiredCompletedPaidRides) || 0) > 0 ||
          Math.trunc(Number(campaign.maxCompletedPaidRides) || 0) > 0 ||
          Math.trunc(Number(campaign.qualificationPeriodDays) || 0) > 0 ||
          campaign.qualificationStartAt ||
          campaign.qualificationEndAt
        ) {
          const paidSnap = await db()
            .collection("rides")
            .where("customerId", "==", customerId)
            .where("status", "==", "completed")
            .limit(80)
            .get();
          paidRides = countCompletedPaidRides(
            paidSnap.docs.map((doc) => doc.data() || {}),
            campaign,
            Date.now(),
          );
        }
        const reason = eligibility(campaign, {
          appBuild: Number(data.appBuild),
          otherDiscount,
          pickupAreaId: subDistrictId,
          destinationAreaId: destinationAreaId || subDistrictId,
          customerCompletedRides: customerSnap.get("completedRidesCount"),
          customerCompletedPaidRides: paidRides,
          customerUses: usageSnap.get("count"),
          originalFareIqd,
          nowMs: Date.now(),
        });
        const expectedDiscount = discountForFare(originalFareIqd, campaign);
        if (
          reason ||
          expectedDiscount !== campaignDiscountIqd ||
          customerPays(originalFareIqd, expectedDiscount) !== fareAmountIqd
        ) {
          throw new functions.https.HttpsError("failed-precondition", "campaign_unavailable");
        }
        campaignFields = {
          campaignId,
          campaignName: String(campaign.name || ""),
          campaignDiscountIqd,
          campaignCustomerPaysIqd: fareAmountIqd,
          campaignSettlement: "reserved",
        };
      }
    } catch (error) {
      const code = String(error && error.message ? error.message : "server_error");
      try {
        await db().collection("bookingFailures").add({
          userId: customerId,
          reason: code,
          errorCode: code,
          functionName: referralBooking ? "createReferralRide" : "createRide",
          category: bookingFailureCategory(code),
          districtId,
          subDistrictId,
          distanceKm,
          source: "server",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      } catch (logError) {
        functions.logger.warn("booking failure log failed", {
          message: String(logError && logError.message ? logError.message : logError),
        });
      }
      throw error;
    }

    const matchedSubDistrictId = referralBooking ? subDistrictId : await resolvePickupSubDistrictId(
      pickupLat,
      pickupLng,
      subDistrictId,
    );
    const effectiveSubId = matchedSubDistrictId || subDistrictId;
    // Snapshot rate at request time so later admin % changes do not rewrite open rides.
    const commissionPercent = await resolveCommissionPercent(effectiveSubId);
    const campaignDestinationAreaId = campaignId
      ? ((await resolveActiveAreaId(destinationLat, destinationLng)) || subDistrictId)
      : "";
    const commissionSnap = commissionFromFare(
      referralBooking || campaignDiscountIqd > 0 ? originalFareIqd : fareAmountIqd,
      commissionPercent,
    );
    let fareEscalationFields = {};
    if (data.fareEscalationConsent === true && !loyaltyFreeRide && !referralBooking && !campaignId) {
      const escalationSnap = await db().collection("config").doc("pricing").get();
      const decision = fareEscalationConsent({
        config: (escalationSnap.data() || {}).fareEscalation,
        distanceKm,
        subDistrictId: effectiveSubId,
        baseFareIqd: fareAmountIqd,
        clientApprovedMaxIqd: data.fareEscalationMaxIqd,
        nowMs: Date.now(),
      });
      if (decision.mismatch) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "fare_escalation_changed",
        );
      }
      if (decision.apply) fareEscalationFields = decision.fields;
    }

    const active = await db()
      .collection("rides")
      .where("customerId", "==", customerId)
      .where("status", "in", [
        "searching",
        "matched",
        "accepted",
        "inProgress",
        "awaitingCashPayment",
      ])
      .limit(1);
    if (!referralBooking && !(await active.get()).empty) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "active_ride_exists",
      );
    }

    const rideRef = referralBooking ? db().collection("rides").doc(booking.rideId) : db().collection("rides").doc();
    const bookingResult = await db().runTransaction(async (tx) => {
      let loyaltyPromotionId = "";
      let loyaltyReservedIqd = 0;
      let promoRef = null;
      let reservation;
      if (referralBooking) {
        const existing = await tx.get(referrals.bookingRef(rideRef.id));
        if (existing.exists) {
          if (existing.get("fingerprint") !== booking.fingerprint) {
            throw new functions.https.HttpsError("already-exists", "referral_request_id_reused");
          }
          return { created: false, ...existing.data() };
        }
        const activeRides = await tx.get(active);
        if (!activeRides.empty) throw new functions.https.HttpsError("failed-precondition", "active_ride_exists");
        if (privateStamp) {
          reservation = null;
        } else {
        reservation = await referrals.readReservation(tx, {
          ...booking, customerId, districtId, subDistrictId, originalFareIqd, fareAmountIqd,
        });
        if (reservation.lastRideRequestAt && Date.now() - reservation.lastRideRequestAt < 15000) {
          throw new functions.https.HttpsError("failed-precondition", "duplicate_request");
        }
        }
      }
      if (loyaltyFreeRide) {
        const queueSnap = await tx.get(db().collection("promotionFreeRideQueue").doc(customerId));
        const items = Array.isArray(queueSnap.data()?.items) ? queueSnap.data().items : [];
        const first = items[0];
        if (first && first.promotionId) {
          promoRef = db().collection("promotions").doc(String(first.promotionId));
          const promoSnap = await tx.get(promoRef);
          const promo = promoSnap.data() || {};
          const budget = promo.budgetIqd == null ? null : Math.trunc(Number(promo.budgetIqd) || 0);
          const spent = Math.trunc(Number(promo.stats?.spentIqd) || 0);
          const reserved = Math.trunc(Number(promo.stats?.reservedIqd) || 0);
          if (
            promo.budgetExhausted === true ||
            (budget != null && spent + reserved + originalFareIqd > budget)
          ) {
            throw new functions.https.HttpsError(
              "failed-precondition",
              "promotion_budget_exhausted",
            );
          }
          loyaltyPromotionId = promoRef.id;
          loyaltyReservedIqd = originalFareIqd;
        }
      }
      let campaignPlan = null;
      if (campaignId) {
        campaignPlan = await campaignOps.planReserve(tx, {
          campaignId,
          rideId: rideRef.id,
          customerId,
          discountIqd: campaignDiscountIqd,
          appBuild: Number(data.appBuild),
          originalFareIqd,
          customerPaysIqd: fareAmountIqd,
          pickupAreaId: subDistrictId,
          destinationAreaId: campaignDestinationAreaId || subDistrictId,
          otherDiscount,
          campaignName: String(campaignFields.campaignName || ""),
        });
      }
      const rideNumber = await allocateRideNumber(tx);
      if (campaignPlan) campaignPlan.write();
      if (reservation) {
        reservation.write();
        tx.update(db().collection("users").doc(customerId), {
          lastRideRequestAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      if (promoRef && loyaltyReservedIqd > 0) {
        tx.set(
          promoRef,
          { stats: { reservedIqd: admin.firestore.FieldValue.increment(loyaltyReservedIqd) } },
          { merge: true },
        );
      }
      tx.set(rideRef, {
        customerId,
        pickupLabel,
        destinationLabel,
        ...(String(data.pickupLabelAr || "").trim()
          ? { pickupLabelAr: String(data.pickupLabelAr).trim() }
          : /[\u0600-\u06FF]/.test(pickupLabel)
            ? { pickupLabelAr: pickupLabel }
            : {}),
        ...(String(data.destinationLabelAr || "").trim()
          ? { destinationLabelAr: String(data.destinationLabelAr).trim() }
          : /[\u0600-\u06FF]/.test(destinationLabel)
            ? { destinationLabelAr: destinationLabel }
            : {}),
        pickupLat,
        pickupLng,
        destinationLat,
        destinationLng,
        status: "searching",
        fareAmountIqd,
        paymentMethod: "cash",
        rideNumber,
        districtId,
        subDistrictId: matchedSubDistrictId || subDistrictId,
        distanceKm,
        commissionPercent: commissionSnap.commissionPercent,
        platformCommissionIqd: commissionSnap.platformCommissionIqd,
        driverEarningsIqd: commissionSnap.driverEarningsIqd,
        offeredDriverIds: [],
        notifyDrivers: false,
        notifyCustomer: false,
        ...(originalFareIqd > 0 ? { originalFareIqd } : {}),
        ...(promoDiscountIqd > 0 ? { promoDiscountIqd } : {}),
        ...(promoCode ? { promoCode } : {}),
        ...(loyaltyFreeRide ? { loyaltyFreeRide: true } : {}),
        ...(loyaltyCompensationIqd > 0 ? { loyaltyCompensationIqd } : {}),
        ...campaignFields,
        ...(loyaltyPromotionId
          ? { loyaltyPromotionId, loyaltyReservedIqd }
          : {}),
        ...fareEscalationFields,
        ...customerBookingLocationFields(data),
        ...(reservation ? {
          referralVersion: REFERRAL_VERSION, referralRewardId: booking.rewardId,
          referralDiscountIqd: reservation.discountIqd, referralSettlement: "reserved",
        } : {}),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        ...(privateStamp || {}),
      });
      return reservation ? { created: true, originalFareIqd, fareAmountIqd, discountIqd: reservation.discountIqd } : null;
    });

    if (!referralBooking || bookingResult.created) {
      try {
        await noteCustomerRideRequested(admin, customerId, {
          districtId,
          subDistrictId: matchedSubDistrictId || subDistrictId,
        });
      } catch (error) {
        functions.logger.warn("inactive followup stamp skipped", {
          customerId,
          message: error.message,
        });
      }
    }
    if (referralBooking) return referralBookingResult(rideRef, bookingResult);

    // Matching runs in onRideDispatchSync. Waiting here made the callable
    // time out after the ride document already existed, so the app showed
    // a failure for a ride that was actually created.
    const latest = await rideRef.get();
    const saved = latest.data() || {};
    return {
      ok: true,
      rideId: rideRef.id,
      status: String(saved.status || "searching"),
    };
  }

  async function referralBookingResult(rideRef, booking) {
    const ride = await rideRef.get();
    return {
      ok: true, rideId: rideRef.id, status: ride.exists ? ride.get("status") : "cancelled",
      originalFareIqd: booking.originalFareIqd, discountIqd: booking.discountIqd,
      finalFareIqd: booking.fareAmountIqd,
    };
  }

  const createRide = functions.https.onCall((data, context) => createRideInternal(data, context));
  const createReferralRide = functions.https.onCall((data, context) =>
    createRideInternal(data || {}, context, data?.referralRewardId != null));

  const acceptRide = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    const driverId = context.auth.uid;
    if (!rideId) {
      throw new functions.https.HttpsError("invalid-argument", "rideId required.");
    }

    const driverUserSnap = await db().collection("users").doc(driverId).get();
    await assertDriverBuildAllowed(db(), driverUserSnap.data());

    const walletConfig = await getWalletConfig();
    const rideRef = db().collection("rides").doc(rideId);
    const driverRef = db().collection("drivers").doc(driverId);

    await db().runTransaction(async (tx) => {
      const driverSnap = await tx.get(driverRef);
      if (!driverSnap.exists) {
        throw new functions.https.HttpsError("failed-precondition", "driver_missing");
      }
      const driver = driverSnap.data() || {};
      if (driver.hasActiveRide === true) {
        throw new functions.https.HttpsError("failed-precondition", "driver_busy");
      }
      const walletStatus = String(driver.walletStatus || "active");
      const walletBalance = Number(driver.walletBalanceIqd) || 0;
      if (
        walletStatus === "blocked" ||
        walletBalance <= 0 ||
        walletBalance < walletConfig.minBalanceIqd
      ) {
        throw new functions.https.HttpsError("failed-precondition", "wallet_blocked");
      }
      if (driver.cancellationRestrictionEnforced === true) {
        const untilMs = driver.cancellationRestrictedUntil &&
          driver.cancellationRestrictedUntil.toMillis
          ? driver.cancellationRestrictedUntil.toMillis()
          : Date.parse(driver.cancellationRestrictedUntil || "") || 0;
        if (untilMs && Date.now() < untilMs) {
          throw new functions.https.HttpsError(
            "failed-precondition",
            "cancellation_restricted",
          );
        }
      }

      const rideSnap = await tx.get(rideRef);
      const privateConfigSnap = await tx.get(db().collection("config").doc("privateTesting"));
      if (!rideSnap.exists) {
        throw new functions.https.HttpsError("not-found", "ride_not_found");
      }
      const ride = rideSnap.data() || {};
      const privateGate = privateTestingAcceptAllowed(
        ride,
        driverId,
        resolvePrivateTestingMode(
          privateConfigSnap.exists ? privateConfigSnap.data() : null,
          Date.now(),
        ),
      );
      if (!privateGate.ok) {
        throw new functions.https.HttpsError("failed-precondition", "ride_unavailable");
      }
      if (ride.campaignId) {
        const driverUserSnap = await tx.get(db().collection("users").doc(driverId));
        const driverBuild = Number((driverUserSnap.data() || {}).appBuild);
        if (!Number.isFinite(driverBuild) || driverBuild < PROMOTIONAL_MIN_BUILD) {
          throw new functions.https.HttpsError(
            "failed-precondition",
            "driver_app_incompatible",
          );
        }
      }
      const status = String(ride.status || "");
      if (status !== "matched" && status !== "searching") {
        throw new functions.https.HttpsError("failed-precondition", "ride_unavailable");
      }
      const escalationStage = Math.trunc(Number(ride.fareEscalationStage) || 0);
      if (escalationStage > 0) {
        if (driver.supportsFareEscalation !== true) {
          throw new functions.https.HttpsError("failed-precondition", "ride_unavailable");
        }
        const expectedFare = Math.trunc(Number(data.expectedFareIqd));
        const currentFare = Math.trunc(Number(ride.fareAmountIqd) || 0);
        if (!Number.isFinite(Number(data.expectedFareIqd)) || expectedFare !== currentFare) {
          throw new functions.https.HttpsError("failed-precondition", "outdated_fare");
        }
      }
      if (ride.referralVersion === REFERRAL_VERSION &&
          (driver.isFakeDriver === true || driver.isRemoved === true || driver.isBlocked === true ||
            driver.approvalStatus !== "approved" || driverId === ride.customerId ||
            !await referrals.hasDriverApproval(tx, driverSnap))) {
        throw new functions.https.HttpsError("permission-denied", "referral_driver_ineligible");
      }
      const assignedDriverId = String(ride.driverId || "");
      if (assignedDriverId && assignedDriverId !== driverId) {
        throw new functions.https.HttpsError("failed-precondition", "ride_taken");
      }
      const estimatedCommission = Number(ride.platformCommissionIqd) || 0;
      if (estimatedCommission > 0 && walletBalance < estimatedCommission) {
        throw new functions.https.HttpsError("failed-precondition", "wallet_blocked");
      }

      const rideSubDistrictId = String(ride.subDistrictId || "").trim();
      const driverSubDistrictId = String(driver.assignedSubDistrictId || "").trim();
      if (
        !rideSubDistrictId ||
        !driverSubDistrictId ||
        driverSubDistrictId !== rideSubDistrictId
      ) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "ride_unavailable",
        );
      }
      const rejectedIds = Array.isArray(ride.rejectedDriverIds)
        ? ride.rejectedDriverIds.map(String)
        : [];
      if (rejectedIds.includes(driverId)) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "ride_unavailable",
        );
      }

      if (status === "searching") {
        const rideDistrictId = String(ride.districtId || "");
        const driverDistrictId = String(driver.assignedDistrictId || "");
        if (!rideDistrictId || driverDistrictId !== rideDistrictId) {
          throw new functions.https.HttpsError(
            "failed-precondition",
            "ride_unavailable",
          );
        }
      } else {
        const offered = Array.isArray(ride.offeredDriverIds)
          ? ride.offeredDriverIds.map(String)
          : [];
        if (!assignedDriverId && !offered.includes(driverId)) {
          throw new functions.https.HttpsError(
            "failed-precondition",
            "ride_unavailable",
          );
        }
      }

      const monitoring = acceptanceMonitoringFields(driver, ride);
      tx.update(rideRef, {
        driverId,
        status: "accepted",
        acceptedAt: admin.firestore.FieldValue.serverTimestamp(),
        offeredDriverIds: [],
        notifyDrivers: false,
        ...(ride.fareEscalationConsent === true
          ? {
              fareEscalationLocked: true,
              acceptedFareIqd: Math.trunc(Number(ride.fareAmountIqd) || 0),
            }
          : {}),
        notifyCustomer: true,
        ...monitoring,
      });
      tx.update(driverRef, {
        hasActiveRide: true,
        operationalStatus: "arrivingPickup",
      });
      tx.set(db().collection("rideAcceptanceEvents").doc(), {
        rideId,
        driverId,
        driverName: String(driver.name || driver.displayName || ""),
        districtId: String(ride.districtId || ""),
        subDistrictId: String(ride.subDistrictId || ""),
        acceptedAt: admin.firestore.FieldValue.serverTimestamp(),
        ...monitoring,
      });
    });

    return { ok: true };
  });

  const markArrivedAtPickup = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    if (!rideId) {
      throw new functions.https.HttpsError("invalid-argument", "rideId required.");
    }
    const rideRef = db().collection("rides").doc(rideId);
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) {
        throw new functions.https.HttpsError("not-found", "ride_not_found");
      }
      const ride = snap.data() || {};
      if (String(ride.driverId || "") !== context.auth.uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your ride.");
      }
      const result = applyDriverAction(ride, "arrived");
      if (!result.ok) {
        throw new functions.https.HttpsError("failed-precondition", result.code);
      }
      if (result.noop) return;
      tx.update(rideRef, driverOfflinePatch(ride, result.ride));
      if (String(result.ride.status || "") === "accepted") {
        tx.update(db().collection("drivers").doc(context.auth.uid), {
          operationalStatus: "atPickup",
        });
      }
    });
    return { ok: true };
  });

  const rejectRide = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    const driverId = context.auth.uid;
    if (!rideId) {
      throw new functions.https.HttpsError("invalid-argument", "rideId required.");
    }

    const rideRef = db().collection("rides").doc(rideId);
    let shouldReassign = false;
    let privateRejection = false;
    const rejectedIds = new Set([driverId]);

    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      const privateConfigSnap = await tx.get(db().collection("config").doc("privateTesting"));
      if (!snap.exists) {
        throw new functions.https.HttpsError("not-found", "ride_not_found");
      }
      const ride = snap.data() || {};
      const privateGate = privateTestingAcceptAllowed(
        ride,
        driverId,
        resolvePrivateTestingMode(
          privateConfigSnap.exists ? privateConfigSnap.data() : null,
          Date.now(),
        ),
      );
      if (!privateGate.ok) {
        throw new functions.https.HttpsError("failed-precondition", "ride_unavailable");
      }
      privateRejection = skipsCommercialAccounting(ride);
      if (String(ride.status || "") !== "matched") {
        throw new functions.https.HttpsError("failed-precondition", "ride_unavailable");
      }
      if (ride.driverId) {
        throw new functions.https.HttpsError("failed-precondition", "ride_taken");
      }
      const offered = Array.isArray(ride.offeredDriverIds)
        ? ride.offeredDriverIds.map(String)
        : [];
      // Allow reject when driver is in the offer list, OR when the offer was a
      // district-wide matched ride (empty offeredDriverIds).
      if (offered.length > 0 && !offered.includes(driverId)) {
        throw new functions.https.HttpsError("failed-precondition", "ride_unavailable");
      }
      const previousRejected = Array.isArray(ride.rejectedDriverIds)
        ? ride.rejectedDriverIds.map(String)
        : [];
      previousRejected.forEach((id) => rejectedIds.add(id));
      const remaining = offered.filter((id) => id !== driverId);
      if (remaining.length === 0) {
        shouldReassign = true;
        tx.update(rideRef, {
          offeredDriverIds: [],
          rejectedDriverIds: Array.from(rejectedIds),
          status: "searching",
          notifyDrivers: false,
        });
      } else {
        tx.update(rideRef, {
          offeredDriverIds: remaining,
          rejectedDriverIds: Array.from(rejectedIds),
        });
      }
    });

    if (privateRejection) {
      return { ok: true, reassigned: shouldReassign, commercialAccounting: "excluded" };
    }
    // Timestamped record so the driver dashboard can count rejections as
    // "cancelled" rides for today / this month.
    const rejection = {
      rideId,
      driverId,
      rejectedAt: admin.firestore.FieldValue.serverTimestamp(),
      rejectedAtMillis: Date.now(),
    };
    try {
      await db()
        .collection("driverRideRejections")
        .doc(`${rideId}_${driverId}`)
        .set(rejection, { merge: true });
    } catch (error) {
      functions.logger.warn("rejectRide record failed", {
        rideId,
        driverId,
        message: error && error.message ? error.message : String(error),
      });
    }
    try {
      await db()
        .collection("drivers")
        .doc(driverId)
        .collection("rideRejections")
        .doc(rideId)
        .set(rejection, { merge: true });
    } catch (error) {
      functions.logger.warn("rejectRide driver record failed", {
        rideId,
        driverId,
        message: error && error.message ? error.message : String(error),
      });
    }
    try {
      const driverRef = db().collection("drivers").doc(driverId);
      const driverSnap = await driverRef.get();
      await driverRef.set(
        rejectionDashboardPatch(driverSnap.data() || {}),
        { merge: true },
      );
    } catch (error) {
      functions.logger.warn("rejectRide dashboard counters failed", {
        rideId,
        driverId,
        message: error && error.message ? error.message : String(error),
      });
    }

    if (shouldReassign) {
      try {
        await assignNearestDriverInternal(rideId, Array.from(rejectedIds));
      } catch (error) {
        functions.logger.warn("rejectRide reassign failed", {
          rideId,
          message: error && error.message ? error.message : String(error),
        });
      }
    }
    return { ok: true, reassigned: shouldReassign };
  });

  const startRide = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    const rideRef = db().collection("rides").doc(rideId);
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) {
        throw new functions.https.HttpsError("not-found", "ride_not_found");
      }
      const ride = snap.data() || {};
      if (String(ride.driverId || "") !== context.auth.uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your ride.");
      }
      const result = applyDriverAction(ride, "start");
      if (!result.ok) {
        throw new functions.https.HttpsError("failed-precondition", result.code);
      }
      if (result.noop) return;
      tx.update(rideRef, driverOfflinePatch(ride, result.ride));
      tx.update(db().collection("drivers").doc(context.auth.uid), {
        operationalStatus: "onTrip",
      });
    });
    return { ok: true };
  });

  const endRideAwaitingCash = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    const rideRef = db().collection("rides").doc(rideId);
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) {
        throw new functions.https.HttpsError("not-found", "ride_not_found");
      }
      const ride = snap.data() || {};
      if (String(ride.driverId || "") !== context.auth.uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your ride.");
      }
      const result = applyDriverAction(ride, "complete");
      if (!result.ok) {
        throw new functions.https.HttpsError("failed-precondition", result.code);
      }
      if (result.noop) return;
      tx.update(rideRef, driverOfflinePatch(ride, result.ride));
      tx.update(db().collection("drivers").doc(context.auth.uid), {
        operationalStatus: "onTrip",
      });
    });
    return { ok: true };
  });

  async function confirmCashInternal(data, context, referralAdminOnly = false) {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    const rideRef = db().collection("rides").doc(rideId);
    const loyaltyConfig = await getLoyaltyConfig();
    let liveFreeRidePromos = [];
    try {
      const activePromos = await db()
        .collection("promotions")
        .where("status", "==", "active")
        .limit(40)
        .get();
      liveFreeRidePromos = activePromos.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
    } catch (error) {
      functions.logger.warn("loyalty campaign lookup failed", { message: error.message });
    }
    let grantedFreeRides = 0;
    let grantedCustomerId = "";

    const applied = await db().runTransaction(async (tx) => {
      grantedFreeRides = 0;
      grantedCustomerId = "";
      const snap = await tx.get(rideRef);
      if (!snap.exists) {
        throw new functions.https.HttpsError("not-found", "ride_not_found");
      }
      const ride = snap.data() || {};
      const referralRide = ride.referralVersion === REFERRAL_VERSION;
      if (referralAdminOnly) {
        if (!referralRide || ride.cashCollectedByDriver !== true) return false;
      } else if (String(ride.driverId || "") !== context.auth.uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your ride.");
      }
      if (ride.earningsApplied === true) {
        return;
      }
      const status = String(ride.status || "");
      const reported = ride.customerReportedTripCompleted === true;
      if (status === "cancelled" && !reported) return;
      if (
        status !== "awaitingCashPayment" &&
        status !== "completed" &&
        !(status === "cancelled" && reported)
      ) {
        throw new functions.https.HttpsError("failed-precondition", "ride_not_ready");
      }
      if (referralRide && (!ride.driverId ||
          ((!ride.startedAt || !ride.endedAt) && !reported) ||
          (status === "completed" && ride.cashCollectedByDriver !== true))) {
        throw new functions.https.HttpsError("failed-precondition", "referral_cash_not_verified");
      }

      if (skipsCommercialAccounting(ride)) {
        const privateDriverId = String(ride.driverId || "");
        tx.update(rideRef, {
          cashCollectedByDriver: true,
          status: "completed",
          completedAt: admin.firestore.FieldValue.serverTimestamp(),
          earningsApplied: true,
          walletCommissionApplied: true,
          walletCommissionChargedIqd: 0,
          commercialAccountingExcluded: true,
          privateTestingLabel: "اختبار خاص",
        });
        if (privateDriverId) {
          tx.update(db().collection("drivers").doc(privateDriverId), {
            hasActiveRide: false,
            operationalStatus: "available",
          });
        }
        return "private";
      }

      const fare = Math.trunc(Number(ride.fareAmountIqd) || 0);
      const driverId = String(ride.driverId || "");
      const subId = String(ride.subDistrictId || "");
      const customerId = String(ride.customerId || "");
      let customerSnap = null;
      if (customerId) {
        customerSnap = await tx.get(db().collection("users").doc(customerId));
      }
      let driverSnapForStats = null;
      if (driverId) {
        driverSnapForStats = await tx.get(db().collection("drivers").doc(driverId));
      }

      // Prefer rate snapshotted at ride request; fall back for older rides.
      let commissionPercent = Number(ride.commissionPercent);
      if (!Number.isFinite(commissionPercent)) {
        commissionPercent = await resolveCommissionPercent(subId, { tx });
      }
      const campaignRide = Math.trunc(Number(ride.campaignDiscountIqd) || 0) > 0 &&
        Math.trunc(Number(ride.originalFareIqd) || 0) > 0;
      const campaignConsume = await campaignOps.planConsume(tx, ride, rideId);
      const split = rideCommissionSplit(
        ride,
        fare,
        commissionPercent,
        referralRide || campaignRide,
      );
      if (split.blocked) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "fare_escalation_commission_unapproved",
        );
      }
      const {
        platformCommissionIqd,
        driverEarningsIqd,
        commissionPercent: appliedPercent,
      } = split;

      const settlement = referralRide ? await prepareReferralSettlement({
        tx, admin, functions, referrals, rewardsRuntime, ride, rideId,
        driver: driverSnapForStats, baseCommissionIqd: platformCommissionIqd,
        getWalletConfig: referralWalletConfig,
      }) : null;

      tx.update(rideRef, {
        cashCollectedByDriver: true,
        status: "completed",
        completedAt: admin.firestore.FieldValue.serverTimestamp(),
        ...(ride.startedAt ? {} : { startedAt: admin.firestore.FieldValue.serverTimestamp() }),
        ...(ride.endedAt ? {} : { endedAt: admin.firestore.FieldValue.serverTimestamp() }),
        ...(ride.driverArrivedAtPickupAt
          ? {}
          : { driverArrivedAtPickupAt: admin.firestore.FieldValue.serverTimestamp() }),
        ...(status === "cancelled"
          ? {
              cancelledAt: admin.firestore.FieldValue.delete(),
              cancelledBy: admin.firestore.FieldValue.delete(),
              cancelReason: admin.firestore.FieldValue.delete(),
            }
          : {}),
        commissionPercent: appliedPercent,
        platformCommissionIqd,
        driverEarningsIqd,
        earningsApplied: true,
        ...settlement?.ridePatch,
        ...(campaignConsume ? { campaignSettlement: "consumed" } : {}),
      });
      settlement?.write();
      campaignConsume?.write();

      if (driverId) {
        tx.update(db().collection("drivers").doc(driverId), {
          totalFareCollectedIqd: admin.firestore.FieldValue.increment(
            campaignRide ? Math.trunc(Number(ride.originalFareIqd) || fare) : fare,
          ),
          totalPlatformCommissionIqd: admin.firestore.FieldValue.increment(
            platformCommissionIqd,
          ),
          // Wallet prepaid settlement: do not grow cash "outstanding" here.
          // onRideUpdated debits the wallet; only failed debits keep debt.
          totalDriverEarningsIqd: admin.firestore.FieldValue.increment(
            driverEarningsIqd,
          ),
          completedRidesCount: admin.firestore.FieldValue.increment(1),
          hasActiveRide: false,
          operationalStatus: "available",
          ...dashboardCounterPatch(
            driverSnapForStats ? driverSnapForStats.data() : {},
            driverEarningsIqd,
          ),
        });
      }

      if (customerId && customerSnap) {
        const customer = customerSnap.data() || {};
        const promoCode = String(ride.promoCode || "");
        const promoDiscountIqd = Number(ride.promoDiscountIqd) || 0;
        const isLoyaltyFree =
          ride.loyaltyFreeRide === true ||
          promoCode.toUpperCase() === "LOYALTY";
        const nextCompleted =
          Math.trunc(Number(customer.completedRidesCount) || 0) + 1;
        const customerUpdate = {
          completedRidesCount: nextCompleted,
        };
        const bookedDistrict = String(ride.districtId || "").trim();
        const bookedSub = String(ride.subDistrictId || "").trim();
        if (bookedDistrict) customerUpdate.lastBookedDistrictId = bookedDistrict;
        if (bookedSub) customerUpdate.lastBookedSubDistrictId = bookedSub;

        if (promoCode && promoDiscountIqd > 0 && !isLoyaltyFree) {
          customerUpdate.promoRidesUsed = admin.firestore.FieldValue.increment(1);
        }

        const storedPaid = customer.eligiblePaidRidesCount;
        const paidBase = storedPaid == null
          ? Math.max(
              0,
              Math.trunc(Number(customer.completedRidesCount) || 0) -
                Math.trunc(Number(customer.loyaltyFreeRidesRedeemed) || 0),
            )
          : Math.trunc(Number(storedPaid) || 0);
        const nextPaid = isLoyaltyFree ? paidBase : paidBase + 1;
        customerUpdate.eligiblePaidRidesCount = nextPaid;

        if (isLoyaltyFree) {
          const remaining = Math.max(
            0,
            Math.trunc(Number(customer.loyaltyFreeRidesRemaining) || 0) - 1,
          );
          customerUpdate.loyaltyFreeRidesRemaining = remaining;
          customerUpdate.loyaltyFreeRidesRedeemed =
            admin.firestore.FieldValue.increment(1);
        } else if (loyaltyConfig.enabled) {
          const campaignOwnsFreeRides = liveFreeRidePromos.some((promo) =>
            campaignOwnsCustomerFreeRide(promo, ride),
          );
          // A live campaign that counts this ride grants the free ride itself.
          if (!campaignOwnsFreeRides) {
            const owed = loyaltyCyclesOwed(
              nextPaid,
              loyaltyConfig.ridesRequired,
              loyaltyConfig.repeats,
              customer.loyaltyFreeRidesEarned,
            );
            if (owed > 0) {
              customerUpdate.loyaltyFreeRidesRemaining =
                admin.firestore.FieldValue.increment(owed);
              customerUpdate.loyaltyFreeRidesEarned =
                admin.firestore.FieldValue.increment(owed);
              grantedFreeRides = owed;
              grantedCustomerId = customerId;
            }
          }
        }

        tx.set(
          db().collection("users").doc(customerId),
          customerUpdate,
          { merge: true },
        );
      }
      return true;
    });

    if (grantedFreeRides > 0 && grantedCustomerId && typeof sendToToken === "function") {
      try {
        const customerDoc = await db().collection("users").doc(grantedCustomerId).get();
        const token = customerDoc.data()?.fcmToken || null;
        await sendToToken(
          token,
          "مشوارك القادم مجاني",
          "مشوارك القادم مجاني",
          {
            type: "loyalty_free_ride",
            titleAr: "مشوارك القادم مجاني",
            bodyAr: "مشوارك القادم مجاني",
          },
          "customer_ride_accepted",
        );
      } catch (error) {
        functions.logger.warn("loyalty free ride notify failed", {
          customerId: grantedCustomerId,
          message: error.message,
        });
      }
    }

    if (applied === "private") {
      return referralAdminOnly
        ? false
        : { ok: true, commercialAccounting: "excluded" };
    }
    return referralAdminOnly ? applied === true : { ok: true };
  }

  const confirmCashCollected = functions.https.onCall((data, context) => confirmCashInternal(data, context));

  /**
   * Administrative cancel / stuck-ride closeout.
   * Idempotent for missing or already-terminal rides. Does not reverse wallets,
   * commissions, or rewards. Refuses rides that already settled earnings.
   */
  const adminCancelActiveRide = functions.https.onCall(async (data, context) => {
    if (!assertAdminPermissionAny) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Admin cancellation is not configured.",
      );
    }
    await assertAdminPermissionAny(context, ["activeRides", "rideHistory"]);
    const rideId = String((data && data.rideId) || "").trim();
    const cancelReason = String((data && data.reason) || "").trim();
    if (!rideId) {
      throw new functions.https.HttpsError("invalid-argument", "Ride id required.");
    }
    if (cancelReason.length < 3) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "A cancellation reason is required.",
      );
    }
    if (data && data.confirmed === false) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "confirmation_required",
      );
    }
    const rideRef = db().collection("rides").doc(rideId);
    let cancelled = false;
    let blockedReason = "";
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) return;
      const ride = snap.data() || {};
      const status = String(ride.status || "");
      if (status === "completed" || status === "cancelled") return;
      if (ride.earningsApplied === true || ride.cashCollectedByDriver === true) {
        blockedReason = "settled_ride";
        return;
      }

      const assignedDriverId = String(ride.driverId || "");
      const driverRef = assignedDriverId
        ? db().collection("drivers").doc(assignedDriverId)
        : null;
      const driverSnap = driverRef ? await tx.get(driverRef) : null;
      const release = ride.referralVersion === REFERRAL_VERSION
        ? await referrals.readTransition(tx, rideId, "released") : null;
      const campaignRelease = await campaignOps.planRelease(tx, ride, rideId);
      release?.write();
      campaignRelease?.write();

      tx.update(rideRef, {
        status: "cancelled",
        cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
        cancelledBy: "admin",
        adminCancelSource: "admin_dashboard",
        cancelReason: cancelReason.slice(0, 300),
        offeredDriverIds: [],
        notifyDrivers: true,
        notifyCustomer: true,
        adminCancelledBy: context.auth.uid,
        ...(release ? { referralSettlement: "released" } : {}),
      });
      if (driverRef && driverSnap?.exists) {
        tx.update(driverRef, {
          hasActiveRide: false,
          operationalStatus: "available",
        });
      }
      cancelled = true;
    });
    if (blockedReason === "settled_ride") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Cannot administratively cancel a ride that already settled earnings.",
      );
    }
    try {
      await db().collection("adminAuditLogs").add({
        adminId: context.auth.uid,
        action: cancelled ? "ride.admin_cancelled" : "ride.admin_cancel_noop",
        entityType: "ride",
        entityId: rideId,
        details: {
          reason: cancelReason.slice(0, 300),
          cancelled,
        },
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (error) {
      functions.logger.warn("adminCancelActiveRide audit failed", {
        rideId,
        message: error && error.message ? error.message : String(error),
      });
    }
    return { ok: true, cancelled };
  });

  const cancelRide = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    const cancelledByRole = String(data.cancelledBy || "customer").trim();
    const rideRef = db().collection("rides").doc(rideId);
    let penaltyInput = null;

    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) return;
      const ride = snap.data() || {};
      const status = String(ride.status || "");
      if (status === "completed" || status === "cancelled") return;

      const uid = context.auth.uid;
      const isCustomer = String(ride.customerId || "") === uid;
      const isDriver = String(ride.driverId || "") === uid;
      if (!isCustomer && !isDriver) {
        throw new functions.https.HttpsError("permission-denied", "Not your ride.");
      }
      if (isCustomer) {
        const customerPlan = resolveCustomerCancel(ride, {
          tripCompleted: data.tripCompleted === true,
        });
        if (customerPlan.action === "noop") return;
        if (customerPlan.action === "blocked") {
          throw new functions.https.HttpsError(
            "failed-precondition",
            "Ride can no longer be cancelled after it has started.",
          );
        }
        if (customerPlan.action === "report_completed") {
          tx.update(rideRef, {
            customerReportedTripCompleted: true,
            customerReportedTripCompletedAt: FieldValue.serverTimestamp(),
          });
          return;
        }
      }

      const role = isDriver ? "driver" : ride.referralVersion === REFERRAL_VERSION
        ? "customer" : cancelledByRole || "customer";
      const plan = isDriver ? planDriverCancel(ride, uid) : { action: "cancel" };
      if (plan.action === "reject") {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "Ride can no longer be cancelled after it has started.",
        );
      }
      const assignedDriverId = String(ride.driverId || "");
      if (plan.action === "redistribute") {
        tx.update(rideRef, {
          status: "searching",
          driverId: admin.firestore.FieldValue.delete(),
          offeredDriverIds: [],
          rejectedDriverIds: plan.rejectedDriverIds,
          notifyDrivers: false,
          notifyCustomer: true,
          searchRestartedAt: admin.firestore.FieldValue.serverTimestamp(),
          redistributionReason: "driver_cancelled_before_start",
          lastDriverCancelAt: admin.firestore.FieldValue.serverTimestamp(),
          lastDriverCancelId: uid,
        });
        tx.set(db().collection("rideDriverCancels").doc(), {
          rideId,
          driverId: uid,
          customerId: String(ride.customerId || ""),
          districtId: String(ride.districtId || ""),
          subDistrictId: String(ride.subDistrictId || ""),
          previousStatus: status,
          reason: "driver_cancelled_before_start",
          cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      } else if (plan.action !== "noop") {
        const release = ride.referralVersion === REFERRAL_VERSION
          ? await referrals.readTransition(tx, rideId, "released") : null;
        const campaignRelease = await campaignOps.planRelease(tx, ride, rideId);
        release?.write();
        campaignRelease?.write();
        let driverSnapForCancel = null;
        if (assignedDriverId) {
          driverSnapForCancel = await tx.get(
            db().collection("drivers").doc(assignedDriverId),
          );
        }
        const cancelReason = String(data.cancelReason || data.reason || "").trim();
        const monitoring = cancellationMonitoringFields(
          driverSnapForCancel ? driverSnapForCancel.data() || {} : {},
          ride,
          status,
        );
        tx.update(rideRef, {
          status: "cancelled",
          cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
          cancelledBy: role,
          offeredDriverIds: [],
          notifyDrivers: false,
          notifyCustomer: false,
          ...(cancelReason ? { cancelReason } : {}),
          ...monitoring,
          ...(release ? { referralSettlement: "released" } : {}),
        });
      }

      if (assignedDriverId && plan.action !== "noop") {
        tx.update(db().collection("drivers").doc(assignedDriverId), {
          hasActiveRide: false,
          operationalStatus: "available",
        });
      }
      if (skipsCommercialAccounting(ride)) {
        // A private test cancellation releases the driver and does not
        // change cancellation statistics or penalties.
      } else if (role === "customer" && ride.customerId) {
        tx.update(db().collection("users").doc(String(ride.customerId)), {
          cancelledRidesCount: admin.firestore.FieldValue.increment(1),
        });
      } else if (role === "driver" && assignedDriverId) {
        tx.update(db().collection("drivers").doc(assignedDriverId), {
          cancelledRidesCount: admin.firestore.FieldValue.increment(1),
        });
        penaltyInput = {
          rideId,
          driverId: assignedDriverId,
          reason: String(data.cancelReason || data.reason || ""),
          appBuild: Number(data.appBuild) || 0,
          previousStatus: status,
        };
      }
    });

    if (penaltyInput) {
      try {
        await applyDriverCancellationPenalty(db(), penaltyInput);
      } catch (error) {
        functions.logger.error("driver cancellation penalty skipped", {
          rideId,
          message: error && error.message,
        });
      }
    }

    return { ok: true };
  });

  const reportCustomerTripCompleted = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    if (!rideId) {
      throw new functions.https.HttpsError("invalid-argument", "rideId required.");
    }
    const rideRef = db().collection("rides").doc(rideId);
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) return;
      const ride = snap.data() || {};
      if (String(ride.customerId || "") !== context.auth.uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your ride.");
      }
      const plan = resolveCustomerCancel(ride, { tripCompleted: true });
      if (plan.action !== "report_completed") return;
      tx.update(rideRef, {
        customerReportedTripCompleted: true,
        customerReportedTripCompletedAt: FieldValue.serverTimestamp(),
      });
    });
    return { ok: true };
  });

  const syncDriverRideActions = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    if (!rideId) {
      throw new functions.https.HttpsError("invalid-argument", "rideId required.");
    }
    const raw = Array.isArray(data.actions) ? data.actions : [];
    const names = [];
    for (const item of raw) {
      const action = typeof item === "string"
        ? item
        : String((item && item.action) || "");
      if (["arrived", "start", "complete", "cash"].includes(action)) {
        names.push(action);
      }
    }
    if (!names.length) return { ok: true, applied: [] };

    const rideRef = db().collection("rides").doc(rideId);
    const lifecycle = names.filter((action) => action !== "cash");
    const wantsCash = names.includes("cash");
    let applied = [];

    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) {
        throw new functions.https.HttpsError("not-found", "ride_not_found");
      }
      const ride = snap.data() || {};
      if (String(ride.driverId || "") !== context.auth.uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your ride.");
      }
      const result = applyDriverActions(ride, lifecycle);
      if (!result.ok) {
        throw new functions.https.HttpsError("failed-precondition", result.code);
      }
      applied = result.applied.slice();
      const patch = driverOfflinePatch(ride, result.ride);
      if (Object.keys(patch).length) {
        tx.update(rideRef, patch);
        const op = driverStatusForRide(result.ride.status);
        if (op) {
          tx.update(db().collection("drivers").doc(context.auth.uid), {
            operationalStatus: op,
            ...(op === "available" ? { hasActiveRide: false } : {}),
          });
        }
      }
    });

    if (wantsCash) {
      await confirmCashInternal({ rideId }, context);
      applied.push("cash");
    }
    return { ok: true, applied };
  });

  const assignNearestDriver = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    const exclude = Array.isArray(data.excludeDriverIds)
      ? data.excludeDriverIds.map(String)
      : [];
    const result = await assignNearestDriverInternal(rideId, exclude);
    return { ok: true, ...result };
  });

  const submitDriverRating = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const rideId = String(data.rideId || "").trim();
    const rating = Math.trunc(Number(data.rating) || 0);
    const feedback = String(data.feedback || "").trim().slice(0, 500);
    if (rating < 1 || rating > 5) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Rating must be between 1 and 5.",
      );
    }

    const rideRef = db().collection("rides").doc(rideId);
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) {
        throw new functions.https.HttpsError("not-found", "ride_not_found");
      }
      const ride = snap.data() || {};
      if (String(ride.customerId || "") !== context.auth.uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your ride.");
      }
      if (String(ride.status || "") !== "completed") {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "ride_not_completed",
        );
      }
      if (ride.driverRating != null) {
        return;
      }

      if (skipsCommercialAccounting(ride)) {
        tx.update(rideRef, {
          driverRating: rating,
          driverFeedback: feedback,
          ratedAt: admin.firestore.FieldValue.serverTimestamp(),
          privateTestingRatingExcluded: true,
        });
        return;
      }

      tx.update(rideRef, {
        driverRating: rating,
        driverFeedback: feedback,
        ratedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      const driverId = String(ride.driverId || "");
      if (driverId) {
        const driverRef = db().collection("drivers").doc(driverId);
        const driverSnap = await tx.get(driverRef);
        const driverData = driverSnap.data() || {};
        const oldCount = Number(driverData.ratingCount) || 0;
        const oldRating = Number(driverData.rating);
        const base = Number.isFinite(oldRating) ? oldRating : 5;
        const newCount = oldCount + 1;
        const newRating = (base * oldCount + rating) / newCount;
        tx.update(driverRef, {
          rating: newRating,
          ratingCount: newCount,
        });
      }
    });

    return { ok: true };
  });

  const applyPendingRideEarnings = functions.https.onCall(async (data, context) => {
    if (!assertAdminPermissionAny) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Admin permission helper missing.",
      );
    }
    await assertAdminPermissionAny(context, ["earnings", "wallet", "overview"]);
    const rideIdFilter = String(data.rideId || "").trim();
    const limit = Math.min(Math.max(Math.trunc(Number(data.limit) || 100), 1), 200);
    let snapshot;
    if (rideIdFilter) {
      const one = await db().collection("rides").doc(rideIdFilter).get();
      snapshot = { docs: one.exists ? [one] : [] };
    } else {
      snapshot = await db()
        .collection("rides")
        .where("cashCollectedByDriver", "==", true)
        .limit(limit)
        .get();
    }

    let applied = 0;

    for (const doc of snapshot.docs) {
      const rideRef = doc.ref;
      if (doc.data()?.referralVersion === REFERRAL_VERSION) {
        if (await confirmCashInternal({ rideId: doc.id }, context, true)) applied += 1;
        continue;
      }
      let didApply = false;
      // eslint-disable-next-line no-await-in-loop
      await db().runTransaction(async (tx) => {
        didApply = false;
        const snap = await tx.get(rideRef);
        if (!snap.exists) return;
        const ride = snap.data() || {};
        if (ride.referralVersion === REFERRAL_VERSION) return;
        if (skipsCommercialAccounting(ride)) {
          if (ride.earningsApplied === true) return;
          const privateStatus = String(ride.status || "");
          if (privateStatus !== "awaitingCashPayment" && privateStatus !== "completed") {
            return;
          }
          const privateDriverId = String(ride.driverId || "");
          tx.update(rideRef, {
            status: "completed",
            completedAt: ride.completedAt || admin.firestore.FieldValue.serverTimestamp(),
            cashCollectedByDriver: true,
            earningsApplied: true,
            walletCommissionApplied: true,
            walletCommissionChargedIqd: 0,
            commercialAccountingExcluded: true,
          });
          if (privateDriverId) {
            tx.update(db().collection("drivers").doc(privateDriverId), {
              hasActiveRide: false,
              operationalStatus: "available",
            });
          }
          didApply = true;
          return;
        }
        if (ride.earningsApplied === true) {
          if (String(ride.status || "") !== "completed") {
            tx.update(rideRef, {
              status: "completed",
              completedAt:
                ride.completedAt || admin.firestore.FieldValue.serverTimestamp(),
            });
          }
          return;
        }
        const status = String(ride.status || "");
        if (status === "cancelled") return;
        if (status !== "awaitingCashPayment" && status !== "completed") return;

        const fare = Math.trunc(Number(ride.fareAmountIqd) || 0);
        const driverId = String(ride.driverId || "");
        const subId = String(ride.subDistrictId || "");
        let driverSnapForStats = null;
        if (driverId) {
          driverSnapForStats = await tx.get(db().collection("drivers").doc(driverId));
        }
        let commissionPercent = Number(ride.commissionPercent);
        if (!Number.isFinite(commissionPercent)) {
          commissionPercent = await resolveCommissionPercent(subId, { tx });
        }
        const split = rideCommissionSplit(ride, fare, commissionPercent, false);
        if (split.blocked) return;
        const {
          platformCommissionIqd,
          driverEarningsIqd,
          commissionPercent: appliedPercent,
        } = split;

        tx.update(rideRef, {
          status: "completed",
          completedAt: admin.firestore.FieldValue.serverTimestamp(),
          commissionPercent: appliedPercent,
          platformCommissionIqd,
          driverEarningsIqd,
          earningsApplied: true,
        });

        if (driverId) {
          tx.update(db().collection("drivers").doc(driverId), {
            totalFareCollectedIqd: admin.firestore.FieldValue.increment(fare),
            totalPlatformCommissionIqd: admin.firestore.FieldValue.increment(
              platformCommissionIqd,
            ),
            totalDriverEarningsIqd: admin.firestore.FieldValue.increment(
              driverEarningsIqd,
            ),
            completedRidesCount: admin.firestore.FieldValue.increment(1),
            hasActiveRide: false,
            operationalStatus: "available",
            ...dashboardCounterPatch(
              driverSnapForStats ? driverSnapForStats.data() : {},
              driverEarningsIqd,
            ),
          });
        }
        didApply = true;
      });
      if (didApply) applied += 1;
    }

    return { ok: true, applied };
  });

  const onRideDispatchSync = functions.firestore
    .document("rides/{rideId}")
    .onWrite(async (change, context) => {
      if (!change.after.exists) return;
      const before = change.before.exists ? change.before.data() || {} : null;
      const ride = change.after.data() || {};
      const status = String(ride.status || "");
      if (String(ride.driverId || "").trim()) return;
      const offered = Array.isArray(ride.offeredDriverIds)
        ? ride.offeredDriverIds
        : [];
      if (offered.length > 0) return;
      if (ride.fareEscalationHoldDispatch === true) return;

      const beforeStatus = before ? String(before.status || "") : "";
      const isNewRide = before == null;
      const needsDispatch =
        status === "searching" &&
        (isNewRide || beforeStatus !== "searching");
      const rematchedAfterReject =
        status === "searching" && beforeStatus === "matched";
      if (!needsDispatch && !rematchedAfterReject) return;

      const rejectedExclude = Array.isArray(ride.rejectedDriverIds)
        ? ride.rejectedDriverIds.map(String)
        : [];

      try {
        await assignNearestDriverInternal(context.params.rideId, rejectedExclude);
      } catch (error) {
        if (error.code !== "failed-precondition") {
          functions.logger.warn("onRideDispatchSync failed", {
            rideId: context.params.rideId,
            message: error.message,
          });
        }
      }
    });

  async function runFareEscalationPass(nowMs = Date.now()) {
    const cfgSnap = await db().collection("config").doc("pricing").get();
    const config = (cfgSnap.data() || {}).fareEscalation;
    if (!fareEscalationCanRun(normalizeFareEscalation(config))) {
      return { checked: 0, increased: 0 };
    }
    let checked = 0;
    let increased = 0;
    for (const status of ["searching", "matched"]) {
      const snap = await db()
        .collection("rides")
        .where("fareEscalationConsent", "==", true)
        .where("status", "==", status)
        .limit(20)
        .get();
      for (const doc of snap.docs) {
        checked += 1;
        const ride = doc.data() || {};
        if (skipsCommercialAccounting(ride)) continue;
        const due = fareEscalationDecision({
          ride,
          config,
          nowMs,
          eligibleDriverCount: 1,
        });
        if (due.action === "wait" || due.action === "ignore" || due.action === "stop") {
          continue;
        }
        const counted = await assignNearestDriverInternal(doc.id, [], {
          dryRun: true,
          requireFareEscalationSupport: true,
          reconsiderRejected: true,
        });
        const decision = fareEscalationDecision({
          ride,
          config,
          nowMs,
          eligibleDriverCount: counted.count,
        });
        if (decision.action === "defer") {
          await doc.ref.set(
            { fareEscalationNextAtMs: decision.nextAtMs },
            { merge: true },
          );
          continue;
        }
        if (decision.action !== "increase") continue;
        const applied = await db().runTransaction(async (tx) => {
          const freshSnap = await tx.get(doc.ref);
          const fresh = freshSnap.data() || {};
          if (Math.trunc(Number(fresh.fareEscalationStage) || 0) !== decision.stage - 1) {
            return false;
          }
          if (fresh.driverId || fresh.fareEscalationLocked === true) return false;
          const freshStatus = String(fresh.status || "");
          if (freshStatus !== "searching" && freshStatus !== "matched") return false;
          tx.set(
            doc.ref,
            {
              fareAmountIqd: decision.fareAmountIqd,
              fareEscalationStage: decision.stage,
              fareEscalationAmountIqd: decision.amount,
              fareEscalationNextAtMs: decision.nextAtMs,
              fareEscalationHoldDispatch: true,
              notifyDrivers: false,
            },
            { merge: true },
          );
          return true;
        });
        if (!applied) continue;
        increased += 1;
        try {
          await assignNearestDriverInternal(doc.id, [], {
            requireFareEscalationSupport: true,
            reconsiderRejected: true,
          });
        } catch (error) {
          if (!error || error.code !== "failed-precondition") throw error;
        }
      }
    }
    return { checked, increased };
  }

  return {
    createRide,
    createReferralRide,
    acceptRide,
    markArrivedAtPickup,
    rejectRide,
    startRide,
    endRideAwaitingCash,
    confirmCashCollected,
    cancelRide,
    adminCancelActiveRide,
    reportCustomerTripCompleted,
    syncDriverRideActions,
    assignNearestDriver,
    onRideDispatchSync,
    submitDriverRating,
    applyPendingRideEarnings,
    runFareEscalationPass,
  };
}

module.exports = { createRidesModule };
