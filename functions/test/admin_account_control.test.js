const test = require("node:test");
const assert = require("node:assert/strict");
const {
  deltaToReachBalance,
  rewardCountDelta,
  rideReviewPatch,
  accessPatch,
  pickProfilePatch,
  requireReason,
  clampCounter,
  idempotencyDocId,
} = require("../admin_account_control");

test("target balance is a delta, never a raw overwrite plan without before/after", () => {
  const plan = deltaToReachBalance(3500, 1500);
  assert.equal(plan.currentBalanceIqd, 3500);
  assert.equal(plan.targetBalanceIqd, 1500);
  assert.equal(plan.deltaIqd, -2000);
  assert.throws(() => deltaToReachBalance(100, -1));
});

test("reward counter only moves when approval changes", () => {
  assert.equal(rewardCountDelta("", "approved"), 1);
  assert.equal(rewardCountDelta("approved", "excluded"), -1);
  assert.equal(rewardCountDelta("approved", "approved"), 0);
  assert.equal(rewardCountDelta("pending", "rejected"), 0);
  assert.equal(clampCounter(-3), 0);
});

test("ride review flags records and never deletes them", () => {
  const patch = rideReviewPatch("excluded", "admin1", "احتيال", "2026-12-14");
  assert.equal(patch.rewardExcluded, true);
  assert.equal(patch.rewardApprovalStatus, "excluded");
  assert.equal(patch.rewardReviewReason, "احتيال");
});

test("access modes block or restore without hardcoded accounts", () => {
  assert.equal(accessPatch("blocked").isBlocked, true);
  assert.equal(accessPatch("active").isBlocked, false);
  assert.equal(accessPatch("suspended").accountAccess, "suspended");
});

test("profile patch is whitelisted and reason is mandatory", () => {
  const patch = pickProfilePatch({ name: "Ali", role: "manager", walletBalanceIqd: "9" });
  assert.deepEqual(patch, { name: "Ali" });
  assert.throws(() => requireReason("no"));
  assert.equal(idempotencyDocId("acct-key-01").includes("acct-key-01"), true);
});
