const test = require("node:test");
const assert = require("node:assert/strict");
const {
  UNACCEPTED_RIDE_MAX_AGE_MS,
  shouldExpireUnacceptedRide,
  expireRideUpdateFields,
  isNoDriverExpiry,
} = require("../ride_request_expiry");
const { ridePushCopy } = require("../notification_copy");

test("four minutes is the unaccepted ride max age", () => {
  assert.equal(UNACCEPTED_RIDE_MAX_AGE_MS, 4 * 60 * 1000);
});

test("searching and matched rides expire after four minutes", () => {
  const now = 1_000_000;
  const old = { toMillis: () => now - UNACCEPTED_RIDE_MAX_AGE_MS };
  assert.equal(
    shouldExpireUnacceptedRide({ status: "searching", createdAt: old }, now),
    true,
  );
  assert.equal(
    shouldExpireUnacceptedRide({ status: "matched", createdAt: old }, now),
    true,
  );
});

test("accepted and later rides never expire as unaccepted requests", () => {
  const now = 1_000_000;
  const old = { toMillis: () => now - UNACCEPTED_RIDE_MAX_AGE_MS * 2 };
  for (const status of [
    "accepted",
    "inProgress",
    "awaitingCashPayment",
    "completed",
    "cancelled",
  ]) {
    assert.equal(
      shouldExpireUnacceptedRide({ status, createdAt: old }, now),
      false,
      status,
    );
  }
});

test("a redistributed ride restarts the four-minute window", () => {
  const now = Date.now();
  const old = new Date(now - 10 * 60 * 1000);
  const recent = new Date(now - 60 * 1000);
  assert.equal(
    shouldExpireUnacceptedRide(
      { status: "searching", createdAt: old, searchRestartedAt: recent },
      now,
    ),
    false,
  );
});

test("fresh searching rides are not expired", () => {
  const now = 1_000_000;
  const recent = { toMillis: () => now - 60 * 1000 };
  assert.equal(
    shouldExpireUnacceptedRide({ status: "searching", createdAt: recent }, now),
    false,
  );
});

test("expire update uses cancelled status without penalty role counters", () => {
  const fields = expireRideUpdateFields({
    serverTimestamp: () => "ts",
  });
  assert.equal(fields.status, "cancelled");
  assert.equal(fields.cancelledBy, "system");
  assert.equal(fields.cancelReason, "no_driver_available");
  assert.deepEqual(fields.offeredDriverIds, []);
  assert.equal("cancelledRidesCount" in fields, false);
});

test("no-driver expiry is detected for notifications", () => {
  assert.equal(
    isNoDriverExpiry({
      cancelReason: "no_driver_available",
      cancelledBy: "system",
    }),
    true,
  );
  assert.equal(isNoDriverExpiry({ cancelledBy: "customer" }), false);
});

test("no-driver push copy follows the customer locale", () => {
  const ar = ridePushCopy("ar", "customer_no_driver");
  const en = ridePushCopy("en", "customer_no_driver");
    assert.match(ar.body, /يرجى المحاولة مرة أخرى/);
  assert.match(en.body, /try again/i);
  assert.notEqual(ar.title, en.title);
});
