/**
 * Rewards & Promotions engine, configured from the admin dashboard.
 *
 * Compatible with the published apps: customer rewards reuse
 * users.loyaltyFreeRidesRemaining (free rides) and users.promoCode +
 * config/promo_{CODE} (discounts); driver rewards use the wallet ledger and
 * drivers/{id}/activeRewards. Every grant has a deterministic document id and
 * every ride is processed at most once per promotion.
 */

const { promoConfigFromDoc } = require("./promo_math");
const {
  rideAdminRewardApproved,
  ridesForRewardEligibility,
} = require("./reward_eligibility");

const TYPE_ALIASES = {
  freeRideEveryN: "free_ride_every_n",
  rideCountCash: "ride_count_cash",
  rideBonus: "ride_bonus",
  promoCredit: "promo_credit",
  commissionDiscount: "commission_discount",
};
const CUSTOMER_TYPES = new Set(["free_ride_every_n", "ride_count_cash", "discount"]);
const DRIVER_TYPES = new Set(["ride_bonus", "promo_credit", "commission_discount"]);
const RIDE_TYPES = new Set(["free_ride_every_n", "ride_count_cash", "ride_bonus"]);
const APPLY_TYPES = new Set(["discount", "promo_credit", "commission_discount"]);
const STATUSES = new Set(["draft", "active", "paused", "ended", "deleted"]);
const RESERVED_CODES = new Set(["FREE3", "LOYALTY"]);

const DEFAULT_RULES = {
  enabled: true,
  minDistanceKm: 0.3,
  minDurationMinutes: 2,
  maxQualifyingRidesPerCustomerPerDay: 10,
  maxQualifyingRidesPerDriverPerDay: 40,
  maxRidesSamePairPerDay: 3,
  blockSamePhone: true,
};

const IRAQ_OFFSET_MS = 3 * 60 * 60 * 1000;

function toInt(value, fallback = 0) {
  const n = Math.trunc(Number(value));
  return Number.isFinite(n) ? n : fallback;
}

function optionalInt(value) {
  if (value === null || value === undefined || String(value).trim() === "") return null;
  const n = Math.trunc(Number(value));
  return Number.isFinite(n) && n >= 0 ? n : null;
}

function optionalNumber(value) {
  if (value === null || value === undefined || String(value).trim() === "") return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function toDate(value) {
  if (!value) return null;
  if (typeof value.toDate === "function") return value.toDate();
  if (typeof value._seconds === "number") return new Date(value._seconds * 1000);
  const d = new Date(value);
  return Number.isNaN(d.getTime()) ? null : d;
}

function cleanCode(value) {
  return String(value || "")
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9_-]/g, "");
}

function dayKey(date = new Date()) {
  return new Date(date.getTime() + IRAQ_OFFSET_MS).toISOString().slice(0, 10);
}

function monthKey(date = new Date()) {
  return new Date(date.getTime() + IRAQ_OFFSET_MS).toISOString().slice(0, 7);
}

function stringList(value) {
  if (!Array.isArray(value)) return [];
  return [...new Set(value.map((v) => String(v || "").trim()).filter(Boolean))];
}

function sanitizeRules(data = {}) {
  const num = (v, fb, min = 0) => {
    const n = Number(v);
    return Number.isFinite(n) ? Math.max(min, n) : fb;
  };
  return {
    enabled: data.enabled !== false,
    minDistanceKm: num(data.minDistanceKm, DEFAULT_RULES.minDistanceKm),
    minDurationMinutes: num(data.minDurationMinutes, DEFAULT_RULES.minDurationMinutes),
    maxQualifyingRidesPerCustomerPerDay: Math.trunc(
      num(data.maxQualifyingRidesPerCustomerPerDay, DEFAULT_RULES.maxQualifyingRidesPerCustomerPerDay, 1),
    ),
    maxQualifyingRidesPerDriverPerDay: Math.trunc(
      num(data.maxQualifyingRidesPerDriverPerDay, DEFAULT_RULES.maxQualifyingRidesPerDriverPerDay, 1),
    ),
    maxRidesSamePairPerDay: Math.trunc(
      num(data.maxRidesSamePairPerDay, DEFAULT_RULES.maxRidesSamePairPerDay, 1),
    ),
    blockSamePhone: data.blockSamePhone !== false,
  };
}

function sanitizePromotion(data = {}) {
  const audience = data.audience === "driver" ? "driver" : "customer";
  const type = TYPE_ALIASES[String(data.type || "").trim()] || String(data.type || "").trim();
  const allowed = audience === "driver" ? DRIVER_TYPES : CUSTOMER_TYPES;
  if (!allowed.has(type)) throw new Error("Invalid promotion type for this audience.");

  const titleEn = String(data.titleEn || "").trim();
  const titleAr = String(data.titleAr || "").trim();
  if (!titleEn && !titleAr) throw new Error("A promotion name is required.");

  const status = String(data.status || "draft").trim();
  if (!STATUSES.has(status) || status === "deleted") throw new Error("Invalid status.");

  const startAt = toDate(data.startAt);
  const endAt = toDate(data.endAt);
  if (startAt && endAt && endAt <= startAt) throw new Error("End date must be after the start date.");

  const raw = data.config || {};
  const config = {};
  const positive = (value, label) => {
    const n = toInt(value, 0);
    if (n <= 0) throw new Error(`${label} must be greater than 0.`);
    return n;
  };
  switch (type) {
    case "free_ride_every_n":
      config.ridesRequired = positive(raw.ridesRequired, "Rides required");
      config.freeRides = Math.max(1, toInt(raw.freeRides, 1));
      config.repeats = raw.repeats !== false;
      break;
    case "ride_count_cash":
    case "ride_bonus":
      config.ridesRequired = positive(raw.ridesRequired, "Rides required");
      config.amountIqd = positive(raw.amountIqd, "Reward amount");
      config.window = raw.window === "month" ? "month" : "promotion";
      break;
    case "discount": {
      config.discountKind = raw.discountKind === "fixed" ? "fixed" : "percent";
      if (config.discountKind === "percent") {
        const pct = toInt(raw.discountPercent, 0);
        if (pct <= 0 || pct > 100) throw new Error("Discount percent must be between 1 and 100.");
        config.discountPercent = pct;
        config.maxDiscountIqd = positive(raw.maxDiscountIqd, "Maximum discount");
      } else {
        config.discountPercent = 100;
        config.maxDiscountIqd = positive(raw.amountIqd ?? raw.maxDiscountIqd, "Discount amount");
      }
      config.ridesPerCustomer = positive(raw.ridesPerCustomer, "Rides per customer");
      const code = cleanCode(raw.code);
      if (code && RESERVED_CODES.has(code)) throw new Error(`The code ${code} is reserved.`);
      if (code && code.length < 3) throw new Error("Promo code must be at least 3 characters.");
      config.code = code;
      config.fundedBy = raw.fundedBy === "hellox" ? "hellox" : "driver";
      config.replaceActivePromo = raw.replaceActivePromo === true;
      break;
    }
    case "promo_credit":
      config.amountIqd = positive(raw.amountIqd, "Credit amount");
      break;
    case "commission_discount": {
      config.mode = raw.mode === "trips" ? "trips" : "days";
      if (config.mode === "trips") {
        config.discountPercent = 100;
        config.trips = positive(raw.trips, "Number of trips");
        config.durationDays = Math.max(0, toInt(raw.durationDays, 0));
      } else {
        const pct = toInt(raw.discountPercent, 0);
        if (pct <= 0 || pct > 100) throw new Error("Commission discount must be between 1 and 100%.");
        config.discountPercent = pct;
        config.durationDays = positive(raw.durationDays, "Duration (days)");
      }
      break;
    }
    default:
      break;
  }

  const e = data.eligibility || {};
  const eligibility = {
    districtIds: stringList(e.districtIds),
    minCompletedRides: Math.max(0, toInt(e.minCompletedRides, 0)),
    maxCompletedRides: optionalInt(e.maxCompletedRides),
    joinedAfter: toDate(e.joinedAfter),
    minRating: audience === "driver" ? optionalNumber(e.minRating) : null,
    eligibleUserIds: stringList(e.eligibleUserIds).slice(0, 500),
  };

  const audienceSegments = new Set(["all", "existing", "new", "first_registered"]);
  const audienceSegment = audienceSegments.has(String(data.audienceSegment || ""))
    ? String(data.audienceSegment)
    : "all";
  const firstRegisteredCount = audienceSegment === "first_registered"
    ? Math.max(1, toInt(data.firstRegisteredCount, 0) || toInt(data.maxBeneficiaries, 0) || 1)
    : null;

  const targetMode = APPLY_TYPES.has(type) && data.targetMode === "selected"
    ? "selected"
    : "all_eligible";

  /** Optional ad on the customer or driver home screen (Management updates / driver card). */
  let homeAd = null;
  if (audience === "customer" || audience === "driver") {
    const ad = data.homeAd && typeof data.homeAd === "object" ? data.homeAd : {};
    homeAd = {
      enabled: ad.enabled === true,
      titleEn: String(ad.titleEn || "").trim(),
      titleAr: String(ad.titleAr || "").trim(),
      bodyEn: String(ad.bodyEn || "").trim(),
      bodyAr: String(ad.bodyAr || "").trim(),
      imageUrl: String(ad.imageUrl || "").trim(),
    };
  }

  return {
    audience,
    type,
    titleEn: titleEn || titleAr,
    titleAr: titleAr || titleEn,
    descriptionEn: String(data.descriptionEn || "").trim(),
    descriptionAr: String(data.descriptionAr || "").trim(),
    status,
    startAt,
    endAt,
    config,
    eligibility,
    targetMode,
    targetEntries: targetMode === "selected" ? stringList(data.targetEntries) : [],
    autoApplyNew: APPLY_TYPES.has(type) && targetMode === "all_eligible" && data.autoApplyNew === true,
    budgetIqd: optionalInt(data.budgetIqd),
    maxBeneficiaries: optionalInt(data.maxBeneficiaries),
    audienceSegment,
    firstRegisteredCount,
    maxRewardsPerUser: RIDE_TYPES.has(type) ? Math.max(1, toInt(data.maxRewardsPerUser, 1)) : 1,
    notify: data.notify !== false,
    homeAd,
  };
}

/** Default Arabic/English copy for the in-app management-updates ad. */
function defaultHomeAdCopy(promo) {
  const n = toInt(promo.config?.ridesRequired, 0);
  const free = Math.max(1, toInt(promo.config?.freeRides, 1));
  const amount = toInt(promo.config?.amountIqd, 0);
  const nameEn = promo.titleEn || promo.titleAr || "Offer";
  const nameAr = promo.titleAr || promo.titleEn || "عرض";
  switch (promo.type) {
    case "free_ride_every_n": {
      const first = toInt(promo.firstRegisteredCount, 0);
      return {
        titleEn: `Every ${n} rides, one is on us!`,
        titleAr: `كل ${n} مشاوير، مشوار علينا!`,
        bodyEn: first > 0
          ? `A special offer for the first ${first} customers who register.`
          : `Complete ${n} paid rides and get ${free} free ride${free > 1 ? "s" : ""}.`,
        bodyAr: first > 0
          ? `عرض خاص لأول ${first} زبون يسجل بالتطبيق`
          : `أكمل ${n} مشاوير مدفوعة واحصل على مشوار مجاني.`,
        rewardValueEn: free > 1 ? `${free} free rides` : "1 free ride",
        rewardValueAr: free > 1 ? `${free} مشاوير مجانية` : "مشوار مجاني",
      };
    }
    case "ride_count_cash": {
      const monthly = promo.config?.window === "month";
      return {
        titleEn: nameEn,
        titleAr: nameAr,
        bodyEn: monthly
          ? `Complete ${n} rides this month and earn ${amount} IQD.`
          : `Complete ${n} rides and earn ${amount} IQD.`,
        bodyAr: monthly
          ? `أكمل ${n} مشوار هذا الشهر واربح ${amount} د.ع.`
          : `أكمل ${n} مشوار واربح ${amount} د.ع.`,
        rewardValueEn: `${amount} IQD`,
        rewardValueAr: `${amount} د.ع`,
      };
    }
    case "discount": {
      const rides = toInt(promo.config?.ridesPerCustomer, 1);
      const fixed = promo.config?.discountKind === "fixed";
      const offerEn = fixed
        ? `${toInt(promo.config?.maxDiscountIqd, 0)} IQD off`
        : `${toInt(promo.config?.discountPercent, 0)}% off`;
      const offerAr = fixed
        ? `خصم ${toInt(promo.config?.maxDiscountIqd, 0)} د.ع`
        : `خصم ${toInt(promo.config?.discountPercent, 0)}%`;
      return {
        titleEn: nameEn,
        titleAr: nameAr,
        bodyEn: `${offerEn} on your next ${rides} ride${rides > 1 ? "s" : ""}.`,
        bodyAr: `${offerAr} على مشاويرك الـ ${rides} القادمة.`,
        rewardValueEn: offerEn,
        rewardValueAr: offerAr,
      };
    }
    default:
      return {
        titleEn: nameEn,
        titleAr: nameAr,
        bodyEn: promo.descriptionEn || "",
        bodyAr: promo.descriptionAr || "",
      };
  }
}

function promotionIsLive(promo, now = new Date()) {
  if (!promo || promo.status !== "active") return false;
  const start = toDate(promo.startAt);
  const end = toDate(promo.endAt);
  if (start && now < start) return false;
  if (end && now > end) return false;
  return true;
}

function budgetRemaining(promo) {
  if (promo.budgetIqd == null) return Infinity;
  return promo.budgetIqd - toInt(promo.stats?.spentIqd, 0);
}

/** Only a finished paid trip advances a reward. Cancelled and free rides do not. */
function rideCountsTowardReward(ride) {
  if (!ride) return false;
  if (String(ride.status || "") !== "completed") return false;
  if (!rideAdminRewardApproved(ride)) return false;
  if (ride.loyaltyFreeRide === true) return false;
  if (String(ride.promoCode || "").toUpperCase() === "LOYALTY") return false;
  return toInt(ride.fareAmountIqd, 0) > 0;
}

/**
 * How many times one customer can be granted this promotion.
 * A free-ride campaign repeats unless the admin turns repeats off or sets a cap above 1.
 * The stored default of 1 is the old editor default, not an intentional one-time campaign.
 */
function rewardGrantCap(promo) {
  const configured = Math.max(0, toInt(promo?.maxRewardsPerUser, 0));
  const recurring = promo?.type === "free_ride_every_n" && promo?.config?.repeats !== false;
  if (recurring && configured <= 1) return 1000;
  return Math.max(1, configured || 1);
}

/** Free rides already earned but not yet granted. Catches a missed exact multiple. */
function freeRidesOwed({
  type = "",
  config = {},
  windowRides = 0,
  rewardsCount = 0,
  maxRewardsPerUser = 1,
} = {}) {
  if (type !== "free_ride_every_n") return 0;
  const required = Math.max(1, toInt(config.ridesRequired, 1));
  const rides = Math.max(0, toInt(windowRides, 0));
  const repeats = config.repeats !== false;
  const earned = repeats ? Math.floor(rides / required) : (rides >= required ? 1 : 0);
  const cap = rewardGrantCap({ type, config, maxRewardsPerUser });
  return Math.max(0, Math.min(cap, earned) - Math.max(0, toInt(rewardsCount, 0)));
}

/** Legacy loyalty counter. `alreadyEarned` stops a second grant for the same cycle. */
function loyaltyCyclesOwed(paidCount, ridesRequired, repeats, alreadyEarned) {
  const required = Math.max(1, toInt(ridesRequired, 1));
  const paid = Math.max(0, toInt(paidCount, 0));
  const earned = repeats !== false ? Math.floor(paid / required) : (paid >= required ? 1 : 0);
  return Math.max(0, earned - Math.max(0, toInt(alreadyEarned, 0)));
}

/** A live customer free-ride campaign counts this ride, so the old counter must not. */
function campaignOwnsCustomerFreeRide(promo, ride, now = new Date()) {
  if (!promo || promo.audience !== "customer" || promo.type !== "free_ride_every_n") return false;
  if (!promotionIsLive(promo, now)) return false;
  const districts = Array.isArray(promo.eligibility?.districtIds)
    ? promo.eligibility.districtIds.map((id) => String(id))
    : [];
  if (districts.length === 0) return true;
  return districts.includes(String((ride && ride.districtId) || ""));
}

/** After a free ride is used, the next cycle keeps only the leftover paid rides. */
function restartRewardCycle({ windowRides = 0, target = 1 } = {}) {
  const n = Math.max(1, toInt(target, 1));
  const rides = Math.max(0, toInt(windowRides, 0));
  const toward = rides % n;
  return {
    windowRides: toward,
    toward,
    remaining: n - toward,
    target: n,
    ready: false,
  };
}

/** Quoted trip fare Hello Tuk-Tuk pays into the driver's withdrawable balance. */
function driverFreeRideCompensationIqd(ride) {
  if (!ride) return 0;
  if (String(ride.status || "") === "cancelled") return 0;
  const isLoyalty =
    ride.loyaltyFreeRide === true ||
    String(ride.promoCode || "").toUpperCase() === "LOYALTY";
  if (!isLoyalty) return 0;
  // Admin amount snapshotted onto the ride. Zero keeps the quoted fare.
  const configured = Math.max(0, toInt(ride.loyaltyCompensationIqd, 0));
  if (configured > 0) return configured;
  const original = Math.max(0, toInt(ride.originalFareIqd, 0));
  const discount = Math.max(0, toInt(ride.promoDiscountIqd, 0));
  return original > 0 ? original : discount;
}

/**
 * Banner copy generated on the server so the app only displays it.
 * `remaining` is the paid rides still needed. `ready` means the free ride
 * is already granted and waiting to be used.
 */
function rewardProgressCopy({
  type = "",
  remaining = 0,
  target = 0,
  amountIqd = 0,
  ready = false,
} = {}) {
  const left = Math.max(0, toInt(remaining, 0));
  const ridesAr = left === 1 ? "مشوار" : "مشاوير";
  const ridesEn = left === 1 ? "paid ride" : "paid rides";
  const leftAr = left === 1 ? "باقيلك مشوار واحد" : `باقيلك ${left} ${ridesAr}`;
  if (ready) {
    return {
      titleAr: "مشوارك القادم مجاني",
      titleEn: "Your next ride is free",
      bodyAr: "احجز الآن مجاناً",
      bodyEn: "Book now for free.",
    };
  }
  if (type === "ride_count_cash" || type === "ride_bonus") {
    const amount = Math.max(0, toInt(amountIqd, 0));
    return {
      titleAr: `${leftAr} وتحصل على ${amount} د.ع`,
      titleEn: `${left} more ${ridesEn} to earn ${amount} IQD`,
      bodyAr: target > 0 ? `المطلوب ${target} مشاوير مدفوعة.` : "",
      bodyEn: target > 0 ? `${target} paid rides required.` : "",
    };
  }
  return {
    titleAr: `${leftAr} وتحصل على مشوار مجاني`,
    titleEn: `${left} more ${ridesEn} for a free ride`,
    bodyAr: target > 0 ? `المطلوب ${target} مشاوير مدفوعة.` : "",
    bodyEn: target > 0 ? `${target} paid rides required.` : "",
  };
}

/** Eligibility from a user (customers) or driver profile. */
function profileEligible(eligibility = {}, profile = {}, {
  audience,
  districtId = "",
  priorRides = null,
  audienceSegment = "all",
  startAt = null,
  firstRegisteredCount = null,
  registrationCutoffAt = null,
  userId = "",
} = {}) {
  const allowed = Array.isArray(eligibility.eligibleUserIds)
    ? eligibility.eligibleUserIds.map((id) => String(id))
    : [];
  if (allowed.length > 0) {
    const uid = String(userId || profile.uid || profile.id || "");
    if (!uid || !allowed.includes(uid)) return "not_selected";
  }
  const rides = priorRides ?? ridesForRewardEligibility(profile);
  const created = toDate(profile.createdAt);
  const campaignStart = toDate(startAt);
  const segment = String(audienceSegment || "all");
  if (segment === "existing") {
    const alreadyRiding = rides > 0;
    const registeredBefore = campaignStart && created && created < campaignStart;
    if (!alreadyRiding && !registeredBefore) return "not_existing";
  }
  if (segment === "new") {
    if (campaignStart) {
      if (!created || created < campaignStart) return "not_new";
    } else if (rides > 0) {
      return "not_new";
    }
  }
  if (segment === "first_registered") {
    const max = toInt(firstRegisteredCount, 0);
    const cutoff = toDate(registrationCutoffAt);
    const rank = toInt(profile.registrationRank, 0);
    if (rank > 0 && max > 0 && rank > max) return "not_in_first";
    if (rank <= 0 && cutoff && (!created || created > cutoff)) return "not_in_first";
  }
  if (rides < toInt(eligibility.minCompletedRides, 0)) return "min_rides";
  if (eligibility.maxCompletedRides != null && rides > eligibility.maxCompletedRides) return "max_rides";
  const joinedAfter = toDate(eligibility.joinedAfter);
  if (joinedAfter) {
    const created = toDate(profile.createdAt);
    if (!created || created < joinedAfter) return "joined_before";
  }
  const districts = eligibility.districtIds || [];
  if (districts.length > 0) {
    const d = districtId || (audience === "driver" ? String(profile.assignedDistrictId || "") : "");
    if (!d || !districts.includes(d)) return "district";
  }
  if (audience === "driver") {
    if (profile.isFakeDriver === true) return "test_account";
    if (eligibility.minRating != null && Number(profile.rating ?? 5) < eligibility.minRating) {
      return "rating";
    }
  } else if (profile.isBlocked === true) {
    return "blocked";
  }
  return null;
}

/** Fraud checks for a completed ride. Daily counters are read before this ride is counted. */
function evaluateTrip({ ride, rules, customerDay = {}, driverDay = {}, customerPhone = "", driverPhone = "" }) {
  const reasons = [];
  const customerId = String(ride.customerId || "");
  const driverId = String(ride.driverId || "");
  if (customerId && customerId === driverId) reasons.push("self_ride");
  if (rules.blockSamePhone && customerPhone && customerPhone === driverPhone) {
    reasons.push("same_phone");
  }
  if (!rules.enabled) return { qualified: reasons.length === 0, reasons };

  const km = Number(ride.distanceKm) || 0;
  if (rules.minDistanceKm > 0 && km < rules.minDistanceKm) reasons.push("short_distance");

  const started = toDate(ride.startedAt);
  const ended = toDate(ride.endedAt) || toDate(ride.completedAt);
  if (rules.minDurationMinutes > 0 && started && ended) {
    const minutes = (ended.getTime() - started.getTime()) / 60000;
    if (minutes < rules.minDurationMinutes) reasons.push("short_duration");
  }
  if (toInt(customerDay.count, 0) >= rules.maxQualifyingRidesPerCustomerPerDay) {
    reasons.push("customer_daily_limit");
  }
  if (toInt(driverDay.count, 0) >= rules.maxQualifyingRidesPerDriverPerDay) {
    reasons.push("driver_daily_limit");
  }
  if (toInt(customerDay.pairs?.[driverId], 0) >= rules.maxRidesSamePairPerDay) {
    reasons.push("same_pair_limit");
  }
  return { qualified: reasons.length === 0, reasons };
}

/** Whether this ride completes a reward, given counts that already include it. */
function rideRewardReached({ type, config, windowRides, rewardsInWindow }) {
  const required = Math.max(1, toInt(config.ridesRequired, 1));
  if (type !== "free_ride_every_n" && config.window === "month") {
    return rewardsInWindow === 0 && windowRides >= required;
  }
  return windowRides > 0 && windowRides % required === 0;
}

function createPromotionsModule({
  admin,
  functions,
  applyWalletDelta,
  sendToToken,
  assertAdminPermissionAny,
  writeAdminAuditLog,
  normalizePhone,
}) {
  const db = () => admin.firestore();
  const col = (name) => db().collection(name);
  const FieldValue = admin.firestore.FieldValue;
  const ts = (date) => (date ? admin.firestore.Timestamp.fromDate(date) : null);

  const CUSTOMER_PERMS = ["rewards", "promoCodes"];
  const DRIVER_PERMS = ["rewards", "wallet", "earnings"];
  const ANY_PERMS = ["rewards", "promoCodes", "wallet", "earnings"];

  function permsFor(audience) {
    return audience === "driver" ? DRIVER_PERMS : CUSTOMER_PERMS;
  }

  function httpsError(code, message) {
    return new functions.https.HttpsError(code, message);
  }

  async function loadRules() {
    const snap = await col("config").doc("promotion_rules").get();
    return sanitizeRules(snap.exists ? snap.data() : {});
  }

  /** Adds to promotionStats/totals and promotionStats/{YYYY-MM}. */
  function addExpense(writer, field, amountIqd, count = 1) {
    const amount = Math.trunc(Number(amountIqd) || 0);
    if (amount === 0 && count === 0) return;
    const patch = {
      [field]: FieldValue.increment(amount),
      [`${field}Count`]: FieldValue.increment(count),
      updatedAt: FieldValue.serverTimestamp(),
    };
    writer.set(col("promotionStats").doc("totals"), patch, { merge: true });
    writer.set(col("promotionStats").doc(monthKey()), { ...patch, month: monthKey() }, { merge: true });
  }

  async function recordExpense(field, amountIqd, count = 1) {
    const batch = db().batch();
    addExpense(batch, field, amountIqd, count);
    await batch.commit();
  }

  async function writeAudit(action, actorUid, promotionId, details = {}) {
    await col("promotionAuditLogs").add({
      action,
      actorUid: actorUid || "system",
      promotionId: promotionId || null,
      details,
      createdAt: FieldValue.serverTimestamp(),
    });
    if (typeof writeAdminAuditLog === "function" && actorUid && actorUid !== "system") {
      await writeAdminAuditLog({
        adminId: actorUid,
        action: `promotion.${action}`,
        entityType: "promotion",
        entityId: promotionId || "",
        details,
      }).catch(() => {});
    }
  }

  async function tokenFor(userId) {
    const [userSnap, driverSnap] = await Promise.all([
      col("users").doc(userId).get(),
      col("drivers").doc(userId).get(),
    ]);
    return userSnap.data()?.fcmToken || driverSnap.data()?.fcmToken || null;
  }

  async function notify(userId, { title, body, titleAr, bodyAr, data = {}, soundName = "default" }) {
    try {
      const token = await tokenFor(userId);
      await sendToToken(token, title, body, { ...data, titleAr, bodyAr }, soundName);
    } catch (error) {
      functions.logger.warn("promotion notify failed", { userId, message: error.message });
    }
  }

  // --- Discount promotions <-> config/promo_{CODE} (read by the apps) ---

  function discountCode(promo) {
    return promo.config?.code || `P${String(promo.id).slice(0, 8).toUpperCase()}`;
  }

  async function syncDiscountConfig(promo) {
    if (promo.type !== "discount") return;
    const code = discountCode(promo);
    const ref = col("config").doc(`promo_${code}`);
    const live = promotionIsLive(promo) && promo.budgetExhausted !== true;
    await ref.set(
      {
        code,
        enabled: live,
        autoAssignOnSignup: false,
        discountPercent: promo.config.discountPercent,
        maxDiscountIqd: promo.config.maxDiscountIqd,
        maxRides: promo.config.ridesPerCustomer,
        kind: "ride",
        districtIds: promo.eligibility?.districtIds || [],
        minCompletedRidesForEligibility: toInt(promo.eligibility?.minCompletedRides, 0),
        maxTotalRedemptions: null,
        expiresAt: promo.endAt || null,
        description: promo.titleEn || "",
        promotionId: promo.id,
        managedByPromotion: true,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
  }

  /**
   * Publish / hide the customer "Management updates" ad for this promotion.
   * Uses the existing announcements collection the published apps already watch.
   */
  /** Drops the saved home-screen sentence for this campaign. Earned rides stay. */
  async function clearHomeRewardSnippet(promotionId, audience) {
    const id = String(promotionId || "").trim();
    if (!id) return;
    const collection = audience === "driver" ? "drivers" : "users";
    try {
      const snap = await db()
        .collection(collection)
        .where("homeRewardSnippet.promotionId", "==", id)
        .limit(300)
        .get();
      if (snap.empty) return;
      const batch = db().batch();
      for (const doc of snap.docs) {
        batch.set(doc.ref, { homeRewardSnippet: FieldValue.delete() }, { merge: true });
      }
      await batch.commit();
    } catch (error) {
      functions.logger.warn("clear home reward snippet failed", {
        promotionId: id,
        message: error.message,
      });
    }
  }

  async function syncHomeAd(promo) {
    if (!promo?.id) return;
    const isCustomer = promo.audience === "customer";
    const isDriver = promo.audience === "driver";
    if (!isCustomer && !isDriver) return;
    const ref = col("announcements").doc(`promo_${promo.id}`);
    const ad = promo.homeAd || {};
    const live =
      ad.enabled === true &&
      promotionIsLive(promo) &&
      promo.budgetExhausted !== true;
    await clearHomeRewardSnippet(promo.id, promo.audience);
    if (!live) {
      const existing = await ref.get();
      if (existing.exists) {
        await ref.set(
          {
            isActive: false,
            managedByPromotion: true,
            promotionId: promo.id,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true },
        );
      }
      return;
    }
    const defaults = defaultHomeAdCopy(promo);
    const titleAr = String(ad.titleAr || "").trim() || defaults.titleAr;
    const titleEn = String(ad.titleEn || "").trim() || defaults.titleEn;
    const bodyAr = String(ad.bodyAr || "").trim() || defaults.bodyAr;
    const bodyEn = String(ad.bodyEn || "").trim() || defaults.bodyEn;
    // Published apps show a single title/body. Prefer Arabic (primary market).
    const title = titleAr || titleEn;
    const body = bodyAr || bodyEn;
    if (!title) return;
    const iconKey = isDriver
      ? "directions_car"
      : promo.type === "freeRideEveryN"
        ? "emoji_events"
        : "local_offer";
    const existing = await ref.get();
    await ref.set(
      {
        audience: isCustomer ? "customers" : "drivers",
        iconKey,
        title,
        body,
        titleAr,
        titleEn,
        bodyAr,
        bodyEn,
        isActive: true,
        showAsBanner: isCustomer,
        showOnDriverDashboard: isDriver,
        managedByPromotion: true,
        promotionId: promo.id,
        ridesRequired: toInt(promo.config?.ridesRequired, 0),
        promotionType: promo.type,
        audienceSegment: promo.audienceSegment || "all",
        firstRegisteredCount: promo.firstRegisteredCount || null,
        registrationCutoffAt: promo.registrationCutoffAt || null,
        rewardValueAr: defaults.rewardValueAr || "",
        rewardValueEn: defaults.rewardValueEn || "",
        imageUrl: String(ad.imageUrl || "").trim(),
        startsAt: promo.startAt || null,
        expiresAt: promo.endAt || null,
        updatedAt: FieldValue.serverTimestamp(),
        ...(existing.exists ? {} : { createdAt: FieldValue.serverTimestamp() }),
      },
      { merge: true },
    );
  }

  async function syncPromotionSideEffects(promo) {
    await syncDiscountConfig(promo);
    await syncHomeAd(promo);
  }

  // --- Ride processing ---

  async function qualifyRide(rideId, ride, { commissionDiscountIqd = 0, commissionPromotionId = null } = {}) {
    const markerRef = col("promotionRides").doc(rideId);
    const existing = await markerRef.get();
    if (existing.exists && typeof existing.data().qualified === "boolean") {
      return existing.data();
    }
    const rules = await loadRules();
    const customerId = String(ride.customerId || "");
    const driverId = String(ride.driverId || "");
    const [customerSnap, driverUserSnap] = await Promise.all([
      customerId ? col("users").doc(customerId).get() : null,
      driverId ? col("users").doc(driverId).get() : null,
    ]);
    const phoneOf = (snap) => String(snap?.data()?.phone || "").replace(/\D/g, "");
    const day = dayKey(toDate(ride.completedAt) || new Date());
    const cDayRef = customerId ? col("promotionDaily").doc(`${day}_${customerId}`) : null;
    const dDayRef = driverId ? col("promotionDaily").doc(`${day}_${driverId}`) : null;

    return db().runTransaction(async (tx) => {
      const marker = await tx.get(markerRef);
      if (marker.exists && typeof marker.data().qualified === "boolean") return marker.data();
      const [cDay, dDay] = await Promise.all([
        cDayRef ? tx.get(cDayRef) : null,
        dDayRef ? tx.get(dDayRef) : null,
      ]);
      const { qualified, reasons } = evaluateTrip({
        ride,
        rules,
        customerDay: cDay?.data() || {},
        driverDay: dDay?.data() || {},
        customerPhone: phoneOf(customerSnap),
        driverPhone: phoneOf(driverUserSnap),
      });
      const result = {
        rideId,
        rideNumber: ride.rideNumber ?? null,
        customerId,
        driverId,
        qualified,
        reasons,
        distanceKm: Number(ride.distanceKm) || 0,
        fareAmountIqd: toInt(ride.fareAmountIqd, 0),
        districtId: String(ride.districtId || ""),
        createdAt: FieldValue.serverTimestamp(),
      };
      tx.set(markerRef, result, { merge: true });
      if (cDayRef) {
        tx.set(cDayRef, {
          count: FieldValue.increment(qualified ? 1 : 0),
          pairs: driverId ? { [driverId]: FieldValue.increment(1) } : {},
          day,
        }, { merge: true });
      }
      if (dDayRef) {
        tx.set(dDayRef, { count: FieldValue.increment(qualified ? 1 : 0), day }, { merge: true });
      }
      const discount = Math.trunc(Number(commissionDiscountIqd) || 0);
      if (discount > 0) {
        addExpense(tx, "driverCommissionDiscountIqd", discount);
        if (commissionPromotionId) {
          tx.set(col("promotions").doc(commissionPromotionId), {
            stats: { spentIqd: FieldValue.increment(discount), redemptions: FieldValue.increment(1) },
          }, { merge: true });
        }
      }
      return result;
    });
  }

  /** Records discount spend once per ride; HELLOX-funded discounts credit the driver. */
  async function recordDiscountRide(rideId, ride) {
    const promoCode = String(ride.promoCode || "").trim();
    const discount = Math.trunc(Number(ride.promoDiscountIqd) || 0);
    const isLoyalty = ride.loyaltyFreeRide === true || promoCode.toUpperCase() === "LOYALTY";
    if (!promoCode || discount <= 0 || isLoyalty) return;
    const markerRef = col("promotionRides").doc(rideId);
    const configRef = col("config").doc(`promo_${promoCode}`);

    const outcome = await db().runTransaction(async (tx) => {
      const [marker, configSnap] = await Promise.all([tx.get(markerRef), tx.get(configRef)]);
      if (marker.data()?.discountRecorded === true) return null;
      const config = configSnap.data() || {};
      const promotionId = String(config.promotionId || "");
      let promo = null;
      let promoRef = null;
      if (promotionId) {
        promoRef = col("promotions").doc(promotionId);
        const promoSnap = await tx.get(promoRef);
        promo = promoSnap.exists ? { id: promoSnap.id, ...promoSnap.data() } : null;
      }
      const fundedBy = promo?.config?.fundedBy === "hellox" ? "hellox" : "driver";
      tx.set(markerRef, { discountRecorded: true, discountIqd: discount, promoCode, fundedBy }, { merge: true });
      if (configSnap.exists) {
        tx.set(configRef, { currentRedemptions: FieldValue.increment(1) }, { merge: true });
      }
      addExpense(tx, fundedBy === "hellox" ? "customerDiscountHelloxIqd" : "customerDiscountDriverIqd", discount);
      let exhausted = false;
      if (promo && promoRef) {
        const spent = toInt(promo.stats?.spentIqd, 0) + discount;
        exhausted = promo.budgetIqd != null && spent >= promo.budgetIqd;
        tx.set(promoRef, {
          stats: { spentIqd: FieldValue.increment(discount), redemptions: FieldValue.increment(1) },
          ...(exhausted ? { budgetExhausted: true, budgetExhaustedAt: FieldValue.serverTimestamp() } : {}),
        }, { merge: true });
        if (exhausted) tx.set(configRef, { enabled: false }, { merge: true });
      }
      return { fundedBy, promotionId, exhausted };
    });

    if (outcome?.fundedBy === "hellox" && ride.driverId) {
      try {
        await applyWalletDelta({
          driverId: String(ride.driverId),
          amountIqd: discount,
          type: "bonus",
          createdBy: "system",
          note: `Promotion discount paid by HELLOX for ride ${rideId}`,
          description: "Promotion discount compensation",
          rideId,
          referenceId: `PROMO-COMP-${rideId}`,
          idempotencyKey: `PROMO-COMP-${rideId}`,
        });
      } catch (error) {
        functions.logger.error("promotion discount compensation failed", { rideId, message: error.message });
      }
    }
    if (outcome?.exhausted && outcome.promotionId) {
      await writeAudit("budget_exhausted", "system", outcome.promotionId, { rideId });
      const promoSnap = await col("promotions").doc(outcome.promotionId).get();
      if (promoSnap.exists) {
        await syncHomeAd({ id: promoSnap.id, ...promoSnap.data() });
      }
    }
  }

  /** Attributes a redeemed free ride to the promotion that granted it (oldest first). */
  async function recordFreeRideRedemption(rideId, ride, valueIqd) {
    const customerId = String(ride.customerId || "");
    if (!customerId) return;
    const markerRef = col("promotionRides").doc(rideId);
    const queueRef = col("promotionFreeRideQueue").doc(customerId);
    const value = Math.max(0, Math.trunc(Number(valueIqd) || 0));
    const recorded = await db().runTransaction(async (tx) => {
      const [marker, queue] = await Promise.all([tx.get(markerRef), tx.get(queueRef)]);
      if (marker.data()?.freeRideRecorded === true) return false;
      const items = Array.isArray(queue.data()?.items) ? queue.data().items : [];
      if (items.length === 0) {
        tx.set(markerRef, { freeRideRecorded: true, freeRideValueIqd: value }, { merge: true });
        addExpense(tx, "legacyLoyaltyIqd", value);
        return true;
      }
      const [first, ...rest] = items;
      const promoRef = col("promotions").doc(first.promotionId);
      const progressRef = col("promotionProgress").doc(`${first.promotionId}_${customerId}`);
      const [promoSnap, progressSnap] = await Promise.all([tx.get(promoRef), tx.get(progressRef)]);
      tx.set(markerRef, { freeRideRecorded: true, freeRideValueIqd: value }, { merge: true });
      tx.set(queueRef, { items: rest, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
      tx.set(col("promotionGrants").doc(first.grantId), {
        status: "redeemed",
        redeemedRideId: rideId,
        valueIqd: FieldValue.increment(value),
        redeemedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      const required = Math.max(1, toInt(promoSnap.data()?.config?.ridesRequired, 1));
      const reservedRelease = Math.max(0, Math.trunc(Number(ride.loyaltyReservedIqd) || 0));
      tx.set(promoRef, {
        stats: {
          spentIqd: FieldValue.increment(value),
          redemptions: FieldValue.increment(1),
          ...(reservedRelease > 0 ? { reservedIqd: FieldValue.increment(-reservedRelease) } : {}),
        },
      }, { merge: true });
      if (progressSnap.exists) {
        const cycle = restartRewardCycle({
          windowRides: progressSnap.data().windowRides,
          target: required,
        });
        tx.set(progressRef, {
          windowRides: cycle.windowRides,
          target: required,
          rewardReady: rest.length > 0,
          updatedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
      }
      addExpense(tx, "customerFreeRidesIqd", value);
      return true;
    });
    if (recorded) {
      await refreshHomeRewardSnippet(customerId, "customer").catch(() => {});
    }
  }

  async function loadLiveRidePromotions(audience) {
    const snap = await col("promotions").where("status", "==", "active").limit(100).get();
    return snap.docs
      .map((d) => ({ id: d.id, ...d.data() }))
      .filter((p) => p.audience === audience && RIDE_TYPES.has(p.type) && promotionIsLive(p));
  }

  async function processRidePromotion(promoId, userId, rideId, ride, profile) {
    const markerRef = col("promotionRides").doc(rideId);
    const promoRef = col("promotions").doc(promoId);
    const progressRef = col("promotionProgress").doc(`${promoId}_${userId}`);
    const rideDate = toDate(ride.completedAt) || new Date();

    const grant = await db().runTransaction(async (tx) => {
      const [marker, promoSnap, progressSnap] = await Promise.all([
        tx.get(markerRef),
        tx.get(promoRef),
        tx.get(progressRef),
      ]);
      const processedKey = `${promoId}_${userId}`;
      if (marker.data()?.processed?.[processedKey]) return null;
      const markProcessed = () =>
        tx.set(markerRef, { processed: { [processedKey]: true } }, { merge: true });
      const promo = promoSnap.exists ? { id: promoId, ...promoSnap.data() } : null;
      if (!promo || !promotionIsLive(promo, rideDate)) {
        markProcessed();
        return null;
      }
      const progress = progressSnap.data() || {};
      if (!progressSnap.exists) {
        const reason = profileEligible(promo.eligibility, profile, {
          audience: promo.audience,
          districtId: String(ride.districtId || ""),
          priorRides: Math.max(0, ridesForRewardEligibility(profile) - 1),
          audienceSegment: promo.audienceSegment,
          startAt: promo.startAt,
          firstRegisteredCount: promo.firstRegisteredCount,
          registrationCutoffAt: promo.registrationCutoffAt,
          userId,
        });
        if (reason) {
          markProcessed();
          return null;
        }
      } else if (progress.eligible === false) {
        markProcessed();
        return null;
      }
      const districts = promo.eligibility?.districtIds || [];
      if (districts.length > 0 && !districts.includes(String(ride.districtId || ""))) {
        markProcessed();
        return null;
      }

      const windowKey = promo.config?.window === "month" ? monthKey(rideDate) : "all";
      const sameWindow = progress.windowKey === windowKey;
      const windowRides = (sameWindow ? toInt(progress.windowRides, 0) : 0) + 1;
      const rewardsInWindow = sameWindow ? toInt(progress.rewardsInWindow, 0) : 0;
      const rewardsCount = toInt(progress.rewardsCount, 0);
      const stats = promo.stats || {};

      let granted = null;
      const promoStats = progressSnap.exists ? {} : { participants: FieldValue.increment(1) };
      const promoPatch = {};
      const freeCycles = freeRidesOwed({
        type: promo.type,
        config: promo.config || {},
        windowRides,
        rewardsCount,
        maxRewardsPerUser: promo.maxRewardsPerUser,
      });
      const cashReached = promo.type !== "free_ride_every_n" && rideRewardReached({
        type: promo.type,
        config: promo.config || {},
        windowRides,
        rewardsInWindow,
      });
      const grantCap = rewardGrantCap(promo);
      const cycles = promo.type === "free_ride_every_n"
        ? freeCycles
        : (cashReached && rewardsCount < grantCap ? 1 : 0);
      if (cycles > 0) {
        const firstReward = rewardsCount === 0;
        const beneficiariesFull =
          firstReward &&
          promo.maxBeneficiaries != null &&
          toInt(stats.beneficiaries, 0) >= promo.maxBeneficiaries;
        const amount = promo.type === "free_ride_every_n" ? 0 : toInt(promo.config.amountIqd, 0);
        const remaining = budgetRemaining(promo);
        // A free ride is not paid from the campaign budget. Compensation is separate.
        const budgetBlocked = promo.type !== "free_ride_every_n" && amount > remaining;
        if (!beneficiariesFull && !budgetBlocked) {
          const grantId = `${promoId}_${userId}_${rewardsCount + 1}`;
          const kind = promo.type === "free_ride_every_n"
            ? "free_ride"
            : promo.type === "ride_count_cash"
              ? "cash_payout"
              : "wallet_credit";
          const perCycle = Math.max(1, toInt(promo.config.freeRides, 1));
          granted = {
            grantId,
            kind,
            amountIqd: amount,
            freeRides: promo.type === "free_ride_every_n" ? cycles * perCycle : 0,
            cycles,
            promo,
          };
          tx.set(col("promotionGrants").doc(grantId), {
            promotionId: promoId,
            promotionType: promo.type,
            promotionTitleEn: promo.titleEn || "",
            promotionTitleAr: promo.titleAr || "",
            audience: promo.audience,
            userId,
            userName: String(profile.name || ""),
            userPhone: String(profile.phone || ""),
            rewardKind: kind,
            amountIqd: amount,
            freeRides: granted.freeRides,
            valueIqd: 0,
            status: kind === "free_ride" ? "available" : "pending",
            rideId,
            windowKey,
            createdAt: FieldValue.serverTimestamp(),
          });
          promoStats.rewardsCount = FieldValue.increment(granted.cycles || 1);
          if (firstReward) promoStats.beneficiaries = FieldValue.increment(1);
          if (amount > 0) promoStats.spentIqd = FieldValue.increment(amount);
          if (promo.budgetIqd != null && amount > 0 && amount >= remaining) {
            promoPatch.budgetExhausted = true;
            promoPatch.budgetExhaustedAt = FieldValue.serverTimestamp();
          }
          if (
            firstReward &&
            promo.maxBeneficiaries != null &&
            toInt(stats.beneficiaries, 0) + 1 >= promo.maxBeneficiaries
          ) {
            promoPatch.budgetExhausted = true;
            promoPatch.budgetExhaustedAt = FieldValue.serverTimestamp();
          }
          if (kind === "free_ride") {
            tx.set(col("users").doc(userId), {
              loyaltyFreeRidesRemaining: FieldValue.increment(granted.freeRides),
              loyaltyFreeRidesEarned: FieldValue.increment(granted.freeRides),
            }, { merge: true });
            const items = Array.from({ length: granted.freeRides }, (_, i) => ({
              promotionId: promoId,
              grantId,
              n: i + 1,
            }));
            tx.set(col("promotionFreeRideQueue").doc(userId), {
              items: FieldValue.arrayUnion(...items),
              updatedAt: FieldValue.serverTimestamp(),
            }, { merge: true });
          } else if (kind === "cash_payout") {
            addExpense(tx, "customerCashIqd", amount);
          }
        }
      }

      tx.set(progressRef, {
        promotionId: promoId,
        audience: promo.audience,
        userId,
        userName: String(profile.name || ""),
        userPhone: String(profile.phone || ""),
        eligible: true,
        rides: toInt(progress.rides, 0) + 1,
        windowKey,
        windowRides,
        rewardsInWindow: rewardsInWindow + (granted ? (granted.cycles || 1) : 0),
        rewardsCount: rewardsCount + (granted ? (granted.cycles || 1) : 0),
        target: toInt(promo.config?.ridesRequired, 0),
        rewardReady: granted?.kind === "free_ride" ? true : progress.rewardReady === true,
        rewardAmountIqd: toInt(promo.config?.amountIqd, 0),
        titleAr: promo.titleAr || promo.titleEn || "",
        ...(granted?.kind === "wallet_credit"
          ? { pendingRewardIqd: amount }
          : {}),
        lastRideId: rideId,
        updatedAt: FieldValue.serverTimestamp(),
        ...(progressSnap.exists ? {} : { createdAt: FieldValue.serverTimestamp() }),
      }, { merge: true });
      if (Object.keys(promoStats).length > 0 || Object.keys(promoPatch).length > 0) {
        tx.set(promoRef, { ...promoPatch, stats: promoStats }, { merge: true });
      }
      markProcessed();
      return granted;
    });

    if (!grant) return null;
    await deliverRideGrant(userId, grant);
    if (grant.promo && grant.promo.budgetExhausted !== true) {
      const fresh = await col("promotions").doc(grant.promo.id).get();
      if (fresh.exists && fresh.data().budgetExhausted === true) {
        await syncHomeAd({ id: grant.promo.id, ...fresh.data(), budgetExhausted: true });
      }
    }
    return grant;
  }

  async function deliverRideGrant(userId, grant) {
    const { promo, grantId, kind, amountIqd, freeRides } = grant;
    if (kind === "wallet_credit") {
      await col("promotionGrants").doc(grantId).set({ status: "pending" }, { merge: true });
    }
    if (promo.notify === false) return;
    if (kind === "free_ride") {
      await notify(userId, {
        title: "مشوارك القادم مجاني",
        body: freeRides > 1 ? `مشاويرك الـ ${freeRides} القادمة مجانية.` : "مشوارك القادم مجاني",
        titleAr: "مشوارك القادم مجاني",
        bodyAr: freeRides > 1 ? `مشاويرك الـ ${freeRides} القادمة مجانية.` : "مشوارك القادم مجاني",
        soundName: "customer_ride_accepted",
        data: { type: "promotion_free_ride", promotionId: promo.id, grantId },
      });
    } else if (kind === "cash_payout") {
      await notify(userId, {
        title: "Cash reward earned",
        body: `You earned ${amountIqd} IQD: ${promo.titleEn}. Our team will contact you.`,
        titleAr: "ربحت مكافأة نقدية",
        bodyAr: `ربحت ${amountIqd} د.ع: ${promo.titleAr}. سيتواصل معك فريقنا.`,
        data: { type: "promotion_cash_reward", promotionId: promo.id, grantId, amountIqd: String(amountIqd) },
      });
    } else {
      await notify(userId, {
        title: "تم تحقيق المكافأة",
        body: `أكملت الهدف. مكافأة ${amountIqd} د.ع بانتظار موافقة الإدارة.`,
        titleAr: "تم تحقيق المكافأة",
        bodyAr: `أكملت الهدف. مكافأة ${amountIqd} د.ع بانتظار موافقة الإدارة.`,
        data: { type: "driver_reward_pending", campaignId: promo.id, grantId, amountIqd: String(amountIqd) },
      });
    }
  }

  /** Writes Arabic/English progress text on user/driver for home-screen apps. */
  async function refreshHomeRewardSnippet(userId, audience) {
    if (!userId) return;
    const collection = audience === "driver" ? "drivers" : "users";
    const ref = col(collection).doc(userId);
    const promos = await loadLiveRidePromotions(audience);
    if (!promos.length) {
      await ref.set({ homeRewardSnippet: FieldValue.delete() }, { merge: true });
      return;
    }
    let pick = null;
    for (const promo of promos) {
      if (!RIDE_TYPES.has(promo.type)) continue;
      const target = Math.max(1, toInt(promo.config?.ridesRequired, 1));
      const progSnap = await col("promotionProgress").doc(`${promo.id}_${userId}`).get();
      const progress = progSnap.exists ? progSnap.data() || {} : {};
      const windowRides = toInt(progress.windowRides, 0);
      const rewardReady = progress.rewardReady === true;
      let toward = windowRides % target;
      if (!rewardReady && toward === 0 && windowRides > 0) toward = target;
      if (rewardReady) toward = target;
      const remaining = toward >= target ? 0 : Math.max(0, target - toward);
      const defaults = defaultHomeAdCopy(promo);
      const ad = promo.homeAd || {};
      const titleAr = String(ad.titleAr || "").trim() || defaults.titleAr;
      const titleEn = String(ad.titleEn || "").trim() || defaults.titleEn;
      const ready = remaining <= 0 && toward > 0;
      const copy = rewardProgressCopy({
        type: promo.type,
        remaining,
        target,
        amountIqd: toInt(promo.config?.amountIqd, 0),
        ready,
      });
      const candidate = {
        titleAr: copy.titleAr || titleAr,
        titleEn: copy.titleEn || titleEn,
        bodyAr: copy.bodyAr || String(ad.bodyAr || "").trim(),
        bodyEn: copy.bodyEn || String(ad.bodyEn || "").trim(),
        remaining,
        toward,
        target,
        promotionId: promo.id,
      };
      if (!pick || candidate.remaining < pick.remaining) pick = candidate;
    }
    if (!pick) {
      await ref.set({ homeRewardSnippet: FieldValue.delete() }, { merge: true });
      return;
    }
    await ref.set(
      {
        homeRewardSnippet: {
          title: pick.titleAr || pick.titleEn,
          body: pick.bodyAr || pick.bodyEn,
          titleAr: pick.titleAr,
          titleEn: pick.titleEn,
          bodyAr: pick.bodyAr,
          bodyEn: pick.bodyEn,
          toward: pick.toward,
          target: pick.target,
          remaining: pick.remaining,
          promotionId: pick.promotionId,
          updatedAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true },
    );
  }

  /**
   * Called from onRideUpdated once earnings are applied.
   * Returns the fraud verdict so driver campaigns only count qualifying trips.
   */
  async function onRideCompleted(rideId, ride, extras = {}) {
    const verdict = await qualifyRide(rideId, ride, extras);
    await recordDiscountRide(rideId, ride).catch((error) =>
      functions.logger.warn("promotion discount record failed", { rideId, message: error.message }),
    );
    if (extras.loyaltyCompIqd != null) {
      await recordFreeRideRedemption(rideId, ride, extras.loyaltyCompIqd).catch((error) =>
        functions.logger.warn("promotion free ride record failed", { rideId, message: error.message }),
      );
    }

    const customerId = String(ride.customerId || "");
    const driverId = String(ride.driverId || "");
    const paid = rideCountsTowardReward(ride);
    const [customerPromos, driverPromos] = await Promise.all([
      customerId && paid ? loadLiveRidePromotions("customer") : [],
      driverId && verdict.qualified ? loadLiveRidePromotions("driver") : [],
    ]);
    if (customerPromos.length > 0) {
      const profile = (await col("users").doc(customerId).get()).data() || {};
      for (const promo of customerPromos) {
        await processRidePromotion(promo.id, customerId, rideId, ride, profile).catch((error) =>
          functions.logger.error("customer promotion failed", { rideId, promotionId: promo.id, message: error.message }),
        );
      }
    }
    if (driverPromos.length > 0) {
      const [driverSnap, userSnap] = await Promise.all([
        col("drivers").doc(driverId).get(),
        col("users").doc(driverId).get(),
      ]);
      const profile = { ...(userSnap.data() || {}), ...(driverSnap.data() || {}) };
      for (const promo of driverPromos) {
        await processRidePromotion(promo.id, driverId, rideId, ride, profile).catch((error) =>
          functions.logger.error("driver promotion failed", { rideId, promotionId: promo.id, message: error.message }),
        );
      }
    }
    if (customerId && customerPromos.length > 0) {
      await refreshHomeRewardSnippet(customerId, "customer").catch(() => {});
    }
    if (driverId && driverPromos.length > 0) {
      await refreshHomeRewardSnippet(driverId, "driver").catch(() => {});
    }
    return verdict;
  }

  // --- Apply-type promotions (discount assignment, driver credit, commission discount) ---

  async function resolveTargets(entries) {
    const ids = new Set();
    const unresolved = [];
    for (const entry of entries) {
      const value = String(entry || "").trim();
      if (!value) continue;
      const digits = value.replace(/\D/g, "");
      if (digits.length >= 7 && /^[+\d\s-]+$/.test(value)) {
        let phone = value;
        try {
          phone = normalizePhone ? normalizePhone(value) : value;
        } catch (_) {}
        const snap = await col("users").where("phone", "==", phone).limit(1).get();
        if (!snap.empty) ids.add(snap.docs[0].id);
        else unresolved.push(value);
      } else {
        const snap = await col("users").doc(value).get();
        if (snap.exists) ids.add(value);
        else unresolved.push(value);
      }
    }
    return { ids: [...ids], unresolved };
  }

  async function* candidateProfiles(promo) {
    const isDriver = promo.audience === "driver";
    if (promo.targetMode === "selected") {
      const ids = promo.targetIds || [];
      for (let i = 0; i < ids.length; i += 100) {
        const chunk = ids.slice(i, i + 100);
        const userRefs = chunk.map((id) => col("users").doc(id));
        const users = await db().getAll(...userRefs);
        const drivers = isDriver
          ? await db().getAll(...chunk.map((id) => col("drivers").doc(id)))
          : [];
        for (let j = 0; j < chunk.length; j += 1) {
          const user = users[j].data();
          if (!user) continue;
          if (isDriver) {
            const driver = drivers[j].data();
            if (!driver || driver.approvalStatus !== "approved") continue;
            yield { id: chunk[j], profile: { ...user, ...driver } };
          } else if (user.role === "customer") {
            yield { id: chunk[j], profile: user };
          }
        }
      }
      return;
    }
    const base = isDriver
      ? col("drivers").where("approvalStatus", "==", "approved")
      : col("users").where("role", "==", "customer");
    let last = null;
    for (;;) {
      let query = base.orderBy(admin.firestore.FieldPath.documentId()).limit(300);
      if (last) query = query.startAfter(last);
      const snap = await query.get();
      for (const doc of snap.docs) yield { id: doc.id, profile: doc.data() || {} };
      if (snap.size < 300) return;
      last = snap.docs[snap.docs.length - 1];
    }
  }

  function hasActivePromo(user) {
    const code = String(user.promoCode || "");
    return code !== "" && toInt(user.promoRidesUsed, 0) < toInt(user.promoRidesLimit, 0);
  }

  /** Grants one apply-type promotion to one user. Idempotent by grant id. */
  async function applyToUser(promoId, userId) {
    const promoRef = col("promotions").doc(promoId);
    const grantRef = col("promotionGrants").doc(`${promoId}_${userId}`);
    const userRef = col("users").doc(userId);

    const outcome = await db().runTransaction(async (tx) => {
      const [promoSnap, grantSnap, userSnap] = await Promise.all([
        tx.get(promoRef),
        tx.get(grantRef),
        tx.get(userRef),
      ]);
      if (grantSnap.exists) return { status: "already" };
      const promo = promoSnap.exists ? { id: promoId, ...promoSnap.data() } : null;
      if (!promo || !promotionIsLive(promo)) return { status: "inactive" };
      if (promo.budgetExhausted === true) return { status: "budget" };
      const stats = promo.stats || {};
      if (promo.maxBeneficiaries != null && toInt(stats.beneficiaries, 0) >= promo.maxBeneficiaries) {
        return { status: "full" };
      }
      const user = userSnap.data() || {};
      const amount = promo.type === "promo_credit" ? toInt(promo.config.amountIqd, 0) : 0;
      if (amount > budgetRemaining(promo)) return { status: "budget" };

      const base = {
        promotionId: promoId,
        promotionType: promo.type,
        promotionTitleEn: promo.titleEn || "",
        promotionTitleAr: promo.titleAr || "",
        audience: promo.audience,
        userId,
        userName: String(user.name || ""),
        userPhone: String(user.phone || ""),
        amountIqd: amount,
        valueIqd: 0,
        createdAt: FieldValue.serverTimestamp(),
      };

      if (promo.type === "discount") {
        const code = discountCode(promo);
        if (String(user.promoCode || "") === code) return { status: "already" };
        if (hasActivePromo(user) && promo.config.replaceActivePromo !== true) {
          return { status: "has_active_promo" };
        }
        tx.set(userRef, {
          promoCode: code,
          promoRidesUsed: 0,
          promoRidesLimit: toInt(promo.config.ridesPerCustomer, 1),
          promoAssignedAt: FieldValue.serverTimestamp(),
          promoPromotionId: promoId,
        }, { merge: true });
        tx.set(grantRef, { ...base, rewardKind: "discount_assignment", status: "assigned", promoCode: code });
      } else if (promo.type === "promo_credit") {
        tx.set(grantRef, { ...base, rewardKind: "wallet_credit", status: "processing" });
      } else if (promo.type === "commission_discount") {
        const days = toInt(promo.config.durationDays, 0);
        const expiresAt = days > 0
          ? admin.firestore.Timestamp.fromMillis(Date.now() + days * 86400000)
          : null;
        const activeRef = col("drivers").doc(userId).collection("activeRewards").doc(grantRef.id);
        if (promo.config.mode === "trips") {
          tx.set(activeRef, {
            campaignId: promoId,
            promotionId: promoId,
            grantId: grantRef.id,
            type: "free_trips",
            freeTripsRemaining: toInt(promo.config.trips, 1),
            expiresAt,
            status: "active",
            createdAt: FieldValue.serverTimestamp(),
          });
        } else {
          tx.set(activeRef, {
            campaignId: promoId,
            promotionId: promoId,
            grantId: grantRef.id,
            type: "commission_discount",
            commissionDiscountPercent: toInt(promo.config.discountPercent, 0),
            remainingUses: null,
            expiresAt,
            status: "active",
            createdAt: FieldValue.serverTimestamp(),
          });
        }
        tx.set(grantRef, { ...base, rewardKind: "commission_discount", status: "active" });
      }

      tx.set(promoRef, {
        stats: {
          beneficiaries: FieldValue.increment(1),
          rewardsCount: FieldValue.increment(1),
          spentIqd: FieldValue.increment(amount),
        },
        ...(promo.budgetIqd != null && amount > 0 && amount >= budgetRemaining(promo)
          ? { budgetExhausted: true, budgetExhaustedAt: FieldValue.serverTimestamp() }
          : {}),
      }, { merge: true });
      if (amount > 0) addExpense(tx, "driverCreditIqd", amount);
      return { status: "granted", promo, amount };
    });

    if (outcome.status !== "granted") return outcome.status;
    const { promo, amount } = outcome;
    if (promo.type === "promo_credit") {
      try {
        await applyWalletDelta({
          driverId: userId,
          amountIqd: amount,
          type: "reward",
          createdBy: "system",
          note: `Promotional credit: ${promo.titleEn} (${promoId})`,
          description: `Promotional credit: ${promo.titleEn}`,
          rewardCampaignId: promoId,
          rewardGrantId: grantRef.id,
          referenceId: grantRef.id,
          idempotencyKey: `PROMO-${grantRef.id}`,
        });
        await grantRef.set({ status: "posted" }, { merge: true });
      } catch (error) {
        functions.logger.error("promotional credit failed", { grantId: grantRef.id, message: error.message });
        await grantRef.set({ status: "failed", error: String(error.message || "") }, { merge: true });
      }
    }
    if (promo.notify !== false) {
      if (promo.type === "discount") {
        const c = promo.config;
        const en = c.discountKind === "fixed"
          ? `${c.maxDiscountIqd} IQD off`
          : `${c.discountPercent}% off (up to ${c.maxDiscountIqd} IQD)`;
        const ar = c.discountKind === "fixed"
          ? `خصم ${c.maxDiscountIqd} د.ع`
          : `خصم ${c.discountPercent}% (حتى ${c.maxDiscountIqd} د.ع)`;
        await notify(userId, {
          title: "New discount for you",
          body: `${en} on your next ${c.ridesPerCustomer} ride(s).`,
          titleAr: "خصم جديد لك",
          bodyAr: `${ar} على مشاويرك الـ ${c.ridesPerCustomer} القادمة.`,
          data: { type: "promotion_discount", promotionId: promoId },
        });
      } else if (promo.type === "promo_credit") {
        await notify(userId, {
          title: "Promotional credit",
          body: `You received ${amount} IQD: ${promo.titleEn}`,
          titleAr: "رصيد ترويجي",
          bodyAr: `حصلت على ${amount} د.ع: ${promo.titleAr}`,
          data: { type: "driver_reward_credited", campaignId: promoId, grantId: grantRef.id, amountIqd: String(amount) },
        });
      } else {
        const c = promo.config;
        await notify(userId, {
          title: "Commission offer",
          body: c.mode === "trips"
            ? `No commission on your next ${c.trips} trips.`
            : `${c.discountPercent}% off commission for ${c.durationDays} days.`,
          titleAr: "عرض العمولة",
          bodyAr: c.mode === "trips"
            ? `بدون عمولة على مشاويرك الـ ${c.trips} القادمة.`
            : `خصم ${c.discountPercent}% على العمولة لمدة ${c.durationDays} يوم.`,
          data: { type: "driver_commission_offer", promotionId: promoId, grantId: grantRef.id },
        });
      }
    }
    return "granted";
  }

  /** Applies an apply-type promotion to every eligible target; safe to re-run. */
  async function applyPromotion(promoId, { timeBudgetMs = 300000 } = {}) {
    const started = Date.now();
    const snap = await col("promotions").doc(promoId).get();
    if (!snap.exists) throw httpsError("not-found", "Promotion not found.");
    const promo = { id: promoId, ...snap.data() };
    if (!APPLY_TYPES.has(promo.type)) return { granted: 0, skipped: {}, complete: true };
    if (!promotionIsLive(promo)) return { granted: 0, skipped: { inactive: 1 }, complete: true };

    let granted = 0;
    const skipped = {};
    const bump = (k) => { skipped[k] = (skipped[k] || 0) + 1; };
    let complete = true;
    for await (const { id, profile } of candidateProfiles(promo)) {
      if (Date.now() - started > timeBudgetMs) {
        complete = false;
        break;
      }
      const reason = profileEligible(promo.eligibility, profile, {
        audience: promo.audience,
        audienceSegment: promo.audienceSegment,
        startAt: promo.startAt,
        firstRegisteredCount: promo.firstRegisteredCount,
        registrationCutoffAt: promo.registrationCutoffAt,
        userId: id,
      });
      if (reason) {
        bump(reason);
        continue;
      }
      if (promo.type === "discount" && hasActivePromo(profile) && promo.config.replaceActivePromo !== true) {
        if (String(profile.promoCode || "") !== discountCode(promo)) bump("has_active_promo");
        continue;
      }
      const result = await applyToUser(promoId, id);
      if (result === "granted") granted += 1;
      else bump(result);
      if (result === "full" || result === "budget" || result === "inactive") break;
    }
    await col("promotions").doc(promoId).set({
      lastAppliedAt: FieldValue.serverTimestamp(),
      lastApplyResult: { granted, skipped, complete },
    }, { merge: true });
    return { granted, skipped, complete };
  }

  async function countEligible(promo, { limitMs = 60000 } = {}) {
    const started = Date.now();
    let eligible = 0;
    let scanned = 0;
    for await (const { id, profile } of candidateProfiles(promo)) {
      if (Date.now() - started > limitMs) return { eligible, scanned, complete: false };
      scanned += 1;
      if (profileEligible(promo.eligibility, profile, {
        audience: promo.audience,
        audienceSegment: promo.audienceSegment,
        startAt: promo.startAt,
        firstRegisteredCount: promo.firstRegisteredCount,
        registrationCutoffAt: promo.registrationCutoffAt,
        userId: id,
      })) continue;
      if (promo.type === "discount" && hasActivePromo(profile) && promo.config?.replaceActivePromo !== true) continue;
      eligible += 1;
    }
    return { eligible, scanned, complete: true };
  }

  // --- Callables ---

  const savePromotion = functions
    .runWith({ timeoutSeconds: 120 })
    .https.onCall(async (data, context) => {
      const audience = data?.audience === "driver" ? "driver" : "customer";
      await assertAdminPermissionAny(context, permsFor(audience));
      let payload;
      try {
        payload = sanitizePromotion(data || {});
      } catch (error) {
        throw httpsError("invalid-argument", error.message);
      }
      if (payload.audienceSegment === "first_registered") {
        const n = Math.max(1, toInt(payload.firstRegisteredCount, 1));
        try {
          const ranked = await db().collection("users")
            .where("role", "==", "customer")
            .orderBy("createdAt")
            .limit(n)
            .get();
          const last = ranked.docs[ranked.docs.length - 1];
          payload.registrationCutoffAt = last ? (last.data().createdAt || null) : null;
        } catch (error) {
          functions.logger.warn("registration cutoff skipped", { message: error.message });
          payload.registrationCutoffAt = null;
        }
      } else {
        payload.registrationCutoffAt = null;
      }
      const idRaw = String(data.id || "").trim();
      const isCreate = !idRaw;
      const ref = isCreate ? col("promotions").doc() : col("promotions").doc(idRaw);
      let existing = null;
      if (!isCreate) {
        const snap = await ref.get();
        if (!snap.exists || snap.data().status === "deleted") throw httpsError("not-found", "Promotion not found.");
        existing = snap.data();
        if (existing.type !== payload.type || existing.audience !== payload.audience) {
          throw httpsError("invalid-argument", "Promotion type cannot be changed. Create a new promotion instead.");
        }
      }

      if (payload.type === "discount") {
        const code = payload.config.code || existing?.config?.code || `P${ref.id.slice(0, 8).toUpperCase()}`;
        payload.config.code = code;
        const codeSnap = await col("config").doc(`promo_${code}`).get();
        if (codeSnap.exists && String(codeSnap.data().promotionId || "") !== ref.id) {
          throw httpsError("already-exists", `The promo code ${code} is already used. Choose another code.`);
        }
        if (existing?.config?.code && existing.config.code !== code) {
          throw httpsError("invalid-argument", "The promo code cannot be changed after creation.");
        }
      }

      let targetIds = [];
      let unresolved = [];
      if (payload.targetMode === "selected") {
        ({ ids: targetIds, unresolved } = await resolveTargets(payload.targetEntries));
        if (targetIds.length === 0) {
          throw httpsError("invalid-argument", "None of the selected phone numbers or IDs were found.");
        }
      }

      const write = {
        ...payload,
        startAt: ts(payload.startAt),
        endAt: ts(payload.endAt),
        eligibility: { ...payload.eligibility, joinedAfter: ts(payload.eligibility.joinedAfter) },
        targetIds,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: context.auth.uid,
      };
      if (isCreate) {
        write.createdAt = FieldValue.serverTimestamp();
        write.createdBy = context.auth.uid;
        write.stats = { participants: 0, beneficiaries: 0, rewardsCount: 0, redemptions: 0, spentIqd: 0 };
      } else if (
        payload.budgetIqd == null ||
        payload.budgetIqd > toInt(existing.stats?.spentIqd, 0)
      ) {
        write.budgetExhausted = false;
      }
      await ref.set(write, { merge: true });
      const saved = { id: ref.id, ...(existing || {}), ...write, startAt: payload.startAt, endAt: payload.endAt };
      if (write.budgetExhausted === false) saved.budgetExhausted = false;
      await syncPromotionSideEffects(saved);
      await writeAudit(isCreate ? "created" : "updated", context.auth.uid, ref.id, {
        type: payload.type,
        status: payload.status,
        titleEn: payload.titleEn,
      });

      let applyResult = null;
      if (APPLY_TYPES.has(payload.type) && payload.status === "active" && data.applyNow === true) {
        applyResult = await applyPromotion(ref.id, { timeBudgetMs: 90000 });
      }
      return { ok: true, id: ref.id, unresolved, applyResult };
    });

  const setPromotionStatus = functions
    .runWith({ timeoutSeconds: 540 })
    .https.onCall(async (data, context) => {
      await assertAdminPermissionAny(context, ANY_PERMS);
      const id = String(data?.id || "").trim();
      const status = String(data?.status || "").trim();
      if (!id || !STATUSES.has(status) || status === "draft") {
        throw httpsError("invalid-argument", "id and a valid status are required.");
      }
      const ref = col("promotions").doc(id);
      const snap = await ref.get();
      if (!snap.exists) throw httpsError("not-found", "Promotion not found.");
      const promo = { id, ...snap.data() };
      if (promo.status === "deleted" && status !== "deleted") {
        throw httpsError("failed-precondition", "Deleted promotions cannot be reactivated.");
      }
      await assertAdminPermissionAny(context, permsFor(promo.audience));
      await ref.set({
        status,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: context.auth.uid,
        ...(status === "deleted" ? { deletedAt: FieldValue.serverTimestamp() } : {}),
      }, { merge: true });
      await syncPromotionSideEffects({ ...promo, status });
      await writeAudit("status_changed", context.auth.uid, id, { status, previous: promo.status });
      let applyResult = null;
      if (status === "active" && APPLY_TYPES.has(promo.type)) {
        applyResult = await applyPromotion(id, { timeBudgetMs: 480000 });
      }
      return { ok: true, applyResult };
    });

  const applyPromotionNow = functions
    .runWith({ timeoutSeconds: 540 })
    .https.onCall(async (data, context) => {
      await assertAdminPermissionAny(context, ANY_PERMS);
      const id = String(data?.id || "").trim();
      const snap = id ? await col("promotions").doc(id).get() : null;
      if (!snap?.exists) throw httpsError("not-found", "Promotion not found.");
      await assertAdminPermissionAny(context, permsFor(snap.data().audience));
      const result = await applyPromotion(id, { timeBudgetMs: 480000 });
      await writeAudit("applied", context.auth.uid, id, result);
      return { ok: true, ...result };
    });

  const previewPromotionAudience = functions
    .runWith({ timeoutSeconds: 120 })
    .https.onCall(async (data, context) => {
      await assertAdminPermissionAny(context, ANY_PERMS);
      const id = String(data?.id || "").trim();
      const snap = id ? await col("promotions").doc(id).get() : null;
      if (!snap?.exists) throw httpsError("not-found", "Promotion not found.");
      await assertAdminPermissionAny(context, permsFor(snap.data().audience));
      return countEligible({ id, ...snap.data() });
    });

  /** Who is closest to earning a ride-based reward (for admin). */
  const listPromotionStandings = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ANY_PERMS);
    const id = String(data?.id || "").trim();
    const snap = id ? await col("promotions").doc(id).get() : null;
    if (!snap?.exists) throw httpsError("not-found", "Promotion not found.");
    const promo = { id, ...snap.data() };
    await assertAdminPermissionAny(context, permsFor(promo.audience));
    if (!RIDE_TYPES.has(promo.type)) {
      return { rows: [], target: 0, promotionTitle: promo.titleEn || promo.titleAr || "" };
    }
    const target = Math.max(1, toInt(promo.config?.ridesRequired, 1));
    const maxPerUser = Math.max(1, toInt(promo.maxRewardsPerUser, 1));
    const progressSnap = await col("promotionProgress").where("promotionId", "==", id).limit(500).get();
    const rows = progressSnap.docs.map((doc) => {
      const x = doc.data();
      const windowRides = toInt(x.windowRides, 0);
      const rewardsCount = toInt(x.rewardsCount, 0);
      let toward = windowRides % target;
      if (toward === 0 && windowRides > 0) toward = target;
      const remaining = Math.max(0, target - toward);
      const percent = Math.min(100, Math.round((toward / target) * 100));
      const ready = toward >= target && rewardsCount < maxPerUser;
      return {
        userId: String(x.userId || ""),
        userName: String(x.userName || ""),
        userPhone: String(x.userPhone || ""),
        ridesTotal: toInt(x.rides, 0),
        toward,
        target,
        remaining,
        percent,
        rewardsCount,
        ready,
      };
    });
    rows.sort((a, b) => {
      if (a.ready !== b.ready) return a.ready ? -1 : 1;
      if (a.remaining !== b.remaining) return a.remaining - b.remaining;
      return b.percent - a.percent;
    });
    const limit = Math.min(80, Math.max(1, toInt(data?.limit, 50)));
    return {
      rows: rows.slice(0, limit),
      target,
      promotionTitle: promo.titleEn || promo.titleAr || "",
    };
  });

  const reviewDriverRewardGrant = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, DRIVER_PERMS);
    const grantId = String(data?.grantId || "").trim();
    const action = String(data?.action || "").trim();
    if (!grantId || !["approve", "reject"].includes(action)) {
      throw httpsError("invalid-argument", "grantId and action are required.");
    }
    const grantRef = col("promotionGrants").doc(grantId);
    const claim = await db().runTransaction(async (tx) => {
      const snap = await tx.get(grantRef);
      if (!snap.exists) throw httpsError("not-found", "Reward not found.");
      const grant = snap.data() || {};
      if (grant.rewardKind !== "wallet_credit" || grant.audience !== "driver") {
        throw httpsError("failed-precondition", "not_driver_reward");
      }
      if (grant.status === "posted") return { duplicate: true, grant };
      if (grant.status === "paying" && action === "approve") return { grant };
      if (grant.status !== "pending") {
        throw httpsError("failed-precondition", "not_pending");
      }
      tx.set(grantRef, {
        status: action === "approve" ? "paying" : "rejected",
        reviewedAt: FieldValue.serverTimestamp(),
        reviewedBy: context.auth.uid,
      }, { merge: true });
      return { grant };
    });
    if (claim.duplicate) return { ok: true, duplicate: true, status: "posted" };
    const grant = claim.grant || {};
    const amountIqd = Math.max(0, toInt(grant.amountIqd, 0));
    const driverId = String(grant.userId || "");
    if (action === "reject") {
      if (amountIqd > 0 && grant.promotionId) {
        await col("promotions").doc(String(grant.promotionId)).set({
          stats: { spentIqd: FieldValue.increment(-amountIqd) },
        }, { merge: true });
      }
      if (grant.promotionId && driverId) {
        await col("promotionProgress").doc(`${grant.promotionId}_${driverId}`).set({
          pendingRewardIqd: 0,
        }, { merge: true });
      }
      await notify(driverId, {
        title: "لم تتم الموافقة على المكافأة",
        body: "راجعت الإدارة المكافأة ولم تتم إضافتها إلى رصيدك.",
        titleAr: "لم تتم الموافقة على المكافأة",
        bodyAr: "راجعت الإدارة المكافأة ولم تتم إضافتها إلى رصيدك.",
        data: { type: "driver_reward_rejected", grantId },
      });
      return { ok: true, status: "rejected" };
    }
    try {
      const walletResult = await applyWalletDelta({
        driverId,
        amountIqd,
        type: "reward",
        createdBy: context.auth.uid,
        note: `Reward approved (${grant.promotionId || grantId})`,
        description: "Approved driver reward",
        rewardCampaignId: grant.promotionId || "",
        rewardGrantId: grantId,
        referenceId: grantId,
        idempotencyKey: `PROMO-${grantId}`,
        lockPromotional: false,
      });
      await grantRef.set({
        status: "posted",
        approvedAt: FieldValue.serverTimestamp(),
        approvedBy: context.auth.uid,
      }, { merge: true });
      if (walletResult?.duplicate !== true) {
        await recordExpense("driverBonusIqd", amountIqd);
      }
      if (grant.promotionId && driverId) {
        await col("promotionProgress").doc(`${grant.promotionId}_${driverId}`).set({
          pendingRewardIqd: 0,
        }, { merge: true });
      }
      await notify(driverId, {
        title: "تمت الموافقة على المكافأة",
        body: `أُضيفت ${amountIqd} د.ع إلى رصيدك القابل للسحب.`,
        titleAr: "تمت الموافقة على المكافأة",
        bodyAr: `أُضيفت ${amountIqd} د.ع إلى رصيدك القابل للسحب.`,
        data: { type: "driver_reward_approved", grantId, amountIqd: String(amountIqd) },
      });
      return { ok: true, status: "posted", amountIqd };
    } catch (error) {
      await grantRef.set({ status: "pending", error: String(error.message || "") }, { merge: true });
      functions.logger.error("driver reward approval failed", { grantId, message: error.message });
      throw httpsError("internal", "reward_credit_failed");
    }
  });

  const updatePromotionPayout = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, CUSTOMER_PERMS);
    const grantId = String(data?.grantId || "").trim();
    const status = String(data?.status || "").trim();
    if (!grantId || !["paid", "cancelled"].includes(status)) {
      throw httpsError("invalid-argument", "grantId and status (paid or cancelled) are required.");
    }
    const grantRef = col("promotionGrants").doc(grantId);
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(grantRef);
      if (!snap.exists || snap.data().rewardKind !== "cash_payout") {
        throw httpsError("not-found", "Payout not found.");
      }
      const grant = snap.data();
      if (grant.status !== "pending") {
        throw httpsError("failed-precondition", `This payout is already ${grant.status}.`);
      }
      tx.update(grantRef, {
        status,
        note: String(data.note || "").trim(),
        [`${status}At`]: FieldValue.serverTimestamp(),
        [`${status}By`]: context.auth.uid,
      });
      if (status === "cancelled") {
        const amount = toInt(grant.amountIqd, 0);
        tx.set(col("promotions").doc(grant.promotionId), {
          stats: { spentIqd: FieldValue.increment(-amount) },
        }, { merge: true });
        addExpense(tx, "customerCashIqd", -amount, -1);
      }
    });
    await writeAudit(`payout_${status}`, context.auth.uid, null, { grantId });
    return { ok: true };
  });

  const savePromotionRules = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ANY_PERMS);
    const rules = sanitizeRules(data || {});
    await col("config").doc("promotion_rules").set({
      ...rules,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: context.auth.uid,
    });
    await writeAudit("rules_updated", context.auth.uid, null, rules);
    return { ok: true, rules };
  });

  const saveWelcomeCredit = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, DRIVER_PERMS);
    const amountIqd = Math.max(0, toInt(data?.amountIqd, 0));
    await col("config").doc("wallet").set({
      registrationBonusIqd: amountIqd,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: context.auth.uid,
    }, { merge: true });
    await writeAudit("welcome_credit_updated", context.auth.uid, null, { amountIqd });
    return { ok: true, amountIqd };
  });

  // --- Maintenance ---

  const promotionsMaintenance = functions
    .runWith({ timeoutSeconds: 540 })
    .pubsub.schedule("every 30 minutes")
    .onRun(async () => {
      const now = new Date();
      const snap = await col("promotions").where("status", "in", ["active", "paused"]).limit(200).get();
      let ended = 0;
      let applied = 0;
      for (const doc of snap.docs) {
        const promo = { id: doc.id, ...doc.data() };
        const end = toDate(promo.endAt);
        if (promo.status === "active" && end && now > end) {
          await doc.ref.set({ status: "ended", endedAt: FieldValue.serverTimestamp() }, { merge: true });
          await syncPromotionSideEffects({ ...promo, status: "ended" });
          await writeAudit("ended_automatically", "system", promo.id, {});
          ended += 1;
          continue;
        }
        await syncPromotionSideEffects(promo);
        if (promo.autoApplyNew === true && promotionIsLive(promo) && promo.budgetExhausted !== true) {
          try {
            const result = await applyPromotion(promo.id, { timeBudgetMs: 60000 });
            applied += result.granted;
          } catch (error) {
            functions.logger.warn("promotion auto-apply failed", { promotionId: promo.id, message: error.message });
          }
        }
      }
      functions.logger.info("promotionsMaintenance", { checked: snap.size, ended, applied });
      return null;
    });

  /**
   * Customer profiles are created by the apps. Keep signup promo fields
   * consistent with config and drop reward counters a client must not set.
   */
  const onUserCreatedForPromotions = functions.firestore
    .document("users/{userId}")
    .onCreate(async (snap) => {
      const user = snap.data() || {};
      if (user.role !== "customer") return null;
      const patch = {};
      for (const key of [
        "loyaltyFreeRidesRemaining",
        "loyaltyFreeRidesEarned",
        "loyaltyFreeRidesRedeemed",
        "completedRidesCount",
      ]) {
        if (toInt(user[key], 0) !== 0) patch[key] = 0;
      }
      const code = String(user.promoCode || "");
      if (code) {
        const promoSnap = await col("config").doc(`promo_${code}`).get();
        const config = promoConfigFromDoc(promoSnap.exists ? promoSnap.data() : null);
        const valid = config.enabled && config.autoAssignOnSignup && config.code === code;
        if (!valid) {
          patch.promoCode = FieldValue.delete();
          patch.promoRidesUsed = FieldValue.delete();
          patch.promoRidesLimit = FieldValue.delete();
        } else {
          const limit = Math.max(0, config.maxRides);
          if (toInt(user.promoRidesLimit, 0) !== limit) patch.promoRidesLimit = limit;
          if (toInt(user.promoRidesUsed, 0) !== 0) patch.promoRidesUsed = 0;
        }
      }
      if (Object.keys(patch).length > 0) {
        await snap.ref.set(patch, { merge: true });
        functions.logger.info("signup promo fields normalized", { userId: snap.id, keys: Object.keys(patch) });
      }
      return null;
    });

  /**
   * Grants a free ride that was earned but never written, then the next booking can redeem it.
   * The grant document id matches the completion path, so the same cycle cannot be paid twice.
   */
  async function settleCustomerFreeRides(userId) {
    if (!userId) return { granted: false };
    const userRef = col("users").doc(userId);
    const userSnap = await userRef.get();
    const user = userSnap.data() || {};
    if (toInt(user.loyaltyFreeRidesRemaining, 0) > 0) return { granted: false };

    const promos = await loadLiveRidePromotions("customer");
    const freePromos = promos.filter((promo) => promo.type === "free_ride_every_n");
    for (const promo of freePromos) {
      const progressRef = col("promotionProgress").doc(`${promo.id}_${userId}`);
      const progressSnap = await progressRef.get();
      const progress = progressSnap.data() || {};
      const owed = freeRidesOwed({
        type: promo.type,
        config: promo.config || {},
        windowRides: progress.windowRides,
        rewardsCount: progress.rewardsCount,
        maxRewardsPerUser: promo.maxRewardsPerUser,
      });
      if (owed <= 0) continue;
      const rewardsCount = toInt(progress.rewardsCount, 0);
      const grantId = `${promo.id}_${userId}_${rewardsCount + 1}`;
      const perCycle = Math.max(1, toInt(promo.config?.freeRides, 1));
      const freeRides = owed * perCycle;
      const wrote = await db().runTransaction(async (tx) => {
        const grantRef = col("promotionGrants").doc(grantId);
        const [grantSnap, freshProgress, freshUser] = await Promise.all([
          tx.get(grantRef),
          tx.get(progressRef),
          tx.get(userRef),
        ]);
        if (grantSnap.exists) return false;
        if (toInt(freshUser.data()?.loyaltyFreeRidesRemaining, 0) > 0) return false;
        const fresh = freshProgress.data() || {};
        const stillOwed = freeRidesOwed({
          type: promo.type,
          config: promo.config || {},
          windowRides: fresh.windowRides,
          rewardsCount: fresh.rewardsCount,
          maxRewardsPerUser: promo.maxRewardsPerUser,
        });
        if (stillOwed <= 0) return false;
        tx.set(grantRef, {
          promotionId: promo.id,
          promotionType: promo.type,
          audience: "customer",
          userId,
          rewardKind: "free_ride",
          freeRides: stillOwed * perCycle,
          status: "available",
          createdAt: FieldValue.serverTimestamp(),
        });
        tx.set(userRef, {
          loyaltyFreeRidesRemaining: FieldValue.increment(stillOwed * perCycle),
          loyaltyFreeRidesEarned: FieldValue.increment(stillOwed * perCycle),
        }, { merge: true });
        tx.set(progressRef, {
          rewardsCount: toInt(fresh.rewardsCount, 0) + stillOwed,
          rewardReady: true,
          updatedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
        tx.set(col("promotionFreeRideQueue").doc(userId), {
          items: FieldValue.arrayUnion(...Array.from({ length: stillOwed * perCycle }, (_, i) => ({
            promotionId: promo.id,
            grantId,
            n: i + 1,
          }))),
          updatedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
        return true;
      });
      if (wrote) {
        await notify(userId, {
          title: "مشوارك القادم مجاني",
          body: freeRides > 1 ? `مشاويرك الـ ${freeRides} القادمة مجانية.` : "مشوارك القادم مجاني",
          titleAr: "مشوارك القادم مجاني",
          bodyAr: freeRides > 1 ? `مشاويرك الـ ${freeRides} القادمة مجانية.` : "مشوارك القادم مجاني",
          soundName: "customer_ride_accepted",
          data: { type: "promotion_free_ride", promotionId: promo.id, grantId },
        });
        return { granted: true };
      }
    }

    const globalLive = freePromos.some((promo) => {
      const districts = promo.eligibility?.districtIds || [];
      return districts.length === 0;
    });
    if (globalLive) return { granted: false };

    const loyaltySnap = await col("config").doc("loyalty").get();
    const loyalty = loyaltySnap.data() || {};
    if (loyalty.enabled !== true) return { granted: false };
    const paid = user.eligiblePaidRidesCount == null
      ? toInt(user.completedRidesCount, 0)
      : toInt(user.eligiblePaidRidesCount, 0);
    const owed = loyaltyCyclesOwed(
      paid,
      loyalty.ridesRequired,
      loyalty.repeats !== false,
      user.loyaltyFreeRidesEarned,
    );
    if (owed <= 0) return { granted: false };
    const markerId = `${userId}_${toInt(user.loyaltyFreeRidesEarned, 0) + 1}`;
    const wrote = await db().runTransaction(async (tx) => {
      const markerRef = col("legacyFreeRideGrants").doc(markerId);
      const [marker, freshUser] = await Promise.all([tx.get(markerRef), tx.get(userRef)]);
      if (marker.exists) return false;
      const fresh = freshUser.data() || {};
      if (toInt(fresh.loyaltyFreeRidesRemaining, 0) > 0) return false;
      const still = loyaltyCyclesOwed(
        fresh.eligiblePaidRidesCount == null
          ? toInt(fresh.completedRidesCount, 0)
          : toInt(fresh.eligiblePaidRidesCount, 0),
        loyalty.ridesRequired,
        loyalty.repeats !== false,
        fresh.loyaltyFreeRidesEarned,
      );
      if (still <= 0) return false;
      tx.set(markerRef, {
        userId,
        freeRides: still,
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.set(userRef, {
        loyaltyFreeRidesRemaining: FieldValue.increment(still),
        loyaltyFreeRidesEarned: FieldValue.increment(still),
      }, { merge: true });
      return true;
    });
    if (!wrote) return { granted: false };
    await notify(userId, {
      title: "مشوارك القادم مجاني",
      body: "مشوارك القادم مجاني",
      titleAr: "مشوارك القادم مجاني",
      bodyAr: "مشوارك القادم مجاني",
      soundName: "customer_ride_accepted",
      data: { type: "loyalty_free_ride", grantId: markerId },
    });
    return { granted: true };
  }

  return {
    onRideCompleted,
    settleCustomerFreeRides,
    recordExpense,
    savePromotion,
    setPromotionStatus,
    applyPromotionNow,
    previewPromotionAudience,
    listPromotionStandings,
    updatePromotionPayout,
    reviewDriverRewardGrant,
    savePromotionRules,
    saveWelcomeCredit,
    promotionsMaintenance,
    onUserCreatedForPromotions,
  };
}

module.exports = {
  createPromotionsModule,
  sanitizePromotion,
  sanitizeRules,
  promotionIsLive,
  profileEligible,
  evaluateTrip,
  rideRewardReached,
  freeRidesOwed,
  loyaltyCyclesOwed,
  campaignOwnsCustomerFreeRide,
  rideCountsTowardReward,
  rewardProgressCopy,
  rewardGrantCap,
  restartRewardCycle,
  driverFreeRideCompensationIqd,
  dayKey,
  monthKey,
  DEFAULT_RULES,
};
