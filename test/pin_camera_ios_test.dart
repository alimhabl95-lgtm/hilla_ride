import 'package:flutter_test/flutter_test.dart';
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

}
