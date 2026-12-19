/** Promotional subsidy math. The cap is not a maximum eligible fare. */
const MIN_BUILD = 197;
const { pointInsideSub } = require("./driver_work_area");

const COUNTER_FIELDS = [
  "reservedRides",
  "completedRides",
  "cancelledRides",
  "reservedBudgetIqd",
  "spentBudgetIqd",
  "eligibleCustomers",
  "statsUpdatedAt",
];

const LIVE_STATUSES = new Set(["active", "scheduled"]);

function intValue(value) {
  return Math.max(0, Math.trunc(Number(value) || 0));
}

function fareIsEligible(originalFareIqd, campaign) {
  const fare = intValue(originalFareIqd);
  if (fare <= 0) return false;
  const minFare = intValue(campaign && campaign.minEligibleFareIqd);
  const maxFare = intValue(campaign && campaign.maxEligibleFareIqd);
  if (minFare > 0 && fare < minFare) return false;
  if (maxFare > 0 && fare > maxFare) return false;
  return true;
}

function discountForFare(originalFareIqd, campaign) {
  const fare = intValue(originalFareIqd);
  const cap = intValue(campaign && campaign.maxDiscountIqd);
  const type = String((campaign && campaign.discountType) || "fixed");
  if (!fareIsEligible(fare, campaign)) return 0;
  if (type === "percent") {
    const percent = Math.min(100, Math.max(0, Math.trunc(Number(campaign.percent) || 0)));
    const raw = Math.round((fare * percent) / 100);
    const limited = cap > 0 ? Math.min(raw, cap) : raw;
    return Math.min(fare, limited);
  }
  if (cap === 0) return 0;
  return Math.min(fare, cap);
}

function customerPays(originalFareIqd, discountIqd) {
  return Math.max(0, Math.trunc(originalFareIqd) - Math.trunc(discountIqd));
}

function settlement(originalFareIqd, discountIqd, commissionPercent) {
  const original = intValue(originalFareIqd);
  const discount = Math.min(original, intValue(discountIqd));
  const percent = Math.min(100, Math.max(0, Number(commissionPercent) || 0));
  const commission = Math.round((original * percent) / 100);
  return {
    originalFareIqd: original,
    customerPaymentIqd: original - discount,
    companyCompensationIqd: discount,
    commissionIqd: commission,
    netEarningsIqd: original - commission,
  };
}

function remaining(campaign) {
  const rideLimit = intValue(campaign && campaign.rideLimit);
  const budget = intValue(campaign && campaign.budgetIqd);
  const reservedRides = intValue(campaign && campaign.reservedRides);
  const completedRides = intValue(campaign && campaign.completedRides);
  const reservedBudget = intValue(campaign && campaign.reservedBudgetIqd);
  const spentBudget = intValue(campaign && campaign.spentBudgetIqd);
  return {
    rides: Math.max(0, rideLimit - reservedRides - completedRides),
    budget: Math.max(0, budget - reservedBudget - spentBudget),
  };
}

function campaignStats(campaign, eligibleCustomers) {
  const left = remaining(campaign || {});
  return {
    eligibleCustomers: intValue(
      eligibleCustomers != null ? eligibleCustomers : campaign && campaign.eligibleCustomers,
    ),
    reservedRides: intValue(campaign && campaign.reservedRides),
    completedRides: intValue(campaign && campaign.completedRides),
    remainingRides: left.rides,
    spentBudgetIqd: intValue(campaign && campaign.spentBudgetIqd),
    remainingBudgetIqd: left.budget,
    reservedBudgetIqd: intValue(campaign && campaign.reservedBudgetIqd),
    budgetIqd: intValue(campaign && campaign.budgetIqd),
    rideLimit: intValue(campaign && campaign.rideLimit),
  };
}

function reserveAllowance(campaign, discountIqd) {
  const discount = intValue(discountIqd);
  const left = remaining(campaign);
  if (left.rides < 1) return { accepted: false, reason: "rides_exhausted" };
  if (discount <= 0 || left.budget < discount) {
    return { accepted: false, reason: "budget_exhausted" };
  }
  return {
    accepted: true,
    reservedRides: intValue(campaign.reservedRides) + 1,
    reservedBudgetIqd: intValue(campaign.reservedBudgetIqd) + discount,
  };
}

function releaseAllowance(campaign, discountIqd) {
  const discount = intValue(discountIqd);
  const reservedRides = intValue(campaign && campaign.reservedRides);
  const reservedBudget = intValue(campaign && campaign.reservedBudgetIqd);
  return {
    reservedRides: Math.max(0, reservedRides - 1),
    reservedBudgetIqd: Math.max(0, reservedBudget - discount),
    cancelledRides: intValue(campaign && campaign.cancelledRides) + 1,
  };
}

function consumeAllowance(campaign, discountIqd) {
  const discount = intValue(discountIqd);
  const released = releaseAllowance(campaign, discount);
  return {
    reservedRides: released.reservedRides,
    reservedBudgetIqd: released.reservedBudgetIqd,
    completedRides: intValue(campaign && campaign.completedRides) + 1,
    spentBudgetIqd: intValue(campaign && campaign.spentBudgetIqd) + discount,
  };
}

function millis(value) {
  if (!value) return 0;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (typeof value._seconds === "number") return value._seconds * 1000;
  if (typeof value.seconds === "number") return value.seconds * 1000;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : 0;
}

function rideCompletedAtMs(ride) {
  return millis(ride && (ride.completedAt || ride.endedAt || ride.updatedAt || ride.createdAt));
}

function rideIsCompletedPaid(ride) {
  if (!ride || String(ride.status || "") !== "completed") return false;
  const customerPaid = intValue(ride.fareAmountIqd);
  const campaignPaid = intValue(ride.campaignCustomerPaysIqd);
  return customerPaid > 0 || campaignPaid > 0;
}

function qualificationWindow(campaign, nowMs) {
  const now = Number(nowMs) || Date.now();
  const periodDays = intValue(campaign && campaign.qualificationPeriodDays);
  const start = millis(campaign && campaign.qualificationStartAt) ||
    Number(campaign && campaign.qualificationStartAtMs) || 0;
  const end = millis(campaign && campaign.qualificationEndAt) ||
    Number(campaign && campaign.qualificationEndAtMs) || 0;
  let from = start;
  if (periodDays > 0) {
    const lookback = now - periodDays * 24 * 60 * 60 * 1000;
    from = from ? Math.max(from, lookback) : lookback;
  }
  return { from, to: end || 0 };
}

function countCompletedPaidRides(rides, campaign, nowMs) {
  const window = qualificationWindow(campaign || {}, nowMs);
  let count = 0;
  for (const ride of rides || []) {
    if (!rideIsCompletedPaid(ride)) continue;
    const at = rideCompletedAtMs(ride);
    if (window.from && at && at < window.from) continue;
    if (window.to && at && at >= window.to) continue;
    count += 1;
  }
  return count;
}

function customerCriteriaReason(campaign, input) {
  const completed = intValue(input && input.customerCompletedRides);
  const audience = String((campaign && campaign.audience) || "all");
  if (audience === "new" && completed > 0) return "audience";
  if (audience === "existing" && completed <= 0) return "audience";
  const paid = intValue(input && input.customerCompletedPaidRides);
  const requiredPaid = intValue(campaign && campaign.requiredCompletedPaidRides);
  if (requiredPaid > 0 && paid < requiredPaid) return "paid_rides";
  const maxPaid = intValue(campaign && campaign.maxCompletedPaidRides);
  if (maxPaid > 0 && paid > maxPaid) return "paid_rides";
  const used = intValue(input && input.customerUses);
  const perCustomer = intValue(campaign && campaign.maxRidesPerCustomer);
  if (perCustomer > 0 && used >= perCustomer) return "customer_limit";
  return "";
}

function needsPaidRideHistory(campaign) {
  if (!campaign) return false;
  return intValue(campaign.requiredCompletedPaidRides) > 0 ||
    intValue(campaign.maxCompletedPaidRides) > 0 ||
    intValue(campaign.qualificationPeriodDays) > 0 ||
    Boolean(millis(campaign.qualificationStartAt) || campaign.qualificationStartAtMs) ||
    Boolean(millis(campaign.qualificationEndAt) || campaign.qualificationEndAtMs);
}

function eligibility(campaign, input) {
  if (!campaign || campaign.enabled !== true) return "disabled";
  const build = Number(input.appBuild);
  if (!Number.isFinite(build) || build < MIN_BUILD) return "version";
  if (input.otherDiscount === true && campaign.allowStacking !== true) return "stacking";
  const status = String(campaign.status || "draft");
  if (status === "paused" || status === "stopped" || status === "draft" || status === "completed") {
    return "inactive";
  }
  const now = Number(input.nowMs) || Date.now();
  const start = Number(campaign.startAtMs) || millis(campaign.startAt) || 0;
  const end = Number(campaign.endAtMs) || millis(campaign.endAt) || 0;
  if (start && now < start) return "not_started";
  if (end && now >= end) return "expired";
  if (!LIVE_STATUSES.has(status)) return "inactive";
  const areas = Array.isArray(campaign.areaIds) ? campaign.areaIds.map(String) : [];
  if (campaign.allAreas !== true && !areas.includes(String(input.pickupAreaId || ""))) {
    return "area";
  }
  const cross = input.destinationAreaId && input.destinationAreaId !== input.pickupAreaId;
  const scope = String(campaign.scope || "both");
  if (scope === "local" && cross) return "scope";
  if (scope === "cross_area" && !cross) return "scope";
  const completed = intValue(input.customerCompletedRides);
  const audience = String(campaign.audience || "all");
  if (audience === "new" && completed > 0) return "audience";
  if (audience === "existing" && completed <= 0) return "audience";
  const paid = intValue(input.customerCompletedPaidRides);
  const requiredPaid = intValue(campaign.requiredCompletedPaidRides);
  if (requiredPaid > 0 && paid < requiredPaid) return "paid_rides";
  const maxPaid = intValue(campaign.maxCompletedPaidRides);
  if (maxPaid > 0 && paid > maxPaid) return "paid_rides";
  if (input.originalFareIqd != null && !fareIsEligible(input.originalFareIqd, campaign)) {
    return "fare";
  }
  const used = intValue(input.customerUses);
  const perCustomer = intValue(campaign.maxRidesPerCustomer);
  if (perCustomer > 0 && used >= perCustomer) return "customer_limit";
  const left = remaining(campaign);
  if (left.rides < 1) return "rides_exhausted";
  if (left.budget < 1) return "budget_exhausted";
  return "";
}

function campaignForMath(data, enabled) {
  return {
    ...data,
    enabled: enabled === true,
    startAtMs: millis(data.startAt) || Number(data.startAtMs) || 0,
    endAtMs: millis(data.endAt) || Number(data.endAtMs) || 0,
    qualificationStartAtMs: millis(data.qualificationStartAt) ||
      Number(data.qualificationStartAtMs) || 0,
    qualificationEndAtMs: millis(data.qualificationEndAt) ||
      Number(data.qualificationEndAtMs) || 0,
  };
}

function abuseFlags(input) {
  const flags = [];
  const age = Number(input.accountAgeMinutes);
  if (Number.isFinite(age) && age >= 0 && age < 60) flags.push("new_account");
  if (Number(input.customerCampaignRides) >= 3) flags.push("repeated_customer");
  if (Number(input.pairCampaignRides) >= 3) flags.push("repeated_customer_driver_pair");
  if (Number(input.cancelledCampaignRides) >= 3) flags.push("repeated_cancellation");
  const duration = Number(input.rideDurationSeconds);
  if (Number.isFinite(duration) && duration >= 0 && duration < 60) flags.push("very_short_ride");
  return flags;
}

function timestampFromMs(admin, value) {
  const ms = Number(value);
  if (!Number.isFinite(ms) || ms <= 0) return null;
  return admin.firestore.Timestamp.fromMillis(Math.trunc(ms));
}

function normalizeCampaignConfig(data, admin) {
  const name = String((data && data.name) || "").trim();
  const rideLimit = intValue(data && data.rideLimit);
  const budgetIqd = intValue(data && data.budgetIqd);
  const maxDiscountIqd = intValue(data && data.maxDiscountIqd);
  const percent = Math.min(100, intValue(data && data.percent));
  const discountType = String((data && data.discountType) || "fixed");
  const allAreas = data && data.allAreas === true;
  const areaIds = Array.isArray(data && data.areaIds)
    ? [...new Set(data.areaIds.map((id) => String(id || "").trim()).filter(Boolean))]
    : [];
  const startAtMs = Number(data && (data.startAtMs || millis(data.startAt))) || 0;
  const endAtMs = Number(data && (data.endAtMs || millis(data.endAt))) || 0;
  if (!name) return { ok: false, reason: "name" };
  if (rideLimit < 1) return { ok: false, reason: "ride_limit" };
  if (budgetIqd < 1) return { ok: false, reason: "budget" };
  if (discountType === "percent") {
    if (percent < 1) return { ok: false, reason: "percent" };
  } else if (maxDiscountIqd < 1) {
    return { ok: false, reason: "discount" };
  }
  if (!allAreas && areaIds.length < 1) return { ok: false, reason: "areas" };
  if (!startAtMs || !endAtMs || endAtMs <= startAtMs) return { ok: false, reason: "dates" };
  const status = String((data && data.status) || "draft");
  const allowedStatus = new Set(["draft", "scheduled", "active", "paused", "stopped", "completed"]);
  const config = {
    name,
    descriptionAr: String((data && data.descriptionAr) || "").trim(),
    descriptionEn: String((data && data.descriptionEn) || "").trim(),
    imageUrl: String((data && data.imageUrl) || "").trim(),
    discountType: ["fixed", "percent", "free"].includes(discountType) ? discountType : "fixed",
    percent,
    maxDiscountIqd,
    minEligibleFareIqd: intValue(data && data.minEligibleFareIqd),
    maxEligibleFareIqd: intValue(data && data.maxEligibleFareIqd),
    rideLimit,
    maxRidesPerCustomer: intValue(data && data.maxRidesPerCustomer),
    budgetIqd,
    requiredCompletedPaidRides: intValue(data && data.requiredCompletedPaidRides),
    maxCompletedPaidRides: intValue(data && data.maxCompletedPaidRides),
    qualificationPeriodDays: intValue(data && data.qualificationPeriodDays),
    allAreas,
    areaIds,
    scope: ["local", "cross_area", "both"].includes(String(data && data.scope))
      ? String(data.scope)
      : "both",
    audience: ["all", "new", "existing"].includes(String(data && data.audience))
      ? String(data.audience)
      : "all",
    status: allowedStatus.has(status) ? status : "draft",
    notifyCustomers: data && data.notifyCustomers === true,
    allowStacking: data && data.allowStacking === true,
    startAt: timestampFromMs(admin, startAtMs),
    endAt: timestampFromMs(admin, endAtMs),
  };
  const qualificationStart = timestampFromMs(
    admin,
    data && (data.qualificationStartAtMs || millis(data.qualificationStartAt)),
  );
  const qualificationEnd = timestampFromMs(
    admin,
    data && (data.qualificationEndAtMs || millis(data.qualificationEndAt)),
  );
  if (qualificationStart) config.qualificationStartAt = qualificationStart;
  if (qualificationEnd) config.qualificationEndAt = qualificationEnd;
  return { ok: true, config };
}

function applyCampaignEdit(existing, nextConfig) {
  const current = existing || {};
  const usedRides = intValue(current.reservedRides) + intValue(current.completedRides);
  const committedBudget = intValue(current.reservedBudgetIqd) + intValue(current.spentBudgetIqd);
  if (intValue(nextConfig.rideLimit) < usedRides) {
    return { ok: false, reason: "ride_limit_below_usage" };
  }
  if (intValue(nextConfig.budgetIqd) < committedBudget) {
    return { ok: false, reason: "budget_below_usage" };
  }
  const preserved = {};
  for (const field of COUNTER_FIELDS) {
    if (current[field] !== undefined) preserved[field] = current[field];
  }
  return {
    ok: true,
    data: {
      ...nextConfig,
      ...preserved,
      reservedRides: intValue(current.reservedRides),
      completedRides: intValue(current.completedRides),
      cancelledRides: intValue(current.cancelledRides),
      reservedBudgetIqd: intValue(current.reservedBudgetIqd),
      spentBudgetIqd: intValue(current.spentBudgetIqd),
    },
  };
}

function emptyCounters() {
  return {
    reservedRides: 0,
    completedRides: 0,
    cancelledRides: 0,
    reservedBudgetIqd: 0,
    spentBudgetIqd: 0,
    eligibleCustomers: 0,
  };
}

async function loadCompletedRides(db, customerId, tx) {
  const query = db.collection("rides")
    .where("customerId", "==", customerId)
    .where("status", "==", "completed")
    .limit(80);
  const snap = tx ? await tx.get(query) : await query.get();
  return snap.docs.map((doc) => doc.data() || {});
}

async function paidRideCountFor(db, customerId, campaign, nowMs, tx) {
  if (!needsPaidRideHistory(campaign)) return 0;
  const rides = await loadCompletedRides(db, customerId, tx);
  return countCompletedPaidRides(rides, campaign, nowMs);
}

function createCampaignOps({ admin, functions }) {
  const db = () => admin.firestore();

  function httpsError(code, message) {
    throw new functions.https.HttpsError(code, message);
  }

  async function planReserve(tx, {
    campaignId, rideId, customerId, discountIqd, appBuild,
    originalFareIqd = 0, customerPaysIqd = 0, pickupAreaId = "",
    destinationAreaId = "", campaignName = "", otherDiscount = false,
    customerCompletedRides = 0,
  }) {
    const campaignRef = db().collection("promotionalCampaigns").doc(campaignId);
    const reservationRef = db().collection("promotionalReservations").doc(rideId);
    const usageRef = campaignRef.collection("customers").doc(customerId);
    const masterRef = db().collection("config").doc("promotionalCampaigns");
    const userRef = db().collection("users").doc(customerId);
    const [campaignSnap, reservationSnap, usageSnap, masterSnap, userSnap] = await Promise.all([
      tx.get(campaignRef),
      tx.get(reservationRef),
      tx.get(usageRef),
      tx.get(masterRef),
      tx.get(userRef),
    ]);
    if (reservationSnap.exists && reservationSnap.get("status") === "reserved") {
      return { write() {}, discountIqd: Math.trunc(Number(reservationSnap.get("discountIqd")) || 0), duplicate: true };
    }
    if (reservationSnap.exists && reservationSnap.get("status") === "consumed") {
      httpsError("failed-precondition", "campaign_unavailable");
    }
    if (!campaignSnap.exists) httpsError("failed-precondition", "campaign_unavailable");
    const campaign = campaignForMath(
      campaignSnap.data() || {},
      masterSnap.exists && masterSnap.get("enabled") === true,
    );
    const now = Date.now();
    const paid = await paidRideCountFor(db(), customerId, campaign, now, tx);
    const completed = customerCompletedRides ||
      intValue(userSnap.exists ? userSnap.get("completedRidesCount") : 0);
    const reason = eligibility(campaign, {
      appBuild,
      otherDiscount,
      pickupAreaId,
      destinationAreaId: destinationAreaId || pickupAreaId,
      customerCompletedRides: completed,
      customerCompletedPaidRides: paid,
      customerUses: intValue(usageSnap.exists ? usageSnap.get("count") : 0),
      originalFareIqd,
      nowMs: now,
    });
    const expectedDiscount = discountForFare(originalFareIqd, campaign);
    if (reason || expectedDiscount !== intValue(discountIqd) || expectedDiscount <= 0) {
      httpsError("failed-precondition", "campaign_unavailable");
    }
    const decision = reserveAllowance(campaign, expectedDiscount);
    if (!decision.accepted) httpsError("failed-precondition", "campaign_unavailable");
    return {
      discountIqd: expectedDiscount,
      duplicate: false,
      write() {
        tx.set(campaignRef, {
          reservedRides: decision.reservedRides,
          reservedBudgetIqd: decision.reservedBudgetIqd,
        }, { merge: true });
        tx.set(usageRef, {
          count: admin.firestore.FieldValue.increment(1),
        }, { merge: true });
        tx.set(reservationRef, {
          campaignId,
          rideId,
          customerId,
          discountIqd: expectedDiscount,
          originalFareIqd,
          customerPaysIqd,
          pickupAreaId,
          campaignName: campaignName || String(campaign.name || ""),
          status: "reserved",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      },
    };
  }

  async function planRelease(tx, ride, rideId) {
    if (!ride || !ride.campaignId || ride.campaignSettlement !== "reserved") return null;
    const campaignRef = db().collection("promotionalCampaigns").doc(String(ride.campaignId));
    const reservationRef = db().collection("promotionalReservations").doc(rideId);
    const usageRef = campaignRef.collection("customers").doc(String(ride.customerId || "none"));
    const [campaignSnap, reservationSnap, usageSnap] = await Promise.all([
      tx.get(campaignRef),
      tx.get(reservationRef),
      tx.get(usageRef),
    ]);
    if (!reservationSnap.exists || reservationSnap.get("status") !== "reserved") return null;
    const next = releaseAllowance(campaignSnap.data() || {}, ride.campaignDiscountIqd);
    const used = Math.max(0, intValue(usageSnap.exists ? usageSnap.get("count") : 0) - 1);
    return {
      write() {
        tx.set(campaignRef, next, { merge: true });
        tx.set(reservationRef, {
          status: "released",
          releasedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        tx.set(usageRef, { count: used }, { merge: true });
        tx.set(db().collection("rides").doc(rideId), {
          campaignSettlement: "released",
        }, { merge: true });
      },
    };
  }

  async function planConsume(tx, ride, rideId) {
    if (!ride || !ride.campaignId || ride.campaignSettlement !== "reserved") return null;
    const campaignRef = db().collection("promotionalCampaigns").doc(String(ride.campaignId));
    const reservationRef = db().collection("promotionalReservations").doc(rideId);
    const [campaignSnap, reservationSnap] = await Promise.all([
      tx.get(campaignRef),
      tx.get(reservationRef),
    ]);
    if (!reservationSnap.exists || reservationSnap.get("status") !== "reserved") return null;
    const discount = Math.trunc(Number(reservationSnap.get("discountIqd")) || ride.campaignDiscountIqd || 0);
    const next = consumeAllowance(campaignSnap.data() || {}, discount);
    return {
      write() {
        tx.set(campaignRef, next, { merge: true });
        tx.set(reservationRef, {
          status: "consumed",
          driverId: String(ride.driverId || ""),
          commissionIqd: Math.trunc(Number(ride.platformCommissionIqd) || 0),
          consumedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      },
    };
  }

  async function resolveDestinationArea(data) {
    let destinationAreaId = String(data.destinationAreaId || "");
    const destinationLat = Number(data.destinationLat);
    const destinationLng = Number(data.destinationLng);
    if (Number.isFinite(destinationLat) && Number.isFinite(destinationLng)) {
      try {
        const areas = await db().collection("serviceSubDistricts")
          .where("status", "==", "active")
          .limit(30)
          .get();
        for (const area of areas.docs) {
          if (pointInsideSub(area.data() || {}, destinationLat, destinationLng)) {
            destinationAreaId = area.id;
            break;
          }
        }
      } catch (_) {
        destinationAreaId = String(data.pickupAreaId || "");
      }
    }
    if (!destinationAreaId) destinationAreaId = String(data.pickupAreaId || "");
    return destinationAreaId;
  }

  async function preview(data, customerId) {
    const master = await db().collection("config").doc("promotionalCampaigns").get();
    if (!master.exists || master.get("enabled") !== true) return { applied: false };
    const build = Number(data.appBuild);
    if (!Number.isFinite(build) || build < MIN_BUILD) return { applied: false };
    const original = intValue(data.originalFareIqd);
    if (original <= 0) return { applied: false };
    const destinationAreaId = await resolveDestinationArea(data);
    const [activeSnap, scheduledSnap] = await Promise.all([
      db().collection("promotionalCampaigns").where("status", "==", "active").limit(20).get(),
      db().collection("promotionalCampaigns").where("status", "==", "scheduled").limit(20).get(),
    ]);
    const docs = [...activeSnap.docs, ...scheduledSnap.docs];
    const user = await db().collection("users").doc(customerId).get();
    const completed = intValue(user.get("completedRidesCount"));
    let best = null;
    for (const doc of docs) {
      const campaign = campaignForMath(doc.data() || {}, true);
      const usage = await doc.ref.collection("customers").doc(customerId).get();
      const paid = await paidRideCountFor(db(), customerId, campaign, Date.now());
      const reason = eligibility(campaign, {
        appBuild: build,
        otherDiscount: data.otherDiscount === true,
        pickupAreaId: data.pickupAreaId,
        destinationAreaId,
        customerCompletedRides: completed,
        customerCompletedPaidRides: paid,
        customerUses: intValue(usage.get("count")),
        originalFareIqd: original,
        nowMs: Date.now(),
      });
      if (reason) continue;
      const discount = discountForFare(original, campaign);
      const decision = reserveAllowance(campaign, discount);
      if (!decision.accepted) continue;
      if (!best || discount > best.discountIqd) {
        best = {
          applied: true,
          campaignId: doc.id,
          campaignName: String(campaign.name || ""),
          descriptionAr: String(campaign.descriptionAr || ""),
          descriptionEn: String(campaign.descriptionEn || ""),
          discountIqd: discount,
          customerPaysIqd: customerPays(original, discount),
          originalFareIqd: original,
          remainingRides: remaining(campaign).rides,
          endAtMs: campaign.endAtMs || 0,
          maxDiscountIqd: intValue(campaign.maxDiscountIqd),
        };
      }
    }
    return best || { applied: false };
  }

  async function countEligibleCustomers(campaign) {
    const users = await db().collection("users").limit(300).get();
    let eligible = 0;
    const now = Date.now();
    for (const user of users.docs) {
      const role = String(user.get("role") || "");
      if (role === "driver" || role === "manager" || role === "assistant") continue;
      const usage = await db().collection("promotionalCampaigns").doc(String(campaign.id || ""))
        .collection("customers").doc(user.id).get();
      const paid = await paidRideCountFor(db(), user.id, campaign, now);
      const reason = customerCriteriaReason(campaign, {
        customerCompletedRides: intValue(user.get("completedRidesCount")),
        customerCompletedPaidRides: paid,
        customerUses: intValue(usage.get("count")),
      });
      if (!reason) eligible += 1;
    }
    return eligible;
  }

  async function saveCampaign(data, actorId) {
    const parsed = normalizeCampaignConfig(data || {}, admin);
    if (!parsed.ok) httpsError("invalid-argument", parsed.reason);
    if (!data.id) {
      parsed.config.status = parsed.config.status === "scheduled" ? "scheduled" : "draft";
    }
    const ref = data.id
      ? db().collection("promotionalCampaigns").doc(String(data.id))
      : db().collection("promotionalCampaigns").doc();
    const existing = data.id ? await ref.get() : null;
    if (data.id && (!existing || !existing.exists)) {
      httpsError("not-found", "campaign_not_found");
    }
    let payload;
    if (existing && existing.exists) {
      const edited = applyCampaignEdit(existing.data() || {}, parsed.config);
      if (!edited.ok) httpsError("failed-precondition", edited.reason);
      payload = {
        ...edited.data,
        status: String(existing.get("status") || "draft"),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedBy: String(actorId || ""),
      };
    } else {
      payload = {
        ...parsed.config,
        ...emptyCounters(),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        createdBy: String(actorId || ""),
      };
    }
    await ref.set(payload, { merge: true });
    await db().collection("promotionalCampaignAudits").add({
      campaignId: ref.id,
      action: data.id ? "edit" : "create",
      name: parsed.config.name,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      actorId: String(actorId || ""),
    });
    return { ok: true, id: ref.id, status: payload.status };
  }

  async function setCampaignStatus(id, status, actorId) {
    const allowed = new Set(["draft", "scheduled", "active", "paused", "stopped", "completed"]);
    const next = String(status || "");
    if (!id || !allowed.has(next)) httpsError("invalid-argument", "invalid_status");
    const ref = db().collection("promotionalCampaigns").doc(String(id));
    const snap = await ref.get();
    if (!snap.exists) httpsError("not-found", "campaign_not_found");
    await ref.set({
      status: next,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedBy: String(actorId || ""),
    }, { merge: true });
    await db().collection("promotionalCampaignAudits").add({
      campaignId: String(id),
      action: next,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      actorId: String(actorId || ""),
    });
    return { ok: true, id: String(id), status: next };
  }

  async function setMasterEnabled(enabled, actorId) {
    await db().collection("config").doc("promotionalCampaigns").set({
      enabled: enabled === true,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedBy: String(actorId || ""),
    }, { merge: true });
    return { ok: true, enabled: enabled === true };
  }

  async function getStats(campaignId) {
    const master = await db().collection("config").doc("promotionalCampaigns").get();
    const query = campaignId
      ? [await db().collection("promotionalCampaigns").doc(String(campaignId)).get()]
      : (await db().collection("promotionalCampaigns").limit(40).get()).docs;
    const campaigns = [];
    for (const snap of query) {
      if (!snap.exists) continue;
      const data = { id: snap.id, ...(snap.data() || {}) };
      const eligibleCustomers = await countEligibleCustomers(data);
      const stats = campaignStats(data, eligibleCustomers);
      await snap.ref.set({
        eligibleCustomers,
        statsUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      campaigns.push({ id: snap.id, ...stats, status: String(data.status || ""), name: String(data.name || "") });
    }
    return {
      masterEnabled: master.exists && master.get("enabled") === true,
      campaigns,
    };
  }

  return {
    planReserve,
    planRelease,
    planConsume,
    preview,
    saveCampaign,
    setCampaignStatus,
    setMasterEnabled,
    getStats,
  };
}

module.exports = {
  MIN_BUILD,
  COUNTER_FIELDS,
  discountForFare,
  customerPays,
  settlement,
  remaining,
  campaignStats,
  reserveAllowance,
  releaseAllowance,
  consumeAllowance,
  eligibility,
  abuseFlags,
  campaignForMath,
  fareIsEligible,
  countCompletedPaidRides,
  needsPaidRideHistory,
  customerCriteriaReason,
  normalizeCampaignConfig,
  applyCampaignEdit,
  emptyCounters,
  createCampaignOps,
};
