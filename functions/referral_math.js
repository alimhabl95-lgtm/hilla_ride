const DEFAULT_REWARD = Object.freeze({
  type: "percent", value: 50, discountedRides: 1, maxDiscountIqd: null, validDays: 30,
});
const DEFAULT_CONFIG = Object.freeze({
  enabled: false,
  requiredCompletedRides: 2,
  referrerReward: DEFAULT_REWARD,
  referredReward: DEFAULT_REWARD,
  eligibleDistrictIds: Object.freeze([]),
  eligibleSubDistrictIds: Object.freeze([]),
  maxRewardedReferrals: 10,
  dailyBudgetIqd: 0,
  weeklyBudgetIqd: 0,
  monthlyBudgetIqd: 0,
});

const ID = /^[A-Za-z0-9_-]{1,128}$/;
const MAX_IQD = 1_000_000_000;
function integer(value, key, min, max) {
  if (!Number.isSafeInteger(value) || value < min || value > max) {
    throw new TypeError(key);
  }
  return value;
}

function assertKeys(input, allowed, key) {
  if (!input || typeof input !== "object" || Array.isArray(input) ||
      Object.keys(input).some((field) => !Object.hasOwn(allowed, field))) {
    throw new TypeError(key);
  }
}

function areaList(value, key) {
  if (!Array.isArray(value) || value.length > 200 ||
      value.some((id) => typeof id !== "string" || !ID.test(id))) {
    throw new TypeError(key);
  }
  return [...new Set(value)];
}

function terms(data, key) {
  assertKeys(data, DEFAULT_REWARD, key);
  const { type, value, discountedRides, maxDiscountIqd, validDays } = {
    ...DEFAULT_REWARD, ...data,
  };
  if (type !== "percent" && type !== "fixed") throw new TypeError(`${key}.type`);
  return {
    type,
    value: integer(value, `${key}.value`, 1, type === "percent" ? 100 : MAX_IQD),
    discountedRides: integer(discountedRides, `${key}.discountedRides`, 1, 100),
    maxDiscountIqd: maxDiscountIqd === null ? null :
      integer(maxDiscountIqd, `${key}.maxDiscountIqd`, 1, MAX_IQD),
    validDays: integer(validDays, `${key}.validDays`, 1, 365),
  };
}

function normalizeConfig(input, base = DEFAULT_CONFIG) {
  assertKeys(input, DEFAULT_CONFIG, "config");
  const data = { ...base, ...input };
  if (typeof data.enabled !== "boolean") throw new TypeError("enabled");
  return {
    enabled: data.enabled,
    requiredCompletedRides: integer(data.requiredCompletedRides, "requiredCompletedRides", 1, 100),
    referrerReward: terms({ ...base.referrerReward, ...checkedTerms(input, "referrerReward") }, "referrerReward"),
    referredReward: terms({ ...base.referredReward, ...checkedTerms(input, "referredReward") }, "referredReward"),
    eligibleDistrictIds: areaList(data.eligibleDistrictIds, "eligibleDistrictIds"),
    eligibleSubDistrictIds: areaList(data.eligibleSubDistrictIds, "eligibleSubDistrictIds"),
    maxRewardedReferrals: integer(data.maxRewardedReferrals, "maxRewardedReferrals", 1, 100),
    ...Object.fromEntries(["dailyBudgetIqd", "weeklyBudgetIqd", "monthlyBudgetIqd"].map((key) =>
      [key, data[key] === null ? null : integer(data[key], key, 0, MAX_IQD)])),
  };
}

function checkedTerms(input, key) {
  if (!Object.hasOwn(input, key)) return {};
  assertKeys(input[key], DEFAULT_REWARD, key);
  return input[key];
}

function withinAreas(policy, district, sub) {
  return (!policy.eligibleDistrictIds.length || policy.eligibleDistrictIds.includes(district)) &&
    (!policy.eligibleSubDistrictIds.length || policy.eligibleSubDistrictIds.includes(sub));
}

const calendar = new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Baghdad", year: "numeric", month: "2-digit", day: "2-digit",
});
function budgetPeriods(now) {
  const parts = Object.fromEntries(calendar.formatToParts(now).map(({ type, value }) => [type, value]));
  const day = `${parts.year}-${parts.month}-${parts.day}`;
  const monday = new Date(`${day}T00:00:00Z`);
  monday.setUTCDate(monday.getUTCDate() - ((monday.getUTCDay() + 6) % 7));
  return {
    dailyBudgetIqd: `day_${day}`,
    weeklyBudgetIqd: `week_${monday.toISOString().slice(0, 10)}`,
    monthlyBudgetIqd: `month_${day.slice(0, 7)}`,
  };
}

function discountFor(terms, gross) {
  return Math.min(gross, terms.maxDiscountIqd ?? gross,
    terms.type === "fixed" ? terms.value : Math.floor(gross * terms.value / 100));
}

function budgetFits(config, entries, discount) {
  return entries.every(({ key, reservedIqd = 0, spentIqd = 0 }) =>
    config[key] === null || reservedIqd + spentIqd + discount <= config[key]);
}

function millis(value) {
  return value?.toMillis?.() ?? (value instanceof Date ? value.getTime() : Number(value) || 0);
}

function qualifyingRide(ride, driver, claim, paidAt, enabledAt) {
  const created = millis(ride.createdAt);
  const started = millis(ride.startedAt);
  const ended = millis(ride.endedAt);
  const claimed = millis(claim.createdAt);
  return ride.status === "completed" && ride.earningsApplied === true &&
    ride.cashCollectedByDriver === true && ride.paymentMethod === "cash" &&
    ride.referralVersion !== 1 && ride.loyaltyFreeRide !== true &&
    ride.privateTesting !== true &&
    String(ride.promoCode || "").toUpperCase() !== "LOYALTY" &&
    Number.isSafeInteger(ride.fareAmountIqd) && ride.fareAmountIqd > 0 &&
    !!driver && driver.isFakeDriver !== true && driver.isBlocked !== true &&
    driver.isRemoved !== true && driver.approvalStatus === "approved" &&
    ride.driverId !== ride.customerId && ride.driverId !== claim.referrerId &&
    claimed > 0 && created >= claimed && started >= created && ended >= started &&
    paidAt >= ended && paidAt >= enabledAt &&
    withinAreas(claim, ride.districtId, ride.subDistrictId);
}

module.exports = {
  DEFAULT_CONFIG, ID, MAX_IQD, normalizeConfig, withinAreas, budgetPeriods,
  discountFor, budgetFits, millis, integer, qualifyingRide,
};
