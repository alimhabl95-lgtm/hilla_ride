/**
 * Matching freshness for driver GPS during ride dispatch.
 *
 * Build 211 and any driver without presenceVersion stay on the 60-minute
 * GPS window (current production trial). v1.1.5 clients write
 * presenceVersion 2 plus lastSeenAt. lastSeenAt is for monitoring and
 * reconnect only. It must not be a shorter exclusion than the GPS window:
 * Android and iOS can suspend the process for many minutes while the
 * driver is still parked and online. Coordinates are never inferred.
 */
const { createdAtMillis } = require("./ride_request_expiry");

const DRIVER_DISPATCH_LOCATION_MAX_AGE_MS = 60 * 60 * 1000;
/** Same window as GPS so a suspended heartbeat cannot exclude a parked driver sooner. */
const DRIVER_PRESENCE_LAST_SEEN_MAX_MS = DRIVER_DISPATCH_LOCATION_MAX_AGE_MS;
const DRIVER_PRESENCE_VERSION = 2;

function isDriverGpsFreshForDispatch(
  locationUpdatedAt,
  nowMs = Date.now(),
  maxAgeMs = DRIVER_DISPATCH_LOCATION_MAX_AGE_MS,
) {
  const seenMs = createdAtMillis(locationUpdatedAt);
  if (!seenMs) return false;
  return nowMs - seenMs <= maxAgeMs;
}

function isCancellationRestricted(driver, nowMs) {
  if (!driver || driver.cancellationRestrictionEnforced !== true) return false;
  const until = createdAtMillis(driver.cancellationRestrictedUntil);
  return Boolean(until) && nowMs < until;
}

/**
 * Both generations use the 60-minute GPS window.
 * A presence client whose heartbeat was suspended stays eligible until that
 * GPS window expires. An enforced cancellation restriction still excludes them.
 * Missing lastSeenAt does not exclude anyone.
 */
function isDriverDispatchEligible(driver, nowMs = Date.now()) {
  if (!isDriverGpsFreshForDispatch(driver && driver.locationUpdatedAt, nowMs)) {
    return false;
  }
  if (isCancellationRestricted(driver, nowMs)) return false;
  return true;
}

/** Admin label only. Not used to drop a driver from dispatch. */
function isPresenceHeartbeatCurrent(driver, nowMs = Date.now(), maxAgeMs = 20 * 60 * 1000) {
  const seenMs = createdAtMillis(driver && driver.lastSeenAt);
  if (!seenMs) return false;
  return nowMs - seenMs <= maxAgeMs;
}

module.exports = {
  DRIVER_DISPATCH_LOCATION_MAX_AGE_MS,
  DRIVER_PRESENCE_LAST_SEEN_MAX_MS,
  DRIVER_PRESENCE_VERSION,
  isDriverGpsFreshForDispatch,
  isDriverDispatchEligible,
  isCancellationRestricted,
  isPresenceHeartbeatCurrent,
};
