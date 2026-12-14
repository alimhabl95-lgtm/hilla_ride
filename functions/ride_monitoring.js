/**
 * Straight-line ride monitoring helpers for accept/cancel snapshots.
 * Does not call Google Maps / Places / Directions.
 */

function asNumber(value) {
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function haversineMeters(lat1, lng1, lat2, lng2) {
  const a = asNumber(lat1);
  const b = asNumber(lng1);
  const c = asNumber(lat2);
  const d = asNumber(lng2);
  if (a == null || b == null || c == null || d == null) return null;
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(c - a);
  const dLng = toRad(d - b);
  const sinLat = Math.sin(dLat / 2);
  const sinLng = Math.sin(dLng / 2);
  const h =
    sinLat * sinLat +
    Math.cos(toRad(a)) * Math.cos(toRad(c)) * sinLng * sinLng;
  return Math.round(6371000 * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h)));
}

function millisOf(value) {
  if (value == null) return null;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (typeof value._seconds === "number") return value._seconds * 1000;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function driverLocationSnapshot(driver, nowMs = Date.now()) {
  const lat = asNumber(driver && driver.latitude);
  const lng = asNumber(driver && driver.longitude);
  if (lat == null || lng == null) return null;
  const accuracyM = asNumber(driver && (driver.accuracyM || driver.locationAccuracyM));
  const locationUpdatedAtMs = millisOf(driver && driver.locationUpdatedAt);
  const ageMs =
    locationUpdatedAtMs == null ? null : Math.max(0, nowMs - locationUpdatedAtMs);
  return {
    driverLat: lat,
    driverLng: lng,
    ...(accuracyM == null ? {} : { accuracyM }),
    ...(locationUpdatedAtMs == null ? {} : { locationUpdatedAtMs }),
    ...(ageMs == null ? {} : { locationAgeMs: ageMs }),
    capturedAtMs: nowMs,
    distanceKind: "straight_line",
  };
}

function normalizeCustomerGpsAccuracyMeters(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) return 150;
  return Math.min(1000, Math.max(30, Math.round(n)));
}

function withPickupDestinationDistances(snapshot, ride, accuracyTrustMeters = 150) {
  if (!snapshot) return null;
  const pickupM = haversineMeters(
    snapshot.driverLat,
    snapshot.driverLng,
    ride.pickupLat,
    ride.pickupLng,
  );
  const destinationM = haversineMeters(
    snapshot.driverLat,
    snapshot.driverLng,
    ride.destinationLat,
    ride.destinationLng,
  );
  const customerLat = asNumber(ride.customerLat);
  const customerLng = asNumber(ride.customerLng);
  const customerAccuracyM = asNumber(ride.customerAccuracyM);
  const trust = normalizeCustomerGpsAccuracyMeters(accuracyTrustMeters);
  const customerReliable =
    customerLat != null &&
    customerLng != null &&
    (customerAccuracyM == null || customerAccuracyM <= trust);
  const customerM = customerReliable
    ? haversineMeters(
        snapshot.driverLat,
        snapshot.driverLng,
        customerLat,
        customerLng,
      )
    : null;
  return {
    ...snapshot,
    ...(pickupM == null ? {} : { distanceToPickupM: pickupM }),
    ...(destinationM == null ? {} : { distanceToDestinationM: destinationM }),
    ...(customerM == null ? {} : { distanceToCustomerM: customerM }),
  };
}

function acceptanceMonitoringFields(
  driver,
  ride,
  nowMs = Date.now(),
  accuracyTrustMeters = 150,
) {
  const snap = withPickupDestinationDistances(
    driverLocationSnapshot(driver, nowMs),
    ride,
    accuracyTrustMeters,
  );
  if (!snap) return {};
  return {
    acceptanceDriverLat: snap.driverLat,
    acceptanceDriverLng: snap.driverLng,
    ...(snap.accuracyM == null ? {} : { acceptanceGpsAccuracyM: snap.accuracyM }),
    ...(snap.locationUpdatedAtMs == null
      ? {}
      : { acceptanceGpsAtMs: snap.locationUpdatedAtMs }),
    ...(snap.distanceToPickupM == null
      ? {}
      : { acceptanceDistanceToPickupM: snap.distanceToPickupM }),
    acceptanceDistanceKind: "straight_line",
  };
}

function cancellationMonitoringFields(
  driver,
  ride,
  previousStatus,
  nowMs = Date.now(),
  accuracyTrustMeters = 150,
) {
  const snap = withPickupDestinationDistances(
    driverLocationSnapshot(driver, nowMs),
    ride,
    accuracyTrustMeters,
  );
  const nearDestinationReview =
    String(previousStatus || "") === "accepted" &&
    snap &&
    typeof snap.distanceToDestinationM === "number" &&
    snap.distanceToDestinationM <= 250 &&
    (snap.distanceToPickupM == null || snap.distanceToPickupM > 150);
  return {
    statusBeforeCancel: String(previousStatus || ""),
    ...(snap
      ? {
          cancelDriverLat: snap.driverLat,
          cancelDriverLng: snap.driverLng,
          ...(snap.accuracyM == null ? {} : { cancelGpsAccuracyM: snap.accuracyM }),
          ...(snap.locationUpdatedAtMs == null
            ? {}
            : { cancelGpsAtMs: snap.locationUpdatedAtMs }),
          ...(snap.distanceToPickupM == null
            ? {}
            : { cancelDistanceToPickupM: snap.distanceToPickupM }),
          ...(snap.distanceToDestinationM == null
            ? {}
            : { cancelDistanceToDestinationM: snap.distanceToDestinationM }),
          ...(snap.distanceToCustomerM == null
            ? {}
            : { cancelDistanceToCustomerM: snap.distanceToCustomerM }),
          cancelDistanceKind: "straight_line",
        }
      : {}),
    ...(nearDestinationReview ? { cancelNearDestinationReview: true } : {}),
  };
}

function customerBookingLocationFields(data) {
  const lat = asNumber(data && data.customerLat);
  const lng = asNumber(data && data.customerLng);
  if (lat == null || lng == null) return {};
  const accuracyM = asNumber(data && data.customerAccuracyM);
  const at = asNumber(data && data.customerLocationAt);
  return {
    customerLat: lat,
    customerLng: lng,
    ...(accuracyM == null ? {} : { customerAccuracyM: accuracyM }),
    ...(at == null ? {} : { customerLocationAt: at }),
  };
}

module.exports = {
  normalizeCustomerGpsAccuracyMeters,
  haversineMeters,
  driverLocationSnapshot,
  withPickupDestinationDistances,
  acceptanceMonitoringFields,
  cancellationMonitoringFields,
  customerBookingLocationFields,
};
