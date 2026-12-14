const test = require("node:test");
const assert = require("node:assert/strict");
const {
  haversineMeters,
  acceptanceMonitoringFields,
  cancellationMonitoringFields,
  customerBookingLocationFields,
} = require("../ride_monitoring");

test("straight-line distance is positive between distinct points", () => {
  const meters = haversineMeters(32.5, 44.4, 32.51, 44.41);
  assert.ok(meters > 500);
  assert.ok(meters < 5000);
});

test("acceptance snapshot uses driver location at accept time", () => {
  const fields = acceptanceMonitoringFields(
    {
      latitude: 32.5,
      longitude: 44.4,
      accuracyM: 20,
      locationUpdatedAt: { toMillis: () => 1_000 },
    },
    { pickupLat: 32.501, pickupLng: 44.401, destinationLat: 32.52, destinationLng: 44.42 },
    1_100,
  );
  assert.equal(fields.acceptanceDriverLat, 32.5);
  assert.equal(fields.acceptanceDistanceKind, "straight_line");
  assert.ok(fields.acceptanceDistanceToPickupM > 0);
});

test("cancellation near destination without start sets review flag", () => {
  const fields = cancellationMonitoringFields(
    { latitude: 32.52, longitude: 44.42, accuracyM: 15 },
    {
      pickupLat: 32.5,
      pickupLng: 44.4,
      destinationLat: 32.5201,
      destinationLng: 44.4201,
    },
    "accepted",
  );
  assert.equal(fields.statusBeforeCancel, "accepted");
  assert.equal(fields.cancelNearDestinationReview, true);
  assert.ok(fields.cancelDistanceToDestinationM < 250);
});

test("a coarse customer fix is not treated as a precise customer position", () => {
  const ride = {
    pickupLat: 32.5,
    pickupLng: 44.4,
    destinationLat: 32.52,
    destinationLng: 44.42,
    customerLat: 32.51,
    customerLng: 44.41,
    customerAccuracyM: 400,
  };
  const driver = { latitude: 32.5, longitude: 44.4, accuracyM: 10 };
  const strict = cancellationMonitoringFields(driver, ride, "inProgress", Date.now(), 150);
  const wider = cancellationMonitoringFields(driver, ride, "inProgress", Date.now(), 500);
  assert.equal(strict.cancelDistanceToCustomerM, undefined);
  assert.ok(wider.cancelDistanceToCustomerM > 0);
});

test("customer booking location is optional and not invented", () => {
  assert.deepEqual(customerBookingLocationFields({}), {});
  const fields = customerBookingLocationFields({
    customerLat: 32.5,
    customerLng: 44.4,
    customerAccuracyM: 40,
    customerLocationAt: 99,
  });
  assert.equal(fields.customerLat, 32.5);
  assert.equal(fields.customerAccuracyM, 40);
});
