const test = require("node:test");
const assert = require("node:assert/strict");
const { feedbackEvent } = require("../ride_feedback");

test("a completed ride asks the customer once", () => {
  const event = feedbackEvent(
    { status: "inProgress" },
    { status: "completed", customerId: "customer-1" },
  );
  assert.equal(event.kind, "post_ride");
  assert.equal(event.userId, "customer-1");
});

test("an explicit customer cancellation asks why", () => {
  const event = feedbackEvent(
    { status: "matched" },
    { status: "cancelled", cancelledBy: "customer", customerId: "customer-1" },
  );
  assert.equal(event.kind, "customer_cancel");
});

test("a system expiry is not a customer cancellation", () => {
  assert.equal(
    feedbackEvent(
      { status: "searching" },
      {
        status: "cancelled",
        cancelledBy: "system",
        cancelReason: "no_driver_available",
        customerId: "customer-1",
      },
    ),
    null,
  );
  assert.equal(
    feedbackEvent({ status: "matched" }, { status: "expired", customerId: "customer-1" }),
    null,
  );
});

test("a driver rejection asks the driver, not the customer", () => {
  const event = feedbackEvent(
    { status: "matched", rejectedDriverIds: [] },
    { status: "searching", rejectedDriverIds: ["driver-9"] },
  );
  assert.equal(event.kind, "driver_reject");
  assert.equal(event.userId, "driver-9");
  assert.equal(event.role, "driver");
});
