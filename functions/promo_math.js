/**
 * Server copy of the published apps' promo maths (lib/core/services/promo_service.dart
 * applyPromo + PromoCodeConfig.fromMap). Must stay identical, or bookings from
 * current apps are rejected.
 */

const FREE3_DEFAULTS = Object.freeze({
  code: "FREE3",
  enabled: true,
  autoAssignOnSignup: true,
  discountPercent: 50,
  maxDiscountIqd: 1000,
  maxRides: 2,
  expiresAt: null,
  maxTotalRedemptions: null,
  currentRedemptions: 0,
  districtIds: [],
  minCompletedRidesForEligibility: 0,
  kind: "ride",
});

function toInt(value, fallback) {
  const n = Number(value);
  return Number.isFinite(n) ? Math.trunc(n) : fallback;
}

function toDate(value) {
  if (!value) return null;
  if (typeof value.toDate === "function") return value.toDate();
  const d = new Date(value);
  return Number.isNaN(d.getTime()) ? null : d;
}

/** Mirrors PromoCodeConfig.fromMap: a missing document yields the FREE3 defaults. */
function promoConfigFromDoc(data) {
  if (!data) return { ...FREE3_DEFAULTS };
  return {
    code: typeof data.code === "string" ? data.code : FREE3_DEFAULTS.code,
    enabled: typeof data.enabled === "boolean" ? data.enabled : true,
    autoAssignOnSignup:
      typeof data.autoAssignOnSignup === "boolean" ? data.autoAssignOnSignup : true,
    discountPercent: toInt(data.discountPercent, FREE3_DEFAULTS.discountPercent),
    maxDiscountIqd: toInt(data.maxDiscountIqd, FREE3_DEFAULTS.maxDiscountIqd),
    maxRides: toInt(data.maxRides, FREE3_DEFAULTS.maxRides),
    expiresAt: toDate(data.expiresAt),
    maxTotalRedemptions:
      data.maxTotalRedemptions == null ? null : toInt(data.maxTotalRedemptions, null),
    currentRedemptions: toInt(data.currentRedemptions, 0),
    districtIds: Array.isArray(data.districtIds) ? data.districtIds.map(String) : [],
    minCompletedRidesForEligibility: toInt(data.minCompletedRidesForEligibility, 0),
    kind: typeof data.kind === "string" ? data.kind : "both",
  };
}

/**
 * Discount the app would apply for this customer and base fare (0 = none).
 * `user` needs promoCode, promoRidesUsed, promoRidesLimit, completedRidesCount.
 */
function promoDiscountFor({ user, config, baseFareIqd, districtId = "", now = new Date() }) {
  const base = toInt(baseFareIqd, 0);
  if (base <= 0) return 0;
  const promoCode = String(user.promoCode || "");
  const used = toInt(user.promoRidesUsed, 0);
  const limit = toInt(user.promoRidesLimit, 0);
  if (!promoCode || used >= limit) return 0;

  const kindAllowed = config.kind === "both" || config.kind === "ride";
  const districtAllowed =
    config.districtIds.length === 0 ||
    (districtId !== "" && config.districtIds.includes(districtId));
  const eligibilityOk =
    toInt(user.completedRidesCount, 0) >= config.minCompletedRidesForEligibility;
  const expired = config.expiresAt != null && now > config.expiresAt;
  const limitReached =
    config.maxTotalRedemptions != null &&
    config.currentRedemptions >= config.maxTotalRedemptions;

  if (
    !config.enabled ||
    expired ||
    limitReached ||
    !kindAllowed ||
    !districtAllowed ||
    !eligibilityOk ||
    promoCode !== config.code
  ) {
    return 0;
  }
  const raw = Math.round((base * config.discountPercent) / 100);
  return Math.min(Math.max(raw, 0), config.maxDiscountIqd);
}

module.exports = { FREE3_DEFAULTS, promoConfigFromDoc, promoDiscountFor };
