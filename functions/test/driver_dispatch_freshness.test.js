/**
 * Dispatch GPS freshness gate — Build 211 stationary drivers.
 * Temporary trial: 60-minute window (was 20).
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const {
  DRIVER_DISPATCH_LOCATION_MAX_AGE_MS,
  isDriverGpsFreshForDispatch,
} = require("../driver_dispatch_freshness");

test("dispatch freshness window is 60 minutes (temporary trial)", () => {
  assert.equal(DRIVER_DISPATCH_LOCATION_MAX_AGE_MS, 60 * 60 * 1000);
});

test("missing locationUpdatedAt is not fresh", () => {
  assert.equal(isDriverGpsFreshForDispatch(null, Date.now()), false);
  assert.equal(isDriverGpsFreshForDispatch(undefined, Date.now()), false);
});

test("location within 3 minutes remains fresh", () => {
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const at = { toMillis: () => now - 2 * 60 * 1000 };
  assert.equal(isDriverGpsFreshForDispatch(at, now), true);
});

test("location at 19 minutes remains fresh under the 60-minute gate", () => {
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const at = { toMillis: () => now - 19 * 60 * 1000 };
  assert.equal(isDriverGpsFreshForDispatch(at, now), true);
});

test("location at 40 minutes remains fresh under the 60-minute gate", () => {
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const at = { toMillis: () => now - 40 * 60 * 1000 };
  assert.equal(isDriverGpsFreshForDispatch(at, now), true);
});

test("location at 59 minutes remains fresh under the 60-minute gate", () => {
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const at = { toMillis: () => now - 59 * 60 * 1000 };
  assert.equal(isDriverGpsFreshForDispatch(at, now), true);
});

test("location at exactly 60 minutes remains fresh", () => {
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const at = { toMillis: () => now - 60 * 60 * 1000 };
  assert.equal(isDriverGpsFreshForDispatch(at, now), true);
});

test("location older than 60 minutes is stale for dispatch", () => {
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const at = { toMillis: () => now - 60 * 60 * 1000 - 1 };
  assert.equal(isDriverGpsFreshForDispatch(at, now), false);
});

test("legacy driver without presence stays eligible on 40-minute GPS", () => {
  const { isDriverDispatchEligible } = require("../driver_dispatch_freshness");
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const at = { toMillis: () => now - 40 * 60 * 1000 };
  assert.equal(
    isDriverDispatchEligible({ locationUpdatedAt: at, presenceVersion: 0 }, now),
    true,
  );
});

test("suspended heartbeat does not exclude a presence client inside the GPS window", () => {
  const {
    isDriverDispatchEligible,
    isPresenceHeartbeatCurrent,
  } = require("../driver_dispatch_freshness");
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const parked = { toMillis: () => now - 45 * 60 * 1000 };
  const driver = {
    locationUpdatedAt: parked,
    lastSeenAt: parked,
    presenceVersion: 2,
    isOnline: true,
  };
  assert.equal(isPresenceHeartbeatCurrent(driver, now), false);
  assert.equal(isDriverDispatchEligible(driver, now), true);
});

test("presence client with fresh GPS and a missing heartbeat stays eligible", () => {
  const { isDriverDispatchEligible } = require("../driver_dispatch_freshness");
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const gps = { toMillis: () => now - 8 * 60 * 1000 };
  assert.equal(
    isDriverDispatchEligible(
      { locationUpdatedAt: gps, presenceVersion: 2 },
      now,
    ),
    true,
  );
});

test("enforced cancellation restriction blocks dispatch", () => {
  const { isDriverDispatchEligible } = require("../driver_dispatch_freshness");
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const gps = { toMillis: () => now - 60 * 1000 };
  assert.equal(
    isDriverDispatchEligible(
      {
        locationUpdatedAt: gps,
        cancellationRestrictionEnforced: true,
        cancellationRestrictedUntil: { toMillis: () => now + 60 * 60 * 1000 },
      },
      now,
    ),
    false,
  );
});

test("former 20-minute cutoff would have rejected 40-minute GPS; 60-minute gate keeps it", () => {
  const now = Date.UTC(2026, 11, 16, 10, 0, 0);
  const at = { toMillis: () => now - 40 * 60 * 1000 };
  const oldTwentyMin = 20 * 60 * 1000;
  const age = now - at.toMillis();
  assert.equal(age > oldTwentyMin, true);
  assert.equal(isDriverGpsFreshForDispatch(at, now), true);
});
