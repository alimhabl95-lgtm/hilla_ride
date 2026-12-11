import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/utils/pin_camera_lock.dart';

void main() {
  test('zooming keeps the selected coordinate when the camera center drifts', () {
    final decision = decidePinCamera(
      selectedLat: 32.323333,
      selectedLng: 44.913327,
      cameraLat: 32.330000,
      cameraLng: 44.920000,
      zoomBefore: 12,
      zoomAfter: 17,
    );
    expect(decision.keepSelected, isTrue);
    expect(decision.latitude, 32.323333);
    expect(decision.longitude, 44.913327);
  });

  test('panning at the same zoom uses the new camera center', () {
    final decision = decidePinCamera(
      selectedLat: 32.323333,
      selectedLng: 44.913327,
      cameraLat: 32.324000,
      cameraLng: 44.914000,
      zoomBefore: 16,
      zoomAfter: 16,
    );
    expect(decision.keepSelected, isFalse);
    expect(decision.latitude, 32.324000);
    expect(decision.longitude, 44.914000);
  });
}
