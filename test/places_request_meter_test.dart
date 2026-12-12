import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/region_search_context.dart';
import 'package:hilla_ride/core/services/geocoding_service.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/place_search_policy.dart';
import 'package:hilla_ride/core/services/places_gateway.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';

void main() {
  test('typing Arabic only searches the local area catalog', () async {
    final gateway = _CountingGateway();
    final catalog = _Catalog();
    final service = _service(gateway, catalog: catalog);

    service.beginPlacesSession();
    final token = service.placesSessionToken;
    final region = const RegionSearchContext(
      districtId: 'hashimiya',
      subDistrictId: 'hashimiya_center',
    );

    for (final query in ['م', 'مد', 'مدر', 'مدرس']) {
      await service.searchPlacesInRegion(query, region: region);
    }
    await service.searchPlacesInRegion('مدرسة', region: region);

    expect(gateway.textCalls, 0);
    expect(gateway.detailCalls, 0);
    expect(gateway.autocompleteQueries, isEmpty);
    expect(catalog.queries, ['م', 'مد', 'مدر', 'مدرس', 'مدرسة']);
    expect(catalog.areas.toSet(), {'hashimiya_center'});
    expect(service.placesSessionToken, token);
  });

  test('submitting a local miss never falls back to paid search', () async {
    final gateway = _CountingGateway();
    final service = _service(gateway);
    service.beginPlacesSession();
    final region = const RegionSearchContext(
      districtId: 'hashimiya',
      subDistrictId: 'hashimiya_center',
    );

    await service.searchPlacesInRegion(
      'دكان صغير',
      region: region,
      allowTextFallback: true,
    );
    await service.searchPlacesInRegion(
      'دكان صغير',
      region: region,
      allowTextFallback: true,
    );

    expect(gateway.autocompleteQueries, isEmpty);
    expect(gateway.textCalls, 0);
  });

  test('English search forwards the locale to the offline catalog', () async {
    final gateway = _CountingGateway();
    final catalog = _Catalog();
    final service = _service(gateway, catalog: catalog);
    service.beginPlacesSession();

    await service.searchPlacesInRegion(
      'school',
      region: const RegionSearchContext(districtId: 'hilla'),
      acceptLanguage: 'en',
      allowTextFallback: true,
    );

    expect(catalog.queries, ['school']);
    expect(catalog.languages, ['en']);
    expect(gateway.autocompleteQueries, isEmpty);
    expect(gateway.textCalls, 0);
  });

  test('only an explicitly unresolved legacy result uses Place Details', () async {
    final gateway = _CountingGateway();
    final service = _service(gateway);
    service.beginPlacesSession();
    final token = service.placesSessionToken!;
    final selected = PlaceResult(
      label: 'الحصين',
      latitude: 0,
      longitude: 0,
      placeId: 'place-1',
      sessionToken: token,
      coordinatesPending: true,
    );
    final resolved = await service.resolvePlaceSelection(selected);

    expect(gateway.textCalls, 0);
    expect(gateway.detailCalls, 1);
    expect(gateway.detailTokens, [token]);
    expect(resolved!.latitude, isNot(0));
    expect(service.placesSessionToken, isNot(token));
  });

  test('an empty offline search still accepts a manual pin', () async {
    final gateway = _CountingGateway();
    final service = _service(gateway);
    service.beginPlacesSession();
    await service.searchPlacesInRegion(
      'مدرسة',
      region: const RegionSearchContext(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiya_center',
      ),
      allowTextFallback: true,
    );
    final pin = await service.resolvePlaceSelection(
      const PlaceResult(
        label: 'الهاشمية (32.37599, 44.65152)',
        latitude: 32.37599,
        longitude: 44.65152,
      ),
    );
    expect(pin!.latitude, 32.37599);
    expect(pin.longitude, 44.65152);
    expect(gateway.textCalls, 0);
    expect(gateway.detailCalls, 0);
  });

  test('a map pin with coordinates does not call Places', () async {
    final gateway = _CountingGateway();
    final service = _service(gateway);
    final pin = const PlaceResult(
      label: 'شارع المدرسة',
      latitude: 32.37599,
      longitude: 44.65152,
    );

    final resolved = await service.resolvePlaceSelection(pin);

    expect(resolved, pin);
    expect(gateway.autocompleteQueries, isEmpty);
    expect(gateway.textCalls, 0);
    expect(gateway.detailCalls, 0);
  });

  test('district search filters local landmarks geographically', () async {
    final gateway = _CountingGateway();
    final catalog = _Catalog(
      const [
        PlaceResult(
          label: 'far landmark',
          latitude: 35.59,
          longitude: 44.7,
        ),
        PlaceResult(
          label: 'local landmark',
          latitude: 32.48,
          longitude: 44.43,
        ),
      ],
    );
    final service = _service(gateway, catalog: catalog);
    final results = await service.searchPlacesInRegion(
      'دكان',
      region: const RegionSearchContext(
        districtId: 'hilla',
      ),
    );
    final labels = results.map((place) => place.label).toList();
    expect(labels, ['local landmark']);
    expect(await service.resolvePlaceSelection(results.single), results.single);
    expect(gateway.autocompleteQueries, isEmpty);
    expect(gateway.textCalls, 0);
    expect(gateway.detailCalls, 0);
  });

  test('keystrokes never qualify for Text Search', () {
    expect(
      PlaceSearchPolicy.shouldIssueTextSearch(
        autocompleteCount: 0,
        autocompleteFailed: false,
        allowTextFallback: false,
        query: 'مطعم',
        alreadyTried: {},
      ),
      isFalse,
    );
    expect(
      PlaceSearchPolicy.shouldIssueTextSearch(
        autocompleteCount: 0,
        autocompleteFailed: true,
        allowTextFallback: true,
        query: 'مطعم',
        alreadyTried: {},
      ),
      isFalse,
    );
    final tried = <String>{};
    expect(
      PlaceSearchPolicy.shouldIssueTextSearch(
        autocompleteCount: 0,
        autocompleteFailed: false,
        allowTextFallback: true,
        query: 'مطعم',
        alreadyTried: tried,
      ),
      isTrue,
    );
    tried.add('مطعم');
    expect(
      PlaceSearchPolicy.shouldIssueTextSearch(
        autocompleteCount: 0,
        autocompleteFailed: false,
        allowTextFallback: true,
        query: 'مطعم',
        alreadyTried: tried,
      ),
      isFalse,
    );
  });
}

GeocodingService _service(_CountingGateway gateway, {_Catalog? catalog}) {
  return GeocodingService(
    placesGateway: gateway,
    localPlacesService: catalog ?? _Catalog(),
    client: _OfflineClient(),
    uuid: const Uuid(),
  );
}

class _Catalog extends LocalPlacesService {
  _Catalog([this.results = const []]);

  final List<PlaceResult> results;
  final queries = <String>[];
  final areas = <String?>[];
  final languages = <String>[];

  @override
  Future<List<PlaceResult>> search(
    String query, {
    String acceptLanguage = 'en',
    String? areaId,
  }) async {
    queries.add(query);
    areas.add(areaId);
    languages.add(acceptLanguage);
    return results;
  }
}

class _OfflineClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw StateError('offline');
  }
}

class _CountingGateway extends PlacesGateway {
  _CountingGateway() : super(allowDirectFallback: false);

  final autocompleteQueries = <String>[];
  final detailTokens = <String>[];
  int textCalls = 0;
  int detailCalls = 0;

  @override
  Future<List<PlaceResult>> autocomplete({
    required String query,
    required String sessionToken,
    required LatLng center,
    required double radiusKm,
    required String languageCode,
    required PlacesAreaRestriction area,
  }) async {
    autocompleteQueries.add(query);
    return const [];
  }

  @override
  Future<List<PlaceResult>> textSearch({
    required String query,
    required LatLng center,
    required double radiusKm,
    required String languageCode,
    required PlacesAreaRestriction area,
  }) async {
    textCalls++;
    return const [];
  }

  @override
  Future<PlaceResult?> details({
    required String placeId,
    required String sessionToken,
    required String languageCode,
    required String fallbackLabel,
  }) async {
    detailCalls++;
    detailTokens.add(sessionToken);
    return PlaceResult(
      label: fallbackLabel,
      latitude: 32.3932,
      longitude: 44.5392,
      placeId: placeId,
    );
  }
}
