import 'dart:math' as math;

/// iOS Google Maps keeps the fingers still and moves the camera target during
/// a pinch. The selected place stays where it is. The camera is not moved
/// back, because that jump is what made the pin look unstable.
class IosPinFrame {
  const IosPinFrame({
    required this.latitude,
    required this.longitude,
    required this.offsetX,
    required this.offsetY,
  });

  final double latitude;
  final double longitude;

  /// Pin-tip offset from the map center, in logical pixels.
  final double offsetX;
  final double offsetY;
}

const iosPinZoomEpsilon = 0.02;

const _tileSize = 256.0;

double _world(double zoom) => _tileSize * math.pow(2, zoom).toDouble();

double _lngToX(double lng) => (lng + 180) / 360;

double _latToY(double lat) {
  final sine = math.sin(lat * math.pi / 180).clamp(-0.9999, 0.9999);
  return 0.5 - math.log((1 + sine) / (1 - sine)) / (4 * math.pi);
}

double _xToLng(double x) => x * 360 - 180;

double _yToLat(double y) {
  final mercator = math.pi * (1 - 2 * y);
  final sine = (math.exp(mercator) - math.exp(-mercator)) / 2;
  return math.atan(sine) * 180 / math.pi;
}

/// Where the selected place sits on screen relative to the camera center.
({double dx, double dy}) pinOffsetFromCamera({
  required double cameraLat,
  required double cameraLng,
  required double zoom,
  required double pointLat,
  required double pointLng,
}) {
  final world = _world(zoom);
  return (
    dx: (_lngToX(pointLng) - _lngToX(cameraLng)) * world,
    dy: (_latToY(pointLat) - _latToY(cameraLat)) * world,
  );
}

/// Geographic point under a pin that stays at a fixed screen offset.
({double latitude, double longitude}) pointUnderPin({
  required double cameraLat,
  required double cameraLng,
  required double zoom,
  required double offsetX,
  required double offsetY,
}) {
  final world = _world(zoom);
  return (
    latitude: _yToLat(_latToY(cameraLat) + offsetY / world),
    longitude: _xToLng(_lngToX(cameraLng) + offsetX / world),
  );
}

/// [keepCoordinate] is true while zooming and during a search or GPS move.
/// A pan keeps the pin's screen offset and adopts the place now under the tip.
IosPinFrame iosPinFrame({
  required bool keepCoordinate,
  required double anchorLat,
  required double anchorLng,
  required double anchorOffsetX,
  required double anchorOffsetY,
  required double cameraLat,
  required double cameraLng,
  required double zoom,
}) {
  if (keepCoordinate) {
    final offset = pinOffsetFromCamera(
      cameraLat: cameraLat,
      cameraLng: cameraLng,
      zoom: zoom,
      pointLat: anchorLat,
      pointLng: anchorLng,
    );
    return IosPinFrame(
      latitude: anchorLat,
      longitude: anchorLng,
      offsetX: offset.dx,
      offsetY: offset.dy,
    );
  }
  final point = pointUnderPin(
    cameraLat: cameraLat,
    cameraLng: cameraLng,
    zoom: zoom,
    offsetX: anchorOffsetX,
    offsetY: anchorOffsetY,
  );
  return IosPinFrame(
    latitude: point.latitude,
    longitude: point.longitude,
    offsetX: anchorOffsetX,
    offsetY: anchorOffsetY,
  );
}
