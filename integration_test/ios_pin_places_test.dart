import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/config/firebase_config.dart';
import 'package:hilla_ride/core/services/ios_map_pin_mode.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/places_local_store.dart';
import 'package:hilla_ride/core/utils/pin_camera_ios.dart';
import 'package:hilla_ride/firebase_options.dart';
import 'package:integration_test/integration_test.dart';

const _saida = LatLng(32.323333080134, 44.91332687348492);
const _syncTest = LatLng(32.324533080134, 44.91332687348492);

Map<String, Object> _row(
  String id,
  String nameAr,
  String nameEn,
  LatLng point,
) => {
  'id': id,
  'nameAr': nameAr,
  'nameEn': nameEn,
  'keywords': [nameAr, nameEn],
  'lat': point.latitude,
  'lon': point.longitude,
  'areaId': 'shumali',
};

// Integration tests run with a live binding. Await the platform response
// directly so the original channel exception and its stack reach the reporter.
Future<T> _wait<T>(Future<T> future) =>
    future.timeout(const Duration(seconds: 30));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The iOS plugin creates [DEFAULT] from GoogleService-Info.plist. Use the
    // app's bootstrap helper so FlutterFire can adopt that native instance.
    final app = await _wait(FirebaseConfig.ensureInitialized());
    final expected = DefaultFirebaseOptions.ios;
    expect(app.options.projectId, expected.projectId);
    expect(app.options.appId, expected.appId);
    expect(app.options.iosBundleId, expected.iosBundleId);
    debugPrint(
      'HILLA_FIREBASE initialized project=${app.options.projectId} '
      'bundle=${app.options.iosBundleId}',
    );
  });

  testWidgets('published places are stored on iOS and found by search', (
    tester,
  ) async {
    await _wait(
      PlacesLocalStore.replace(1, [
        _row('place_1362926662', 'شارع سعيدة', 'Saida Street', _saida),
        _row(
          'place_ios_sync_check',
          'مكان اختبار المزامنة',
          'Sync Test Place',
          _syncTest,
        ),
      ]),
    );
    final version = await _wait(PlacesLocalStore.version());
    final stored = await _wait(PlacesLocalStore.readRows());
    LocalPlacesService.invalidate();
    final places = LocalPlacesService();
    final saida = await _wait(
      places.search('شارع سعيدة', acceptLanguage: 'ar'),
    );
    final test = await _wait(
      places.search('مكان اختبار المزامنة', acceptLanguage: 'ar'),
    );
    debugPrint(
      'HILLA_PLACES version=$version stored=${stored?.length} '
      'source=${LocalPlacesService.loadedSource} '
      'saida=${saida.map((p) => p.label).take(3).toList()} '
      'syncTest=${test.map((p) => p.label).take(3).toList()}',
    );
    expect(version, 1);
    expect(stored, hasLength(2));
    expect(LocalPlacesService.loadedSource, 'synced 2');
    expect(saida.first.label, 'شارع سعيدة');
    expect(test.first.label, 'مكان اختبار المزامنة');
  });

  testWidgets(
    'pin map keeps the selected coordinate under the center while zooming',
    (tester) async {
      await _wait(IosMapPinMode.setCenterZoom(true));
      final created = Completer<GoogleMapController>();
      CameraPosition? camera;
      var idle = 0;
      var size = Size.zero;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('pin')),
            body: LayoutBuilder(
              builder: (context, constraints) {
                size = constraints.biggest;
                return GoogleMap(
                  initialCameraPosition: const CameraPosition(
                    target: _saida,
                    zoom: 14,
                  ),
                  onMapCreated: created.complete,
                  onCameraMove: (position) => camera = position,
                  onCameraIdle: () => idle++,
                  zoomControlsEnabled: false,
                  myLocationButtonEnabled: false,
                  mapToolbarEnabled: false,
                );
              },
            ),
          ),
        ),
      );
      final controller = await _wait(created.future);
      await tester.pump(const Duration(seconds: 2));
      final status = await _wait(IosMapPinMode.setCenterZoom(true));
      debugPrint('HILLA_MAP status=$status');
      expect(IosMapPinMode.centerZoomActive(status), isTrue);
      expect(
        (status['maps'] as List).every(
          (map) => (map as Map)['paddingBehavior'] == 2,
        ),
        isTrue,
      );

      Future<String> sample(String label) async {
        final region = await _wait(controller.getVisibleRegion());
        final center = LatLng(
          (region.northeast.latitude + region.southwest.latitude) / 2,
          (region.northeast.longitude + region.southwest.longitude) / 2,
        );
        final screen = await _wait(controller.getScreenCoordinate(_saida));
        final zoom = await _wait(controller.getZoomLevel());
        final dx = screen.x - size.width / 2;
        final dy = screen.y - size.height / 2;
        final drift = pinDistanceMeters(
          _saida.latitude,
          _saida.longitude,
          center.latitude,
          center.longitude,
        );
        final line =
            '$label zoom=${zoom.toStringAsFixed(2)} '
            'selected=${_saida.latitude},${_saida.longitude} '
            'center=${center.latitude.toStringAsFixed(7)},${center.longitude.toStringAsFixed(7)} '
            'centerDrift=${drift.toStringAsFixed(2)}m tipOffset=(${dx.toStringAsFixed(1)},${dy.toStringAsFixed(1)})';
        debugPrint('HILLA_PIN $line');
        expect(dx.abs(), lessThan(2.5), reason: line);
        expect(dy.abs(), lessThan(2.5), reason: line);
        return line;
      }

      await sample('before');
      for (final zoom in [16.0, 18.0, 19.5, 15.0]) {
        final before = idle;
        await _wait(controller.animateCamera(CameraUpdate.zoomTo(zoom)));
        for (var i = 0; i < 40 && idle == before; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await sample('after zoomTo $zoom');
        final target = camera?.target ?? _saida;
        final decision = decideIosPinIdle(
          selectedLat: _saida.latitude,
          selectedLng: _saida.longitude,
          targetLat: target.latitude,
          targetLng: target.longitude,
          zoomAtStart: 14,
          zoomAtIdle: zoom,
        );
        expect(decision.action, IosPinIdleAction.keep);
        expect(decision.latitude, _saida.latitude);
        expect(decision.longitude, _saida.longitude);
      }

      final restored = await _wait(IosMapPinMode.setCenterZoom(false));
      debugPrint('HILLA_MAP after disable=$restored');
      expect(
        (restored['maps'] as List).every(
          (map) => (map as Map)['allowScrollDuringZoom'] == true,
        ),
        isTrue,
      );
    },
  );
}
