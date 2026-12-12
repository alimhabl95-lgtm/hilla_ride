import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/places_sync_plan.dart';
import 'package:hilla_ride/core/utils/pin_camera_ios.dart';

void main() {
  const saidaLat = 32.323333080134;
  const saidaLng = 44.91332687348492;

  test('a center zoom keeps the selected coordinate exactly', () {
    final decision = decideIosPinIdle(
      selectedLat: saidaLat,
      selectedLng: saidaLng,
      targetLat: saidaLat + 0.000001,
      targetLng: saidaLng,
      zoomAtStart: 15,
      zoomAtIdle: 19,
    );
    expect(decision.action, IosPinIdleAction.keep);
    expect(decision.latitude, saidaLat);
    expect(decision.longitude, saidaLng);
  });

  test(
    'a zoom that moved the center keeps the coordinate without a recenter',
    () {
      final decision = decideIosPinIdle(
        selectedLat: saidaLat,
        selectedLng: saidaLng,
        targetLat: saidaLat + 0.001,
        targetLng: saidaLng + 0.001,
        zoomAtStart: 15,
        zoomAtIdle: 16,
      );
      expect(decision.action, IosPinIdleAction.keep);
      expect(decision.latitude, saidaLat);
      expect(decision.longitude, saidaLng);
    },
  );

  test('a drag at the same zoom selects the new center', () {
    final decision = decideIosPinIdle(
      selectedLat: saidaLat,
      selectedLng: saidaLng,
      targetLat: saidaLat + 0.002,
      targetLng: saidaLng + 0.002,
      zoomAtStart: 16,
      zoomAtIdle: 16,
    );
    expect(decision.action, IosPinIdleAction.adopt);
    expect(decision.latitude, saidaLat + 0.002);
  });

  test('search and GPS moves keep the chosen coordinate', () {
    final decision = decideIosPinIdle(
      selectedLat: saidaLat,
      selectedLng: saidaLng,
      targetLat: saidaLat + 0.002,
      targetLng: saidaLng + 0.002,
      zoomAtStart: 14,
      zoomAtIdle: 17,
      programmatic: true,
    );
    expect(decision.action, IosPinIdleAction.keep);
    expect(decision.latitude, saidaLat);
  });

  test('pinch in and back out does not count as a drag at the same zoom', () {
    final decision = decideIosPinIdle(
      selectedLat: saidaLat,
      selectedLng: saidaLng,
      targetLat: saidaLat + 0.002,
      targetLng: saidaLng,
      zoomAtStart: 16,
      zoomAtIdle: 16,
      zoomedDuringMove: true,
    );
    expect(decision.action, IosPinIdleAction.keep);
    expect(decision.latitude, saidaLat);
    expect(decision.longitude, saidaLng);
  });

  test(
    'iOS downloads the full published catalog until that version is stored',
    () {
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
    },
  );

  test(
    'a short local catalog is downloaded again even when the version matches',
    () {
      final plan = planIosPlaceSync(
        localVersion: 11,
        remoteVersion: 11,
        completedFullVersion: 11,
        localCount: 12,
        expectedCount: 268,
      );
      expect(plan.fullReplace, isTrue);
      expect(plan.mergeChanges, isTrue);
    },
  );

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
