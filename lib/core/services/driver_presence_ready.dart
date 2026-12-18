import 'package:hilla_ride/core/services/driver_presence_publish.dart';

/// Checks that must pass before a driver is marked online.
class DriverPresenceReady {
  static const blockedPermissions = {
    'denied',
    'deniedForever',
    'unableToDetermine',
  };

  static String? blockReason({
    required bool locationServiceEnabled,
    required String permission,
    required bool backgroundRequired,
    required bool backgroundGranted,
    DateTime? measuredAt,
    DateTime? now,
  }) {
    if (!locationServiceEnabled) return 'location_disabled';
    if (blockedPermissions.contains(permission) || permission == 'denied') {
      return 'location_permission_denied';
    }
    if (permission != 'always' && permission != 'whileInUse') {
      return 'location_permission_denied';
    }
    if (backgroundRequired && !backgroundGranted) {
      return 'location_permission_denied';
    }
    if (measuredAt == null) return 'location_unavailable';
    final moment = now ?? DateTime.now();
    if (!DriverPresencePublish.isFreshMeasurement(measuredAt, moment)) {
      return 'location_unavailable';
    }
    return null;
  }
}
