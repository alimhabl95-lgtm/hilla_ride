/// Zooming must not replace the coordinate the customer already selected.
class PinCameraDecision {
  const PinCameraDecision({
    required this.keepSelected,
    required this.latitude,
    required this.longitude,
  });

  final bool keepSelected;
  final double latitude;
  final double longitude;
}

PinCameraDecision decidePinCamera({
  required double selectedLat,
  required double selectedLng,
  required double cameraLat,
  required double cameraLng,
  required double zoomBefore,
  required double zoomAfter,
}) {
  if ((zoomAfter - zoomBefore).abs() > 0.05) {
    return PinCameraDecision(
      keepSelected: true,
      latitude: selectedLat,
      longitude: selectedLng,
    );
  }
  return PinCameraDecision(
    keepSelected: false,
    latitude: cameraLat,
    longitude: cameraLng,
  );
}
