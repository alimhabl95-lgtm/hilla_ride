import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/services/ios_places_snapshot.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:latlong2/latlong.dart';

const _point = LatLng(32.323333080134, 44.91332687348492);
const _areaId = 'ios-fixture-subdistrict';

LocalPlace _place(String areaId) => LocalPlace.fromJson(
  IosPublishedPlace('fixture', {
    'published': true,
    'nameAr': 'شارع سعيدة',
    'nameEn': 'Saida Street',
    'aliases': ['Saeeda', 'سعيده'],
    'lat': _point.latitude,
    'lng': _point.longitude,
    'areaId': areaId,
  }).toRow(),
);

void _setArea(ServiceAreaStatus? status) {
  ServiceAreaCatalog.instance.replaceFromFirestore(
    countries: [],
    provinces: [],
    districts: [
      const ServiceDistrict(
        id: 'ios-fixture-district',
        provinceId: '',
        countryId: '',
        nameEn: 'District',
        nameAr: 'قضاء',
      ),
    ],
    subs: [
      if (status != null)
        ServiceSubDistrict(
          id: _areaId,
          districtId: 'ios-fixture-district',
          provinceId: '',
          countryId: '',
          nameEn: 'Subdistrict',
          nameAr: 'ناحية',
          center: _point,
          status: status,
        ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the production iOS search path works without Firebase initialization',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      LocalPlacesService.invalidate();
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        LocalPlacesService.invalidate();
      });

      final service = LocalPlacesService();
      expect(await service.search('شارع', acceptLanguage: 'ar'), isNotEmpty);
      expect(await service.search('شارع '), isNotEmpty);
    },
  );

  test(
    'typing searches the offline cache with both scripts and exact coordinates',
    () async {
      var cacheReads = 0;
      final service = LocalPlacesService.iosFixture(() async {
        cacheReads++;
        return [_place('unknown-offline')];
      });

      final arabic = await service.search('شارع سعيده', acceptLanguage: 'ar');
      final english = await service.search('saeeda', acceptLanguage: 'en');
      await service.search('sa');
      await service.search('said');
      for (final hit in [arabic.single, english.single]) {
        expect(hit.latitude, _point.latitude);
        expect(hit.longitude, _point.longitude);
      }
      expect(arabic.single.label, 'شارع سعيدة');
      expect(english.single.label, 'Saida Street');
      expect(cacheReads, 1);
      // No Firebase app is initialized: an accidental network refresh would fail.
    },
  );

  test('a valid empty catalog never exposes bundled places', () async {
    final cold = LocalPlacesService.iosFixture(() async => null);
    expect(await cold.listAll(), isNotEmpty);
    expect(LocalPlacesService.loadedSource, startsWith('bundled'));

    final synced = LocalPlacesService.iosFixture(() async => []);
    expect(await synced.listAll(), isEmpty);
    expect(await synced.search('شارع'), isEmpty);
    expect(await synced.nearest(_point), isNull);
    expect(LocalPlacesService.loadedSource, 'synced 0');
  });

  test('service area updates affect search without a Places reload', () async {
    _setArea(ServiceAreaStatus.active);
    addTearDown(() => _setArea(null));
    var cacheReads = 0;
    final service = LocalPlacesService.iosFixture(() async {
      cacheReads++;
      return [_place(_areaId)];
    });
    expect(await service.search('said'), hasLength(1));
    expect(await service.nearest(_point, areaId: _areaId), isNotNull);

    _setArea(ServiceAreaStatus.archived);
    expect(await service.search('said'), isEmpty);
    expect(await service.nearest(_point, areaId: _areaId), isNull);
    _setArea(null);
    expect(await service.listAll(), isEmpty);

    _setArea(ServiceAreaStatus.active);
    expect(await service.search('said'), hasLength(1));
    expect(cacheReads, 1);
  });
}
