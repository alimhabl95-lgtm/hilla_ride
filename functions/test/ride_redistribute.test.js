const test = require("node:test");
const assert = require("node:assert/strict");
const { planDriverCancel } = require("../ride_redistribute");

test("accepted driver cancel is redistributed and that driver is excluded", () => {
  const plan = planDriverCancel(
    {
      status: "accepted",
      driverId: "d1",
      rejectedDriverIds: ["d0"],
      pickupLabel: "A",
      fareAmountIqd: 1000,
    },
    "d1",
  );
  assert.equal(plan.action, "redistribute");
  assert.deepEqual(plan.rejectedDriverIds.sort(), ["d0", "d1"]);
});

test("started rides are not redistributed", () => {
  assert.equal(
    planDriverCancel({ status: "inProgress", driverId: "d1" }, "d1").action,
    "reject",
  );
  assert.equal(
    planDriverCancel({ status: "awaitingCashPayment", driverId: "d1" }, "d1")
      .action,
    "reject",
  );
});

test("customer cancel stays a final cancel", () => {
  assert.equal(
    planDriverCancel({ status: "accepted", driverId: "d1" }, "customer").action,
    "cancel",
  );
});
