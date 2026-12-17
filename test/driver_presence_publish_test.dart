import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/driver_presence_publish.dart';

void main() {
  test('a filtered stream still publishes every fix', () {
    expect(
      DriverPresencePublish.shouldWriteFix(
        highFrequencyStream: false,
        tripMapAttached: false,
        movedMeters: 1,
        sinceLastWrite: const Duration(seconds: 1),
        speedMps: 0,
        hasPreviousFix: true,
      ),
      isTrue,
    );
  });

  test('a stationary high-frequency fix waits for the 90-second refresh', () {
    expect(
      DriverPresencePublish.shouldWriteFix(
        highFrequencyStream: true,
        tripMapAttached: false,
        movedMeters: 4,
        sinceLastWrite: const Duration(seconds: 30),
        speedMps: 0,
        hasPreviousFix: true,
      ),
      isFalse,
    );
  });

  test('moving fixes stay at 10 metres or 3 seconds', () {
    expect(
      DriverPresencePublish.shouldWriteFix(
        highFrequencyStream: true,
        tripMapAttached: false,
        movedMeters: 10,
        sinceLastWrite: const Duration(seconds: 1),
        speedMps: 0,
        hasPreviousFix: true,
      ),
      isTrue,
    );
    expect(
      DriverPresencePublish.shouldWriteFix(
        highFrequencyStream: true,
        tripMapAttached: false,
        movedMeters: 2,
        sinceLastWrite: const Duration(seconds: 3),
        speedMps: 2,
        hasPreviousFix: true,
      ),
      isTrue,
    );
    expect(
      DriverPresencePublish.shouldWriteFix(
        highFrequencyStream: true,
        tripMapAttached: false,
        movedMeters: 2,
        sinceLastWrite: const Duration(seconds: 2),
        speedMps: 2,
        hasPreviousFix: true,
      ),
      isFalse,
    );
  });

  test('only a measurement from the last 15 seconds can be reused', () {
    final now = DateTime.utc(2026, 12, 17, 13);
    expect(
      DriverPresencePublish.isFreshMeasurement(
        now.subtract(const Duration(seconds: 5)),
        now,
      ),
      isTrue,
    );
    expect(
      DriverPresencePublish.isFreshMeasurement(
        now.subtract(const Duration(seconds: 16)),
        now,
      ),
      isFalse,
    );
    expect(
      DriverPresencePublish.isFreshMeasurement(
        now.add(const Duration(seconds: 5)),
        now,
      ),
      isFalse,
    );
  });
}
