import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/places_sync_plan.dart';
import 'package:hilla_ride/core/utils/pin_camera_ios.dart';

void main() {
  const saidaLat = 32.323333080134;
  const saidaLng = 44.91332687348492;

  test('a pinch keeps the selected coordinate and moves only the pin offset', () {
    final frame = iosPinFrame(
      keepCoordinate: true,
      anchorLat: saidaLat,
      anchorLng: saidaLng,
      anchorOffsetX: 0,
      anchorOffsetY: 0,
      cameraLat: 32.330000,
      cameraLng: 44.920000,
      zoom: 17,
    );
    expect(frame.latitude, saidaLat);
    expect(frame.longitude, saidaLng);
    expect(frame.offsetX, isNot(0));
    expect(frame.offsetY, isNot(0));
  });

  test('a pan keeps the pin offset and selects the place under the tip', () {
    final before = iosPinFrame(
      keepCoordinate: false,
      anchorLat: saidaLat,
      anchorLng: saidaLng,
      anchorOffsetX: 0,
      anchorOffsetY: 0,
      cameraLat: saidaLat,
      cameraLng: saidaLng,
      zoom: 16,
    );
    final after = iosPinFrame(
      keepCoordinate: false,
      anchorLat: saidaLat,
      anchorLng: saidaLng,
      anchorOffsetX: before.offsetX,
      anchorOffsetY: before.offsetY,
      cameraLat: saidaLat + 0.002,
      cameraLng: saidaLng + 0.002,
      zoom: 16,
    );
    expect(before.offsetX, closeTo(0, 0.01));
    expect(before.offsetY, closeTo(0, 0.01));
    expect(after.offsetX, closeTo(0, 0.01));
    expect(after.offsetY, closeTo(0, 0.01));
    expect(after.latitude, closeTo(saidaLat + 0.002, 0.00001));
    expect(after.longitude, closeTo(saidaLng + 0.002, 0.00001));
  });

  test('projecting a point and reading it back returns the same place', () {
    const zoom = 16.0;
    final offset = pinOffsetFromCamera(
      cameraLat: saidaLat,
      cameraLng: saidaLng,
      zoom: zoom,
      pointLat: saidaLat + 0.001,
      pointLng: saidaLng - 0.001,
    );
    final point = pointUnderPin(
      cameraLat: saidaLat,
      cameraLng: saidaLng,
      zoom: zoom,
      offsetX: offset.dx,
      offsetY: offset.dy,
    );
    expect(point.latitude, closeTo(saidaLat + 0.001, 0.0000001));
    expect(point.longitude, closeTo(saidaLng - 0.001, 0.0000001));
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

  test('a short local catalog is downloaded again even when the version matches', () {
    final plan = planIosPlaceSync(
      localVersion: 11,
      remoteVersion: 11,
      completedFullVersion: 11,
      localCount: 12,
      expectedCount: 268,
    );
    expect(plan.fullReplace, isTrue);
    expect(plan.mergeChanges, isTrue);
  });

  test('a complete catalog does not download again', () {
    final plan = planIosPlaceSync(
      localVersion: 11,
      remoteVersion: 11,
      completedFullVersion: 11,
      localCount: 268,
      expectedCount: 268,
    );
    expect(plan.fullReplace, isFalse);
    expect(plan.mergeChanges, isFalse);
  });

  test('a new catalog version replaces the local copy', () {
    final plan = planIosPlaceSync(
      localVersion: 10,
      remoteVersion: 11,
      completedFullVersion: 10,
      localCount: 268,
      expectedCount: 268,
    );
    expect(plan.fullReplace, isTrue);
  });
}
