import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/features/driver/driver_ride_reminder_logic.dart';

void main() {
  const logic = DriverRideReminderLogic(
    nearMeters: 200,
    awayMeters: 200,
    sustainedNearSamples: 2,
    maxAccuracyMeters: 80,
    maxLocationAge: Duration(seconds: 45),
  );

  final now = DateTime(2026, 12, 13, 12);

  test('stale or inaccurate GPS does not remind', () {
    final stale = logic.evaluate(
      state: const DriverRideReminderState(),
      now: now,
      distanceToPickupMeters: 50,
      locationAt: now.subtract(const Duration(minutes: 2)),
      accuracyMeters: 20,
      arrivedPressed: false,
      rideStarted: false,
    );
    expect(stale.kind, isNull);

    final inaccurate = logic.evaluate(
      state: const DriverRideReminderState(),
      now: now,
      distanceToPickupMeters: 50,
      locationAt: now,
      accuracyMeters: 120,
      arrivedPressed: false,
      rideStarted: false,
    );
    expect(inaccurate.kind, isNull);
  });

  test('arrival reminder needs sustained near samples once', () {
    final first = logic.evaluate(
      state: const DriverRideReminderState(),
      now: now,
      distanceToPickupMeters: 80,
      locationAt: now,
      accuracyMeters: 25,
      arrivedPressed: false,
      rideStarted: false,
    );
    expect(first.kind, isNull);

    final second = logic.evaluate(
      state: first.next,
      now: now.add(const Duration(seconds: 5)),
      distanceToPickupMeters: 70,
      locationAt: now.add(const Duration(seconds: 5)),
      accuracyMeters: 25,
      arrivedPressed: false,
      rideStarted: false,
    );
    expect(second.kind, DriverRideReminderKind.arrival);

    final third = logic.evaluate(
      state: second.next,
      now: now.add(const Duration(seconds: 10)),
      distanceToPickupMeters: 60,
      locationAt: now.add(const Duration(seconds: 10)),
      accuracyMeters: 25,
      arrivedPressed: false,
      rideStarted: false,
    );
    expect(third.kind, isNull);
  });

  test('start reminder after moving away, and boarding pause suppresses spam', () {
    final afterNear = logic.evaluate(
      state: const DriverRideReminderState(wasNearPickup: true),
      now: now,
      distanceToPickupMeters: 260,
      locationAt: now,
      accuracyMeters: 20,
      arrivedPressed: true,
      rideStarted: false,
    );
    expect(afterNear.kind, DriverRideReminderKind.startRide);

    final boarding = afterNear.next.copyWith(customerStillBoarding: true);
    final suppressed = logic.evaluate(
      state: boarding,
      now: now.add(const Duration(minutes: 3)),
      distanceToPickupMeters: 300,
      locationAt: now.add(const Duration(minutes: 3)),
      accuracyMeters: 20,
      arrivedPressed: true,
      rideStarted: false,
    );
    expect(suppressed.kind, isNull);
  });
}
