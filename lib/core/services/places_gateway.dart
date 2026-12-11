import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:hilla_ride/core/config/maps_config.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/place_search_policy.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Signed-in Places proxy. The app does not call Places with a client key.
///
/// Search waits for `placesAutocomplete`, `placesDetails`, and
/// `placesTextSearch`. Those functions use `GOOGLE_PLACES_SERVER_KEY`.
/// A denied or rate-limited response is not retried.
class PlacesGateway {
  PlacesGateway({
    FirebaseFunctions? functions,
    http.Client? client,
    bool allowDirectFallback = false,
  })  : _functions = functions,
        _client = client ?? http.Client(),
        _allowDirectFallback = allowDirectFallback;

  final FirebaseFunctions? _functions;
  final http.Client _client;
  final bool _allowDirectFallback;
  final Map<String, Future<List<PlaceResult>>> _inFlight = {};
  bool _blocked = false;
  bool lastCallFailed = false;

  bool get isBlocked => _blocked;

  FirebaseFunctions get _callable =>
      _functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<List<PlaceResult>> autocomplete({
    required String query,
    required String sessionToken,
    required LatLng center,
    required double radiusKm,
    required String languageCode,
    required PlacesAreaRestriction area,
  }) {
    final key =
        'ac|$languageCode|$sessionToken|${query.trim()}|${area.south.toStringAsFixed(3)}|${area.north.toStringAsFixed(3)}|${area.west.toStringAsFixed(3)}|${area.east.toStringAsFixed(3)}|${area.useCircle}';
    return _share(key, () {
      return _autocompleteOnce(
        query: query.trim(),
        sessionToken: sessionToken,
        center: center,
        radiusKm: radiusKm,
        languageCode: languageCode,
        area: area,
      );
    });
  }

  Future<PlaceResult?> details({
    required String placeId,
    required String sessionToken,
    required String languageCode,
    required String fallbackLabel,
  }) async {
    if (_blocked) return null;
    try {
      final response = await _callable
          .httpsCallable('placesDetails')
          .call({
            'placeId': placeId,
            'sessionToken': sessionToken,
            'languageCode': languageCode,
            'fallbackLabel': fallbackLabel,
          })
          .timeout(const Duration(seconds: 12));
      return _placeFromMap(_asMap(response.data)['place'], fallbackLabel);
    } on FirebaseFunctionsException catch (error) {
      if (_denied(error)) return null;
      if (_allowDirectFallback && _proxyMissing(error)) {
        return _directDetails(
          placeId: placeId,
          sessionToken: sessionToken,
          languageCode: languageCode,
          fallbackLabel: fallbackLabel,
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<List<PlaceResult>> textSearch({
    required String query,
    required LatLng center,
    required double radiusKm,
    required String languageCode,
    required PlacesAreaRestriction area,
  }) {
    if (_blocked) return Future.value(const []);
    final key =
        'tx|$languageCode|${query.trim()}|${area.south.toStringAsFixed(3)}|${area.north.toStringAsFixed(3)}|${area.west.toStringAsFixed(3)}|${area.east.toStringAsFixed(3)}';
    return _share(key, () {
      return _textSearchOnce(
        query: query.trim(),
        center: center,
        radiusKm: radiusKm,
        languageCode: languageCode,
        area: area,
      );
    });
  }

  Future<List<PlaceResult>> _share(
    String key,
    Future<List<PlaceResult>> Function() load,
  ) {
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final future = load().whenComplete(() => _inFlight.remove(key));
    _inFlight[key] = future;
    return future;
  }

  Future<List<PlaceResult>> _autocompleteOnce({
    required String query,
    required String sessionToken,
    required LatLng center,
    required double radiusKm,
    required String languageCode,
    required PlacesAreaRestriction area,
  }) async {
    lastCallFailed = false;
    if (_blocked || query.isEmpty) {
      lastCallFailed = query.isNotEmpty && _blocked;
      return const [];
    }
    final payload = {
      'query': query,
      'sessionToken': sessionToken,
      'languageCode': languageCode,
      'latitude': center.latitude,
      'longitude': center.longitude,
      'radiusMeters': (radiusKm * 1000).clamp(1000, 50000),
      ...area.toPayload(),
    };
    try {
      final response = await _callable
          .httpsCallable('placesAutocomplete')
          .call(payload)
          .timeout(const Duration(seconds: 12));
      lastCallFailed = false;
      return _listFrom(response.data);
    } on FirebaseFunctionsException catch (error) {
      if (_denied(error)) {
        lastCallFailed = true;
        return const [];
      }
      if (_allowDirectFallback && _proxyMissing(error)) {
        return _directAutocomplete(payload);
      }
      lastCallFailed = true;
      return const [];
    } catch (_) {
      lastCallFailed = true;
      return const [];
    }
  }

  Future<List<PlaceResult>> _textSearchOnce({
    required String query,
    required LatLng center,
    required double radiusKm,
    required String languageCode,
    required PlacesAreaRestriction area,
  }) async {
    final payload = {
      'query': query,
      'languageCode': languageCode,
      'latitude': center.latitude,
      'longitude': center.longitude,
      'radiusMeters': (radiusKm * 1000).clamp(1000, 50000),
      'reason': 'autocomplete_empty',
      ...area.toPayload(),
    };
    try {
      final response = await _callable
          .httpsCallable('placesTextSearch')
          .call(payload)
          .timeout(const Duration(seconds: 12));
      return _listFrom(response.data);
    } on FirebaseFunctionsException catch (error) {
      if (_denied(error)) return const [];
      if (_allowDirectFallback && _proxyMissing(error)) {
        return _directTextSearch(payload);
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  bool _denied(FirebaseFunctionsException error) {
    if (error.code == 'resource-exhausted') return false;
    if (error.code == 'failed-precondition' &&
        (error.message ?? '').contains('places_denied')) {
      _blocked = true;
      return true;
    }
    return false;
  }

  bool _proxyMissing(FirebaseFunctionsException error) {
    return error.code == 'not-found' || error.code == 'unimplemented';
  }

  Map<String, dynamic> _directRestriction(
    Map<String, dynamic> payload, {
    required bool allowCircle,
  }) {
    final south = payload['south'];
    final west = payload['west'];
    final north = payload['north'];
    final east = payload['east'];
    final rectangle = {
      'low': {'latitude': south, 'longitude': west},
      'high': {'latitude': north, 'longitude': east},
    };
    if (allowCircle && payload['restriction'] == 'circle') {
      return {
        'circle': {
          'center': {
            'latitude': payload['latitude'],
            'longitude': payload['longitude'],
          },
          'radius': payload['radiusMeters'],
        },
      };
    }
    return {'rectangle': rectangle};
  }

  Future<List<PlaceResult>> _directAutocomplete(
    Map<String, dynamic> payload,
  ) async {
    final response = await _post(
      'https://places.googleapis.com/v1/places:autocomplete',
      PlaceSearchPolicy.autocompleteFieldMask,
      {
        'input': payload['query'],
        'sessionToken': payload['sessionToken'],
        'languageCode': payload['languageCode'],
        'regionCode': 'iq',
        'includedRegionCodes': ['iq'],
        'includeQueryPredictions': false,
        'locationRestriction': _directRestriction(payload, allowCircle: true),
      },
    );
    if (response == null) {
      lastCallFailed = true;
      return const [];
    }
    lastCallFailed = false;
    final suggestions = response['suggestions'] as List<dynamic>? ?? const [];
    return suggestions.map((item) {
      final prediction =
          (item as Map)['placePrediction'] as Map<String, dynamic>?;
      final placeId = prediction?['placeId'] as String?;
      if (placeId == null || placeId.isEmpty) return null;
      final structured =
          prediction?['structuredFormat'] as Map<String, dynamic>?;
      final main =
          (structured?['mainText'] as Map?)?['text'] as String? ?? '';
      final secondary =
          (structured?['secondaryText'] as Map?)?['text'] as String? ?? '';
      final full = (prediction?['text'] as Map?)?['text'] as String? ?? '';
      final label = main.isNotEmpty && secondary.isNotEmpty
          ? '$main — $secondary'
          : (full.isNotEmpty ? full : main);
      if (label.isEmpty) return null;
      return PlaceResult(
        label: label,
        latitude: 0,
        longitude: 0,
        placeId: placeId,
        sessionToken: payload['sessionToken'] as String?,
        coordinatesPending: true,
      );
    }).whereType<PlaceResult>().take(8).toList();
  }

  Future<PlaceResult?> _directDetails({
    required String placeId,
    required String sessionToken,
    required String languageCode,
    required String fallbackLabel,
  }) async {
    final uri = Uri.https(
      'places.googleapis.com',
      '/v1/places/$placeId',
      {
        'sessionToken': sessionToken,
        'languageCode': languageCode,
      },
    );
    final response = await _send(
      () => _client.get(uri, headers: _headers(PlaceSearchPolicy.detailsFieldMask)),
    );
    if (response == null) return null;
    return _placeFromMap(response, fallbackLabel);
  }

  Future<List<PlaceResult>> _directTextSearch(
    Map<String, dynamic> payload,
  ) async {
    final response = await _post(
      'https://places.googleapis.com/v1/places:searchText',
      PlaceSearchPolicy.textSearchFieldMask,
      {
        'textQuery': payload['query'],
        'languageCode': payload['languageCode'],
        'regionCode': 'iq',
        'pageSize': 8,
        'locationRestriction': _directRestriction(payload, allowCircle: false),
      },
    );
    if (response == null) return const [];
    final places = response['places'] as List<dynamic>? ?? const [];
    return places.map((item) {
      final map = item as Map<String, dynamic>;
      final location = map['location'] as Map<String, dynamic>?;
      final lat = (location?['latitude'] as num?)?.toDouble();
      final lng = (location?['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) return null;
      final name = (map['displayName'] as Map?)?['text'] as String? ?? '';
      final address = map['formattedAddress'] as String? ?? '';
      final label = name.isNotEmpty && address.isNotEmpty
          ? '$name, $address'
          : (name.isNotEmpty ? name : address);
      if (label.isEmpty) return null;
      return PlaceResult(
        label: label,
        latitude: lat,
        longitude: lng,
        placeId: map['id'] as String?,
      );
    }).whereType<PlaceResult>().take(8).toList();
  }

  Future<Map<String, dynamic>?> _post(
    String url,
    String fieldMask,
    Map<String, dynamic> body,
  ) {
    return _send(
      () => _client.post(
        Uri.parse(url),
        headers: _headers(fieldMask),
        body: jsonEncode(body),
      ),
    );
  }

  Future<Map<String, dynamic>?> _send(
    Future<http.Response> Function() request,
  ) async {
    if (!MapsConfig.useGooglePlacesHttp || _blocked) return null;
    try {
      final response = await request().timeout(const Duration(seconds: 10));
      if (response.statusCode == 401 || response.statusCode == 403) {
        _blocked = true;
        return null;
      }
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return null;
    } catch (_) {
      return null;
    }
  }

  Map<String, String> _headers(String fieldMask) => {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': MapsConfig.placesWebApiKey,
        'X-Goog-FieldMask': fieldMask,
      };

  List<PlaceResult> _listFrom(Object? data) {
    final results = _asMap(data)['results'];
    if (results is! List) return const [];
    return results.map((item) => _placeFromMap(item, '')).whereType<PlaceResult>().toList();
  }

  PlaceResult? _placeFromMap(Object? raw, String fallbackLabel) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final pending = map['coordinatesPending'] == true;
    final label = PlaceSearchPolicy.selectionLabel(
      suggestion: (map['label'] as String?)?.isNotEmpty == true
          ? map['label'] as String
          : fallbackLabel,
      formattedAddress: map['formattedAddress'] as String?,
      shortFormattedAddress: map['shortFormattedAddress'] as String?,
    );
    if (label.isEmpty) return null;
    if (pending) {
      final placeId = map['placeId'] as String?;
      if (placeId == null || placeId.isEmpty) return null;
      return PlaceResult(
        label: label,
        latitude: 0,
        longitude: 0,
        placeId: placeId,
        sessionToken: map['sessionToken'] as String?,
        coordinatesPending: true,
      );
    }
    final lat = (map['latitude'] as num?)?.toDouble();
    final lng = (map['longitude'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    return PlaceResult(
      label: label,
      latitude: lat,
      longitude: lng,
      placeId: map['placeId'] as String?,
    );
  }

  Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return const {};
  }
}
