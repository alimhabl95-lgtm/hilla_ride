/** Promotional subsidy math. The cap is not a maximum eligible fare. */
const MIN_BUILD = 197;
const { pointInsideSub } = require("./driver_work_area");

function discountForFare(originalFareIqd, campaign) {
  const fare = Math.max(0, Math.trunc(Number(originalFareIqd) || 0));
  const cap = Math.max(0, Math.trunc(Number(campaign && campaign.maxDiscountIqd) || 0));
  const type = String((campaign && campaign.discountType) || "fixed");
  if (fare === 0) return 0;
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
  const original = Math.max(0, Math.trunc(Number(originalFareIqd) || 0));
  const discount = Math.min(original, Math.max(0, Math.trunc(Number(discountIqd) || 0)));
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
  const rideLimit = Math.max(0, Math.trunc(Number(campaign.rideLimit) || 0));
  const budget = Math.max(0, Math.trunc(Number(campaign.budgetIqd) || 0));
  const reservedRides = Math.max(0, Math.trunc(Number(campaign.reservedRides) || 0));
  const completedRides = Math.max(0, Math.trunc(Number(campaign.completedRides) || 0));
  const reservedBudget = Math.max(0, Math.trunc(Number(campaign.reservedBudgetIqd) || 0));
  const spentBudget = Math.max(0, Math.trunc(Number(campaign.spentBudgetIqd) || 0));
  return {
    rides: Math.max(0, rideLimit - reservedRides - completedRides),
    budget: Math.max(0, budget - reservedBudget - spentBudget),
  };
}

function reserveAllowance(campaign, discountIqd) {
  const discount = Math.max(0, Math.trunc(Number(discountIqd) || 0));
  const left = remaining(campaign);
  if (left.rides < 1) return { accepted: false, reason: "rides_exhausted" };
  if (discount <= 0 || left.budget < discount) {
    return { accepted: false, reason: "budget_exhausted" };
  }
  return {
    accepted: true,
    reservedRides: Math.max(0, Math.trunc(Number(campaign.reservedRides) || 0)) + 1,
    reservedBudgetIqd: Math.max(0, Math.trunc(Number(campaign.reservedBudgetIqd) || 0)) + discount,
  };
}

function releaseAllowance(campaign, discountIqd) {
  const discount = Math.max(0, Math.trunc(Number(discountIqd) || 0));
  const reservedRides = Math.max(0, Math.trunc(Number(campaign.reservedRides) || 0));
  const reservedBudget = Math.max(0, Math.trunc(Number(campaign.reservedBudgetIqd) || 0));
  return {
    reservedRides: Math.max(0, reservedRides - 1),
    reservedBudgetIqd: Math.max(0, reservedBudget - discount),
    cancelledRides: Math.max(0, Math.trunc(Number(campaign.cancelledRides) || 0)) + 1,
  };
}

function consumeAllowance(campaign, discountIqd) {
  const discount = Math.max(0, Math.trunc(Number(discountIqd) || 0));
  const released = releaseAllowance(campaign, discount);
  return {
    reservedRides: released.reservedRides,
    reservedBudgetIqd: released.reservedBudgetIqd,
    completedRides: Math.max(0, Math.trunc(Number(campaign.completedRides) || 0)) + 1,
    spentBudgetIqd: Math.max(0, Math.trunc(Number(campaign.spentBudgetIqd) || 0)) + discount,
  };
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
  const start = Number(campaign.startAtMs) || 0;
  const end = Number(campaign.endAtMs) || 0;
  if (start && now < start) return "not_started";
  if (end && now >= end) return "expired";
  if (status !== "active") return "inactive";
  const areas = Array.isArray(campaign.areaIds) ? campaign.areaIds.map(String) : [];
  if (campaign.allAreas !== true && !areas.includes(String(input.pickupAreaId || ""))) {
    return "area";
  }
  const cross = input.destinationAreaId && input.destinationAreaId !== input.pickupAreaId;
  const scope = String(campaign.scope || "both");
  if (scope === "local" && cross) return "scope";
  if (scope === "cross_area" && !cross) return "scope";
  const completed = Math.max(0, Math.trunc(Number(input.customerCompletedRides) || 0));
  const audience = String(campaign.audience || "all");
  if (audience === "new" && completed > 0) return "audience";
  if (audience === "existing" && completed <= 0) return "audience";
  const used = Math.max(0, Math.trunc(Number(input.customerUses) || 0));
  const perCustomer = Math.max(0, Math.trunc(Number(campaign.maxRidesPerCustomer) || 0));
  if (perCustomer > 0 && used >= perCustomer) return "customer_limit";
  if (remaining(campaign).rides < 1) return "rides_exhausted";
  return "";
}

function millis(value) {
  if (!value) return 0;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (typeof value._seconds === "number") return value._seconds * 1000;
  if (typeof value.seconds === "number") return value.seconds * 1000;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : 0;
}

function campaignForMath(data, enabled) {
  return {
    ...data,
    enabled: enabled === true,
    startAtMs: millis(data.startAt) || Number(data.startAtMs) || 0,
    endAtMs: millis(data.endAt) || Number(data.endAtMs) || 0,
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

function createCampaignOps({ admin, functions }) {
  const db = () => admin.firestore();

  function httpsError(code, message) {
    throw new functions.https.HttpsError(code, message);
  }

  async function planReserve(tx, {
    campaignId, rideId, customerId, discountIqd, appBuild,
    originalFareIqd = 0, customerPaysIqd = 0, pickupAreaId = "", campaignName = "",
  }) {
    const campaignRef = db().collection("promotionalCampaigns").doc(campaignId);
    const reservationRef = db().collection("promotionalReservations").doc(rideId);
    const usageRef = campaignRef.collection("customers").doc(customerId);
    const masterRef = db().collection("config").doc("promotionalCampaigns");
    const [campaignSnap, reservationSnap, usageSnap, masterSnap] = await Promise.all([
      tx.get(campaignRef),
      tx.get(reservationRef),
      tx.get(usageRef),
      tx.get(masterRef),
    ]);
    if (reservationSnap.exists && reservationSnap.get("status") === "reserved") {
      return { write() {}, discountIqd: Math.trunc(Number(reservationSnap.get("discountIqd")) || 0), duplicate: true };
    }
    if (!campaignSnap.exists) httpsError("failed-precondition", "campaign_unavailable");
    const campaign = campaignForMath(
      campaignSnap.data() || {},
      masterSnap.exists && masterSnap.get("enabled") === true,
    );
    const status = String(campaign.status || "");
    const now = Date.now();
    const perCustomer = Math.max(0, Math.trunc(Number(campaign.maxRidesPerCustomer) || 0));
    const used = Math.trunc(Number(usageSnap.get("count")) || 0);
    if (
      campaign.enabled !== true ||
      !Number.isFinite(Number(appBuild)) ||
      Number(appBuild) < MIN_BUILD ||
      status !== "active" ||
      (campaign.endAtMs && now >= campaign.endAtMs) ||
      (perCustomer > 0 && used >= perCustomer)
    ) {
      httpsError("failed-precondition", "campaign_unavailable");
    }
    const decision = reserveAllowance(campaign, discountIqd);
    if (!decision.accepted) httpsError("failed-precondition", "campaign_unavailable");
    return {
      discountIqd,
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
          discountIqd,
          originalFareIqd,
          customerPaysIqd,
          pickupAreaId,
          campaignName,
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
    const used = Math.max(0, Math.trunc(Number(usageSnap.get("count")) || 0) - 1);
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

  async function preview(data, customerId) {
    const master = await db().collection("config").doc("promotionalCampaigns").get();
    if (!master.exists || master.get("enabled") !== true) return { applied: false };
    const build = Number(data.appBuild);
    if (!Number.isFinite(build) || build < MIN_BUILD) return { applied: false };
    if (data.otherDiscount === true) return { applied: false };
    const original = Math.trunc(Number(data.originalFareIqd) || 0);
    if (original <= 0) return { applied: false };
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
    const snap = await db().collection("promotionalCampaigns")
      .where("status", "==", "active")
      .limit(20)
      .get();
    const user = await db().collection("users").doc(customerId).get();
    const completed = Math.trunc(Number(user.get("completedRidesCount")) || 0);
    let best = null;
    for (const doc of snap.docs) {
      const campaign = campaignForMath(doc.data() || {}, true);
      const usage = await doc.ref.collection("customers").doc(customerId).get();
      const reason = eligibility(campaign, {
        appBuild: build,
        pickupAreaId: data.pickupAreaId,
        destinationAreaId,
        customerCompletedRides: completed,
        customerUses: Math.trunc(Number(usage.get("count")) || 0),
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
          maxDiscountIqd: Math.trunc(Number(campaign.maxDiscountIqd) || 0),
        };
      }
    }
    return best || { applied: false };
  }

  return { planReserve, planRelease, planConsume, preview };
}

module.exports = {
  MIN_BUILD,
  discountForFare,
  customerPays,
  settlement,
  remaining,
  reserveAllowance,
  releaseAllowance,
  consumeAllowance,
  eligibility,
  abuseFlags,
  campaignForMath,
  createCampaignOps,
};
