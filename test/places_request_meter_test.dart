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
  test('typing and an abandoned search do not call Text Search', () async {
    final gateway = _CountingGateway()..returnEmpty = true;
    final service = _service(gateway);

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
    expect(gateway.autocompleteQueries, ['مد', 'مدر', 'مدرس', 'مدرسة']);
    expect(gateway.tokens.toSet(), {token});
  });

  test('submit uses one Text Search and a repeat does not', () async {
    final gateway = _CountingGateway()..returnEmpty = true;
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

    expect(gateway.autocompleteQueries, ['دكان صغير', 'دكان صغير']);
    expect(gateway.textCalls, 1);
    expect(gateway.textQueries.single, contains('دكان صغير'));
  });

  test('an Autocomplete error does not spend Text Search', () async {
    final gateway = _CountingGateway()..failAutocomplete = true;
    final service = _service(gateway);
    service.beginPlacesSession();

    await service.searchPlacesInRegion(
      'school',
      region: const RegionSearchContext(districtId: 'hilla'),
      allowTextFallback: true,
    );

    expect(gateway.autocompleteQueries, ['school']);
    expect(gateway.textCalls, 0);
  });

  test('selection ends the session with one Place Details call', () async {
    final gateway = _CountingGateway();
    final service = _service(gateway);
    service.beginPlacesSession();
    final token = service.placesSessionToken!;
    final region = const RegionSearchContext(
      districtId: 'hashimiya',
      subDistrictId: 'hashimiya_center',
    );

    final results = await service.searchPlacesInRegion('الحصين', region: region);
    final selected = results.firstWhere((place) => place.placeId == 'place-1');
    final resolved = await service.resolvePlaceSelection(selected);

    expect(gateway.textCalls, 0);
    expect(gateway.detailCalls, 1);
    expect(gateway.detailTokens, [token]);
    expect(resolved!.latitude, isNot(0));
    expect(service.placesSessionToken, isNot(token));
  });

  test('a failed search still accepts a manual pin', () async {
    final gateway = _CountingGateway()..failAutocomplete = true;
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

  test('google hits stay inside the area and local landmarks stay listed', () async {
    final gateway = _CountingGateway()
      ..scripted = const [
        PlaceResult(
          label: 'far shop',
          latitude: 32.590,
          longitude: 44.700,
          placeId: 'far-shop',
        ),
        PlaceResult(
          label: 'center shop',
          latitude: 32.374,
          longitude: 44.665,
          placeId: 'near-shop',
        ),
      ];
    final service = GeocodingService(
      placesGateway: gateway,
      localPlacesService: _LandmarkLocal(),
      client: _OfflineClient(),
      uuid: const Uuid(),
    );
    final results = await service.searchPlacesInRegion(
      'دكان',
      region: const RegionSearchContext(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiya_center',
      ),
    );
    final labels = results.map((place) => place.label).toList();
    expect(labels, contains('local landmark'));
    expect(labels, contains('center shop'));
    expect(labels, isNot(contains('far shop')));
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

GeocodingService _service(_CountingGateway gateway) {
  return GeocodingService(
    placesGateway: gateway,
    localPlacesService: _EmptyLocalPlaces(),
    client: _OfflineClient(),
    uuid: const Uuid(),
  );
}

class _EmptyLocalPlaces extends LocalPlacesService {
  @override
  Future<List<PlaceResult>> filter(
    String query, {
    bool preferArabic = true,
  }) async {
    return const [];
  }
}

class _LandmarkLocal extends LocalPlacesService {
  @override
  Future<List<PlaceResult>> filter(
    String query, {
    bool preferArabic = true,
  }) async {
    return const [
      PlaceResult(
        label: 'local landmark',
        latitude: 32.582,
        longitude: 44.665,
      ),
    ];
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
  final tokens = <String>[];
  final textQueries = <String>[];
  final detailTokens = <String>[];
  int textCalls = 0;
  int detailCalls = 0;
  bool failAutocomplete = false;
  bool returnEmpty = false;
  List<PlaceResult>? scripted;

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
    tokens.add(sessionToken);
    lastCallFailed = failAutocomplete;
    if (failAutocomplete || returnEmpty) return const [];
    if (scripted != null) return scripted!;
    return [
      PlaceResult(
        label: query,
        latitude: 0,
        longitude: 0,
        placeId: 'place-1',
        sessionToken: sessionToken,
        coordinatesPending: true,
      ),
    ];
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
    textQueries.add(query);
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
