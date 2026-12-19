import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/driver_presence_ready.dart';

void main() {
  final now = DateTime.utc(2026, 12, 18, 13);

  test('online is blocked until location services and permission are ready', () {
    expect(
      DriverPresenceReady.blockReason(
        locationServiceEnabled: false,
        permission: 'always',
        backgroundRequired: true,
        backgroundGranted: true,
        measuredAt: now,
        now: now,
      ),
      'location_disabled',
    );
    expect(
      DriverPresenceReady.blockReason(
        locationServiceEnabled: true,
        permission: 'denied',
        backgroundRequired: true,
        backgroundGranted: false,
        measuredAt: now,
        now: now,
      ),
      'location_permission_denied',
    );
    expect(
      DriverPresenceReady.blockReason(
        locationServiceEnabled: true,
        permission: 'whileInUse',
        backgroundRequired: true,
        backgroundGranted: false,
        measuredAt: now,
        now: now,
      ),
      'location_permission_denied',
    );
  });

  test('an old coordinate cannot make a driver ready to go online', () {
    expect(
      DriverPresenceReady.blockReason(
        locationServiceEnabled: true,
        permission: 'always',
        backgroundRequired: true,
        backgroundGranted: true,
        measuredAt: now.subtract(const Duration(seconds: 16)),
        now: now,
      ),
      'location_unavailable',
    );
    expect(
      DriverPresenceReady.blockReason(
        locationServiceEnabled: true,
        permission: 'always',
        backgroundRequired: true,
        backgroundGranted: true,
        measuredAt: now.subtract(const Duration(seconds: 4)),
        now: now,
      ),
      isNull,
    );
  });

  test('a missing GPS fix cannot mark a driver ready', () {
    expect(
      DriverPresenceReady.blockReason(
        locationServiceEnabled: true,
        permission: 'always',
        backgroundRequired: true,
        backgroundGranted: true,
        measuredAt: null,
        now: now,
      ),
      'location_unavailable',
    );
  });
}
