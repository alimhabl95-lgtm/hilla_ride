import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/constants/map_presence_config.dart';
import 'package:hilla_ride/core/services/driving_distance_service.dart';
import 'package:hilla_ride/core/services/promotional_campaign_service.dart';
import 'package:hilla_ride/core/utils/perf_trace.dart';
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

  test('fare quotes still match published 1.1.3 getDrivingRoute payload', () {
    final payload = DrivingDistanceService.cloudRouteRequestPayload(
      originLat: 32.45,
      originLng: 44.45,
      destLat: 32.46,
      destLng: 44.46,
    );
    expect(payload.containsKey('purpose'), isFalse);
    expect(payload.keys.toList(), [
      'originLat',
      'originLng',
      'destLat',
      'destLng',
      'language',
    ]);
  });

  test('campaign preview is skipped while the master switch is off', () async {
    PromotionalCampaignService.debugSetMasterEnabled(false);
    addTearDown(() => PromotionalCampaignService.debugSetMasterEnabled(null));
    expect(await PromotionalCampaignService.masterEnabled(), isFalse);
  });

  test('perf traces record elapsed milliseconds', () async {
    final value = await PerfTrace.runAsync('lab.sleep', () async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return 7;
    });
    expect(value, 7);
    expect(PerfTrace.lastMs['lab.sleep'], greaterThanOrEqualTo(20));
  });

  test('Build 209 keeps 208 distance and cuts extra work', () {
    final pricing =
        File('lib/core/services/pricing_service.dart').readAsStringSync();
    expect(pricing.contains("purpose: 'fare'"), isFalse);
    expect(pricing.contains('getDrivingRoute('), isTrue);
    expect(pricing.contains('Duration(seconds: 90)'), isTrue);

    final waiting = File(
      'lib/features/customer/widgets/customer_ride_waiting_map_view.dart',
    ).readAsStringSync();
    expect(waiting.contains('DrivingDistanceService'), isFalse);
    expect(waiting.contains('getDrivingRouteDetails'), isFalse);

    final map = File('lib/core/widgets/google_map_view.dart').readAsStringSync();
    expect(map.contains('buildingsEnabled: false'), isTrue);
    expect(map.contains('mapToolbarEnabled: false'), isTrue);

    final gps = File('lib/core/services/app_services.dart').readAsStringSync();
    expect(gps.contains('LocationAccuracy.best'), isFalse);
    expect(gps.contains('LocationAccuracy.high'), isTrue);
  });
}
