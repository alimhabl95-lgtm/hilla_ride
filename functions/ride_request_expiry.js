/** Max age of an unaccepted ride request before the backend cancels it. */
const UNACCEPTED_RIDE_MAX_AGE_MS = 4 * 60 * 1000;

const EXPIRE_CANCEL_REASON = "no_driver_available";
const EXPIRE_CANCELLED_BY = "system";

function createdAtMillis(createdAt) {
  if (!createdAt) return 0;
  if (typeof createdAt.toMillis === "function") return createdAt.toMillis();
  if (typeof createdAt._seconds === "number") {
    return createdAt._seconds * 1000 + Math.floor((createdAt._nanoseconds || 0) / 1e6);
  }
  if (typeof createdAt.seconds === "number") {
    return createdAt.seconds * 1000 + Math.floor((createdAt.nanoseconds || 0) / 1e6);
  }
  if (typeof createdAt === "number" && Number.isFinite(createdAt)) return createdAt;
  if (createdAt instanceof Date) return createdAt.getTime();
  return 0;
}

/**
 * Only searching/matched rides with no acceptance may expire.
 * Accepted and later statuses are never eligible.
 */
function shouldExpireUnacceptedRide(ride, nowMs, maxAgeMs = UNACCEPTED_RIDE_MAX_AGE_MS) {
  const status = String((ride && ride.status) || "");
  if (status !== "searching" && status !== "matched") return false;
  if (ride && ride.fareEscalationConsent === true) {
    const deadline = createdAtMillis(ride.fareEscalationDeadlineMs);
    if (deadline > 0) return nowMs >= deadline;
  }
  const restartedMs = createdAtMillis(ride && ride.searchRestartedAt);
  const createdMs = restartedMs || createdAtMillis(ride && ride.createdAt);
  if (!createdMs) return false;
  return nowMs - createdMs >= maxAgeMs;
}

function expireRideUpdateFields(FieldValue) {
  return {
    status: "cancelled",
    cancelledAt: FieldValue.serverTimestamp(),
    cancelledBy: EXPIRE_CANCELLED_BY,
    cancelReason: EXPIRE_CANCEL_REASON,
    offeredDriverIds: [],
    notifyDrivers: false,
    notifyCustomer: false,
  };
}

function isNoDriverExpiry(ride) {
  const reason = String((ride && ride.cancelReason) || "").trim();
  const by = String((ride && ride.cancelledBy) || "").trim().toLowerCase();
  return reason === EXPIRE_CANCEL_REASON || by === EXPIRE_CANCELLED_BY;
}

module.exports = {
  UNACCEPTED_RIDE_MAX_AGE_MS,
  EXPIRE_CANCEL_REASON,
  EXPIRE_CANCELLED_BY,
  createdAtMillis,
  shouldExpireUnacceptedRide,
  expireRideUpdateFields,
  isNoDriverExpiry,
};
