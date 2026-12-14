const test = require("node:test");
const assert = require("node:assert/strict");
const {
  rideAdminRewardApproved,
  ridesForRewardEligibility,
} = require("../reward_eligibility");
const { rideCountsTowardReward } = require("../promotions");

test("legacy completed rides without review status count toward rewards", () => {
  assert.equal(
    rideCountsTowardReward({ status: "completed", fareAmountIqd: 3000 }),
    true,
  );
});

test("pending admin review blocks reward counting", () => {
  assert.equal(
    rideCountsTowardReward({
      status: "completed",
      fareAmountIqd: 3000,
      rewardApprovalStatus: "pending",
    }),
    false,
  );
});

test("approved rides count after admin review", () => {
  assert.equal(
    rideCountsTowardReward({
      status: "completed",
      fareAmountIqd: 3000,
      rewardApprovalStatus: "approved",
    }),
    true,
  );
});

test("ridesForRewardEligibility prefers rewardEligibleRideCount when set", () => {
  assert.equal(
    ridesForRewardEligibility({ completedRidesCount: 10, rewardEligibleRideCount: 3 }),
    3,
  );
  assert.equal(ridesForRewardEligibility({ completedRidesCount: 10 }), 10);
});

test("rideAdminRewardApproved treats missing status as legacy approved", () => {
  assert.equal(rideAdminRewardApproved({ status: "completed" }), true);
  assert.equal(rideAdminRewardApproved({ rewardApprovalStatus: "excluded" }), false);
});