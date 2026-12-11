import 'dart:math' as math;

/// What the iOS pin picker does when the camera stops.
enum IosPinIdleAction {
  /// The selected coordinate stays exactly as it was.
  keep,

  /// The customer dragged the map; the point under the pin is selected.
  adopt,

  /// The zoom moved the camera center (double tap off-center, or a pan and a
  /// pinch in one movement). The selected coordinate stays and the camera
  /// returns to it, the same rule Android uses.
  restore,
}

class IosPinIdleDecision {
  const IosPinIdleDecision(this.action, this.latitude, this.longitude);

  final IosPinIdleAction action;
  final double latitude;
  final double longitude;
}

const iosPinZoomEpsilon = 0.05;

/// Below this distance the camera center is the selected coordinate, so the
/// stored coordinate is left untouched instead of being replaced by a value
/// that differs only by rounding.
const iosPinSameMeters = 0.5;

double pinDistanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const radius = 6371008.8;
  final p1 = lat1 * math.pi / 180;
  final p2 = lat2 * math.pi / 180;
  final dp = (lat2 - lat1) * math.pi / 180;
  final dl = (lng2 - lng1) * math.pi / 180;
  final a = math.sin(dp / 2) * math.sin(dp / 2) +
      math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
  return 2 * radius * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// With the native center-zoom setting on, a pinch does not move the camera
/// center, so zooming lands in [IosPinIdleAction.keep].
IosPinIdleDecision decideIosPinIdle({
  required double selectedLat,
  required double selectedLng,
  required double targetLat,
  required double targetLng,
  required double zoomAtStart,
  required double zoomAtIdle,
  bool restoring = false,
  bool programmatic = false,
}) {
  final moved = pinDistanceMeters(selectedLat, selectedLng, targetLat, targetLng);
  final keep = IosPinIdleDecision(IosPinIdleAction.keep, selectedLat, selectedLng);
  if (restoring && moved < 1) return keep;
  if (programmatic) {
    if (moved < 5) return keep;
    return IosPinIdleDecision(IosPinIdleAction.adopt, targetLat, targetLng);
  }
  if (moved < iosPinSameMeters) return keep;
  if ((zoomAtIdle - zoomAtStart).abs() > iosPinZoomEpsilon) {
    return IosPinIdleDecision(IosPinIdleAction.restore, selectedLat, selectedLng);
  }
  return IosPinIdleDecision(IosPinIdleAction.adopt, targetLat, targetLng);
}
