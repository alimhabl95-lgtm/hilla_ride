import 'package:hilla_ride/core/constants/map_presence_config.dart';

/// Which live GPS fixes are written while the driver is online.
///
/// iOS must keep a continuous location session or the system suspends the
/// app when the screen locks, and the 75-second heartbeat stops with it.
/// Those extra fixes are not published. A stationary driver is still written
/// only by the 90-second refresh, using a measurement from the device.
class DriverPresencePublish {
  static const freshMeasurementMaxAge = Duration(seconds: 15);

  static bool shouldWriteFix({
    required bool highFrequencyStream,
    required bool tripMapAttached,
    required double movedMeters,
    required Duration sinceLastWrite,
    required double speedMps,
    required bool hasPreviousFix,
  }) {
    if (!highFrequencyStream || !hasPreviousFix) return true;
    final moveThreshold = tripMapAttached
        ? MapPresenceConfig.tripMapFixMeters
        : MapPresenceConfig.locationPublishMinMoveMeters;
    if (movedMeters >= moveThreshold) return true;
    final moving = speedMps.isFinite && speedMps >= 1;
    return moving &&
        sinceLastWrite >= MapPresenceConfig.locationPublishMinInterval;
  }

  /// A coordinate measured by the device moments ago. Older coordinates are
  /// left untouched so a locked phone cannot refresh a stale point.
  static bool isFreshMeasurement(DateTime measuredAt, DateTime now) {
    final age = now.difference(measuredAt);
    return !age.isNegative && age <= freshMeasurementMaxAge;
  }
}
