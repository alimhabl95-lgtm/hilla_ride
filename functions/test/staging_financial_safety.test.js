const test = require("node:test");
const assert = require("node:assert/strict");
const {
  applyDriverAction,
  applyDriverActions,
  resolveCustomerCancel,
} = require("../ride_offline_sync");
const {
  discountForFare,
  customerPays,
  settlement,
  reserveAllowance,
} = require("../promotional_campaigns");

test("cash replay does not apply commission or rewards twice", () => {
  const first = applyDriverAction(
    { status: "awaitingCashPayment", fareAmountIqd: 7500 },
    "cash",
  );
  assert.equal(first.ok, true);
  assert.equal(first.ride.earningsApplied, true);
  const replay = applyDriverAction(first.ride, "cash");
  assert.equal(replay.ok, true);
  assert.equal(replay.noop, true);
  assert.equal(replay.ride.earningsApplied, true);
});

test("customer completion report allows one later cash settlement", () => {
  assert.equal(
    resolveCustomerCancel({ status: "accepted" }, { tripCompleted: true }).action,
    "report_completed",
  );
  const result = applyDriverActions(
    {
      status: "cancelled",
      customerReportedTripCompleted: true,
      fareAmountIqd: 7500,
    },
    ["complete", "cash"],
  );
  assert.equal(result.ok, true);
  assert.equal(result.ride.status, "completed");
  assert.equal(result.ride.earningsApplied, true);
  const again = applyDriverAction(result.ride, "cash");
  assert.equal(again.noop, true);
});

test("campaign subsidy never pays the driver more than the original fare", () => {
  const original = 7500;
  const campaign = { maxDiscountIqd: 2000, discountType: "fixed" };
  const discount = discountForFare(original, campaign);
  assert.equal(discount, 2000);
  assert.equal(customerPays(original, discount), 5500);
  const money = settlement(original, discount, 10);
  assert.equal(money.netEarningsIqd, original - Math.round(original * 0.1));
  assert.ok(money.netEarningsIqd <= original);
});

test("a campaign over the remaining budget is refused", () => {
  const result = reserveAllowance(
    {
      rideLimit: 100,
      budgetIqd: 200000,
      reservedRides: 0,
      completedRides: 0,
      reservedBudgetIqd: 199000,
      spentBudgetIqd: 0,
    },
    2000,
  );
  assert.equal(result.accepted, false);
  assert.equal(result.reason, "budget_exhausted");
});
