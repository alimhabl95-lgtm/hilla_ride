import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/constants/map_presence_config.dart';
import 'package:hilla_ride/core/widgets/marker_animator.dart';

void main() {
  test('GPS filter stays at 10 m until a trip map is attached', () {
    expect(
      MapPresenceConfig.gpsDistanceFilterMeters(tripMapAttached: false),
      10,
    );
    expect(
      MapPresenceConfig.gpsDistanceFilterMeters(tripMapAttached: true),
      5,
    );
    expect(MapPresenceConfig.locationPublishMinMoveMeters, 10);
    expect(
      MapPresenceConfig.locationPublishMinInterval,
      const Duration(seconds: 3),
    );
  });

  test('marker timer runs only while a marker is moving', () {
    fakeAsync((async) {
      final animator = MarkerAnimator(
        duration: const Duration(milliseconds: 96),
      );
      var ticks = 0;
      animator.onTick = () => ticks++;

      animator.syncTargets({
        'driver': (position: const LatLng(32.0, 44.0), heading: 0),
      });
      async.elapse(const Duration(seconds: 1));
      expect(ticks, 0);

      animator.syncTargets({
        'driver': (position: const LatLng(32.002, 44.002), heading: 40),
      });
      async.elapse(const Duration(milliseconds: 500));
      final movingTicks = ticks;
      expect(movingTicks, greaterThan(0));
      expect(animator.markers['driver']!.isAnimating, isFalse);

      async.elapse(const Duration(seconds: 2));
      expect(ticks, movingTicks);
      animator.dispose();
    });
  });
}
