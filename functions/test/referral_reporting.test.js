const test = require("node:test");
const assert = require("node:assert/strict");
const { summarizeRewards } = require("../referral_reporting");
const { referralRewardNotification } = require("../referral_notifications");

test("referral liabilities separate reserved cash, known caps and uncapped uses", () => {
  const now = 100;
  const valid = { expiresAt: 200 };
  const report = summarizeRewards([
    { ...valid, terms: { type: "fixed", value: 2500, maxDiscountIqd: 1500, discountedRides: 3 },
      remainingRides: 2, reservedRides: 1 },
    { ...valid, terms: { type: "percent", value: 50, maxDiscountIqd: null, discountedRides: 2 },
      remainingRides: 2 },
    { expiresAt: 100, terms: { type: "fixed", value: 1000, discountedRides: 1 },
      remainingRides: 1 },
    { ...valid, terms: { type: "fixed", value: 1500, discountedRides: 1 },
      remainingRides: 0 },
  ], now, 1200);
  assert.deepEqual(report, {
    issuedRewards: 4, availableRewards: 2, redeemedRewards: 1, expiredRewards: 1,
    availableRewardUses: 3, redeemedRewardUses: 2, uncappedRewardUses: 2,
    maximumUnreservedLiabilityIqd: 1500, reservedIqd: 1200, maximumKnownLiabilityIqd: 2700,
  });
});

test("referrer and referred notifications have independent stable delivery keys", () => {
  const ar = referralRewardNotification("inviter", "reward-1", "ar-IQ");
  const en = referralRewardNotification("referred", "reward-1", "en-US");
  assert.equal(ar.title, "مكافأة إحالة متاحة");
  assert.equal(en.title, "Referral reward available");
  assert.equal(ar.payload.type, "referral_reward_available");
  assert.equal(ar.collapseKey, referralRewardNotification("inviter", "reward-1", "en").collapseKey);
  assert.equal(ar.collapseKey.length, 64);
  assert.notEqual(ar.collapseKey, en.collapseKey);
});
