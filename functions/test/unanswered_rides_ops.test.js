/**
 * Ops classification for unanswered rides — no production calls.
 */
const test = require("node:test");
const assert = require("node:assert/strict");

function classifyUnansweredRide(ride) {
  const offered = (ride.offeredDriverIds || []).map(String);
  const notified = (ride.notifiedDriverIds || []).map(String);
  const rejected = (ride.rejectedDriverIds || []).map(String);
  const status = String(ride.status || "");
  const cancelReason = String(ride.cancelReason || "");

  if (offered.length === 0) {
    return { code: "no_offer", meaning: "Matching never offered a driver" };
  }
  const missingPush = offered.filter((id) => !notified.includes(id));
  if (missingPush.length > 0) {
    return {
      code: "notification_failure",
      meaning: "Offer listed but FCM claim/notify missing",
      missingPush,
    };
  }
  if (rejected.length > 0 && !ride.driverId) {
    return {
      code: "driver_rejected",
      meaning: "Drivers were notified and rejected",
      rejected,
    };
  }
  if (status === "cancelled" && cancelReason === "no_driver_available") {
    return {
      code: "driver_inactivity_or_timeout",
      meaning: "Notified drivers did not accept before expiry",
    };
  }
  if (status === "matched" || status === "searching") {
    return {
      code: "awaiting_accept",
      meaning: "Still open — check inactivity vs late accept",
    };
  }
  return { code: "other", meaning: "Review ride document manually" };
}

test("missing notifiedDriverIds marks notification failure", () => {
  const result = classifyUnansweredRide({
    offeredDriverIds: ["d1", "d2"],
    notifiedDriverIds: ["d1"],
    status: "matched",
  });
  assert.equal(result.code, "notification_failure");
  assert.deepEqual(result.missingPush, ["d2"]);
});

test("all notified then expiry marks inactivity/timeout", () => {
  const result = classifyUnansweredRide({
    offeredDriverIds: ["d1"],
    notifiedDriverIds: ["d1"],
    status: "cancelled",
    cancelReason: "no_driver_available",
  });
  assert.equal(result.code, "driver_inactivity_or_timeout");
});

test("reject path is distinct from push failure", () => {
  const result = classifyUnansweredRide({
    offeredDriverIds: ["d1"],
    notifiedDriverIds: ["d1"],
    rejectedDriverIds: ["d1"],
    status: "searching",
  });
  assert.equal(result.code, "driver_rejected");
});

module.exports = { classifyUnansweredRide };
