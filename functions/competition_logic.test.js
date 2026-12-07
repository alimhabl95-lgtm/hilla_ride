const assert = require("assert");
const {
  budgetSnapshot,
  canActivate,
  selectWinners,
  creditDecision,
  areaMatches,
} = require("./competition_logic");

const shomali = { subDistrictId: "shumali", districtId: "hashimiya", provinceId: "babil" };
const qasim = { subDistrictId: "qasim", districtId: "hashimiya", provinceId: "babil" };

assert.strictEqual(canActivate(100000, [50000, 30000, 20000]), true);
assert.strictEqual(canActivate(90000, [50000, 30000, 20000]), false);

const activeBudget = budgetSnapshot({
  maxBudgetIqd: 100000,
  prizeAmountsIqd: [50000, 30000, 20000],
  status: "active",
  entries: [],
});
assert.strictEqual(activeBudget.reservedBudgetIqd, 100000);
assert.strictEqual(activeBudget.remainingBudgetIqd, 0);
assert.strictEqual(activeBudget.paidRewardsIqd, 0);

const closedBudget = budgetSnapshot({
  maxBudgetIqd: 100000,
  prizeAmountsIqd: [50000, 30000, 20000],
  status: "approved",
  entries: [
    { rewardStatus: "paid", prizeIqd: 50000 },
    { rewardStatus: "approved", prizeIqd: 30000 },
    { rewardStatus: "rejected", prizeIqd: 20000 },
  ],
});
assert.strictEqual(closedBudget.reservedBudgetIqd, 80000);
assert.strictEqual(closedBudget.approvedRewardsIqd, 80000);
assert.strictEqual(closedBudget.paidRewardsIqd, 50000);
assert.strictEqual(closedBudget.remainingBudgetIqd, 20000);

const selected = selectWinners(
  [
    { userId: "a", paidRideCount: 4, updatedAt: 2 },
    { userId: "b", paidRideCount: 9, updatedAt: 5 },
    { userId: "c", paidRideCount: 9, updatedAt: 1 },
    { userId: "d", paidRideCount: 1, updatedAt: 1 },
  ],
  {
    winnerCount: 3,
    prizeAmountsIqd: [50000, 30000, 20000],
    maxBudgetIqd: 100000,
    minCompletedPaidRides: 3,
  },
);
assert.deepStrictEqual(
  selected.winners.map((winner) => winner.userId),
  ["c", "b", "a"],
);
assert.strictEqual(selected.spent, 100000);

const overBudget = selectWinners(
  [
    { userId: "a", paidRideCount: 5, updatedAt: 1 },
    { userId: "b", paidRideCount: 4, updatedAt: 1 },
  ],
  {
    winnerCount: 2,
    prizeAmountsIqd: [80000, 50000],
    maxBudgetIqd: 100000,
    minCompletedPaidRides: 1,
  },
);
assert.strictEqual(overBudget.winners.length, 1);

assert.strictEqual(creditDecision({ provisional: true, rewardStatus: "pending_approval" }), "claim");
assert.strictEqual(creditDecision({ rewardStatus: "crediting" }), "resume");
assert.strictEqual(creditDecision({ rewardStatus: "paid", walletCredited: true }), "already");
assert.strictEqual(creditDecision({ rewardStatus: "rejected" }), "rejected");
assert.strictEqual(creditDecision({ rewardStatus: "paid" }), "already");

assert.strictEqual(areaMatches({ subDistrictId: "shumali" }, shomali), true);
assert.strictEqual(areaMatches({ subDistrictId: "shumali" }, qasim), false);
assert.strictEqual(areaMatches({ subDistrictId: "madhatiyah" }, shomali), false);
assert.strictEqual(areaMatches({ districtId: "hashimiya" }, qasim), true);
assert.strictEqual(areaMatches({}, shomali), true);

console.log("competition logic ok");
