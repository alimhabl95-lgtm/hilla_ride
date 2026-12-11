/// iOS Google Maps moves the camera target toward the fingers during a pinch.
/// The selected coordinate stays put. A later idle from the restore must not
/// be treated as a pan.
class IosPinCameraDecision {
  const IosPinCameraDecision({
    required this.keepSelected,
    required this.latitude,
    required this.longitude,
    required this.adoptZoom,
  });

  final bool keepSelected;
  final double latitude;
  final double longitude;

  /// True when this idle is the restore (or a search/GPS move) and the new
  /// zoom should be remembered without changing the coordinate.
  final bool adoptZoom;
}

const iosPinZoomEpsilon = 0.02;

IosPinCameraDecision decideIosPinCamera({
  required bool ignoringProgrammatic,
  required bool restoreIdle,
  required double selectedLat,
  required double selectedLng,
  required double cameraLat,
  required double cameraLng,
  required double committedZoom,
  required double zoomAfter,
}) {
  if (ignoringProgrammatic || restoreIdle) {
    return IosPinCameraDecision(
      keepSelected: true,
      latitude: selectedLat,
      longitude: selectedLng,
      adoptZoom: true,
    );
  }
  if ((zoomAfter - committedZoom).abs() > iosPinZoomEpsilon) {
    return IosPinCameraDecision(
      keepSelected: true,
      latitude: selectedLat,
      longitude: selectedLng,
      adoptZoom: false,
    );
  }
  return IosPinCameraDecision(
    keepSelected: false,
    latitude: cameraLat,
    longitude: cameraLng,
    adoptZoom: true,
  );
}
