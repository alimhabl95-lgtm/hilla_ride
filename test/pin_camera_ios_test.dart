import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/places_sync_plan.dart';
import 'package:hilla_ride/core/utils/pin_camera_ios.dart';

void main() {
  const saidaLat = 32.323333080134;
  const saidaLng = 44.91332687348492;

  test('zooming keeps the selected coordinate when the iOS camera drifts', () {
    final decision = decideIosPinCamera(
      ignoringProgrammatic: false,
      restoreIdle: false,
      selectedLat: saidaLat,
      selectedLng: saidaLng,
      cameraLat: 32.330000,
      cameraLng: 44.920000,
      committedZoom: 12,
      zoomAfter: 17,
    );
    expect(decision.keepSelected, isTrue);
    expect(decision.adoptZoom, isFalse);
    expect(decision.latitude, saidaLat);
    expect(decision.longitude, saidaLng);
  });

  test('the restore idle does not adopt the drifted camera target', () {
    final decision = decideIosPinCamera(
      ignoringProgrammatic: false,
      restoreIdle: true,
      selectedLat: saidaLat,
      selectedLng: saidaLng,
      cameraLat: 32.330000,
      cameraLng: 44.920000,
      committedZoom: 12,
      zoomAfter: 17,
    );
    expect(decision.keepSelected, isTrue);
    expect(decision.adoptZoom, isTrue);
    expect(decision.latitude, saidaLat);
    expect(decision.longitude, saidaLng);
  });

  test('a pan at the same zoom uses the new camera center', () {
    final decision = decideIosPinCamera(
      ignoringProgrammatic: false,
      restoreIdle: false,
      selectedLat: saidaLat,
      selectedLng: saidaLng,
      cameraLat: 32.324100,
      cameraLng: 44.914100,
      committedZoom: 16,
      zoomAfter: 16,
    );
    expect(decision.keepSelected, isFalse);
    expect(decision.latitude, 32.324100);
    expect(decision.longitude, 44.914100);
  });

  test('iOS downloads the full published catalog until that version is stored', () {
    expect(
      iosNeedsFullPlaceSync(
        localVersion: 10,
        remoteVersion: 11,
        completedFullVersion: 10,
      ),
      isTrue,
    );
    expect(
      iosNeedsFullPlaceSync(
        localVersion: 11,
        remoteVersion: 11,
        completedFullVersion: null,
      ),
      isTrue,
    );
    expect(
      iosNeedsFullPlaceSync(
        localVersion: 11,
        remoteVersion: 11,
        completedFullVersion: 11,
      ),
      isFalse,
    );
  });
}
