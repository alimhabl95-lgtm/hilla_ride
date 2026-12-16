const test = require("node:test");
const assert = require("node:assert/strict");
const {
  applyDriverAction,
  applyDriverActions,
  resolveCustomerCancel,
} = require("../ride_offline_sync");

test("offline arrival start and complete catch up from accepted in order", () => {
  const result = applyDriverActions(
    { status: "accepted", driverId: "d1" },
    ["arrived", "start", "complete"],
  );
  assert.equal(result.ok, true);
  assert.deepEqual(result.applied, ["arrived", "start", "complete"]);
  assert.equal(result.ride.status, "awaitingCashPayment");
  assert.equal(!!result.ride.driverArrivedAtPickupAt, true);
  assert.equal(!!result.ride.startedAt, true);
  assert.equal(!!result.ride.endedAt, true);
});

test("replayed driver actions are noops and do not change a completed ride", () => {
  const first = applyDriverAction(
    { status: "awaitingCashPayment", earningsApplied: false },
    "complete",
  );
  assert.equal(first.ok, true);
  assert.equal(first.noop, true);

  const cash = applyDriverAction(first.ride, "cash");
  assert.equal(cash.ok, true);
  assert.equal(cash.ride.status, "completed");
  assert.equal(cash.ride.earningsApplied, true);

  const again = applyDriverAction(cash.ride, "cash");
  assert.equal(again.ok, true);
  assert.equal(again.noop, true);
  assert.equal(again.ride.earningsApplied, true);
});

test("a cancelled ride without a completion report rejects driver catch-up", () => {
  const result = applyDriverAction(
    { status: "cancelled", driverId: "d1" },
    "complete",
  );
  assert.equal(result.ok, false);
  assert.equal(result.code, "ride_cancelled");
});

test("customer-reported completion lets the driver finish cash without cancelling", () => {
  const plan = resolveCustomerCancel(
    { status: "accepted", driverId: "d1" },
    { tripCompleted: true },
  );
  assert.equal(plan.action, "report_completed");

  const result = applyDriverActions(
    {
      status: "cancelled",
      customerReportedTripCompleted: true,
      driverId: "d1",
    },
    ["arrived", "start", "complete", "cash"],
  );
  assert.equal(result.ok, true);
  assert.equal(result.ride.status, "completed");
  assert.equal(result.ride.earningsApplied, true);
});

test("in-progress customer cancel stays blocked unless they report completion", () => {
  assert.equal(
    resolveCustomerCancel({ status: "inProgress" }, { tripCompleted: false })
      .action,
    "blocked",
  );
  assert.equal(
    resolveCustomerCancel({ status: "inProgress" }, { tripCompleted: true })
      .action,
    "report_completed",
  );
  assert.equal(
    resolveCustomerCancel({ status: "searching" }, { tripCompleted: false })
      .action,
    "cancel",
  );
  assert.equal(
    resolveCustomerCancel({ status: "completed" }).action,
    "noop",
  );
});
