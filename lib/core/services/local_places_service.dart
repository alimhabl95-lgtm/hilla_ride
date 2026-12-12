import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/places_catalog_sync.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/arabic_place_match.dart';
import 'package:hilla_ride/core/utils/place_text_match.dart';
import 'package:latlong2/latlong.dart';

class LocalPlace {
  const LocalPlace({
    required this.nameEn,
    required this.nameAr,
    required this.keywords,
    required this.lat,
    required this.lon,
    this.areaId = '',
  });

  factory LocalPlace.fromJson(Map<String, dynamic> json) {
    final keywords = json['keywords'];
    return LocalPlace(
      nameEn: (json['nameEn'] as String?) ?? (json['nameAr'] as String?) ?? '',
      nameAr: (json['nameAr'] as String?) ?? (json['nameEn'] as String?) ?? '',
      keywords: keywords is List
          ? keywords.map((item) => item.toString()).toList()
          : const [],
      lat: (json['lat'] as num?)?.toDouble() ?? 0,
      lon: (json['lon'] as num?)?.toDouble() ?? 0,
      areaId: (json['areaId'] as String?) ?? '',
    );
  }

  final String nameEn;
  final String nameAr;
  final List<String> keywords;
  final double lat;
  final double lon;
  final String areaId;

  PlaceResult toPlaceResult({required bool preferArabic}) {
    return PlaceResult(
      label: preferArabic ? nameAr : nameEn,
      latitude: lat,
      longitude: lon,
    );
  }
}

class LocalPlacesService {
  LocalPlacesService() : _fixtureCache = null;

  @visibleForTesting
  LocalPlacesService.iosFixture(Future<List<LocalPlace>?> Function() loader)
    : _fixtureCache = loader;

  final Future<List<LocalPlace>?> Function()? _fixtureCache;
  Future<List<LocalPlace>>? _fixtureLoad;
  bool get _offlineOnly =>
      _fixtureCache != null || PlacesCatalogSync.usesOfflineSearch;

  static List<LocalPlace>? _places;
  static Future<List<LocalPlace>>? _loadFuture;
  static var _generation = 0;
  static final _iosAreas = _IosPlaceAreas(ServiceAreaCatalog.instance);

  static void invalidate() {
    _generation += 1;
    _places = null;
    _loadFuture = null;
  }

  Future<List<LocalPlace>> _ensureLoaded() {
    final fixtureCache = _fixtureCache;
    if (fixtureCache != null) {
      return _fixtureLoad ??= _loadIosPlaces(fixtureCache).then((result) {
        loadedSource = result.source;
        return result.places;
      });
    }
    return _loadFuture ??= _loadPlaces();
  }

  Future<List<LocalPlace>> _ready() async {
    if (!_offlineOnly) await PlacesCatalogSync.refresh();
    return _inActiveServiceAreas(await _ensureLoaded());
  }

  Future<List<LocalPlace>> _loadPlaces() async {
    final generation = _generation;
    if (_offlineOnly) {
      final result = await _loadIosPlaces(PlacesCatalogSync.readCache);
      if (generation != _generation) return _places ?? _ensureLoaded();
      loadedSource = result.source;
      return _places = result.places;
    }
    final hillaRaw = await rootBundle.loadString(
      'assets/data/hilla_places.json',
    );
    final publishedRaw = await rootBundle.loadString(
      'assets/data/published_places.json',
    );
    final hilla = _decodePlaces(
      hillaRaw,
    ).where((place) => place.areaId.isEmpty);
    final cached = await PlacesCatalogSync.readCache();
    if (generation != _generation) return _places ?? _ensureLoaded();
    final synced = cached != null && cached.isNotEmpty;
    final published = synced ? cached : _decodePlaces(publishedRaw);
    loadedSource = synced
        ? 'synced ${published.length}'
        : 'bundled ${published.length}';
    _places = [...published, ...hilla];
    return _places!;
  }

  Future<({List<LocalPlace> places, String source})> _loadIosPlaces(
    Future<List<LocalPlace>?> Function() readCache,
  ) async {
    final synced = await readCache();
    if (synced != null) {
      // An authoritative empty catalog is not a cache miss. Don't reintroduce
      // removed places from either bundled file once a synced catalog exists.
      return (places: synced, source: 'synced ${synced.length}');
    }
    final published = _decodePlaces(
      await rootBundle.loadString('assets/data/published_places.json'),
    );
    final hilla = _decodePlaces(
      await rootBundle.loadString('assets/data/hilla_places.json'),
    ).where((place) => place.areaId.isEmpty);
    return (
      places: [...published, ...hilla],
      source: 'bundled ${published.length}',
    );
  }

  List<LocalPlace> _inActiveServiceAreas(List<LocalPlace> places) {
    if (!_offlineOnly) return places;
    return _iosAreas.filter(places);
  }

  /// Where the published places in search came from, for diagnostics.
  static String loadedSource = 'not loaded';

  Future<int> loadedCount() async => (await _ensureLoaded()).length;

  List<LocalPlace> _decodePlaces(String raw) {
    final data = jsonDecode(raw) as List<dynamic>;
    return data
        .map((item) => LocalPlace.fromJson(item as Map<String, dynamic>))
        .where(
          (place) =>
              place.lat != 0 && place.lon != 0 && place.nameAr.isNotEmpty,
        )
        .toList();
  }

  Future<void> replacePublished(List<LocalPlace> published) async {
    final current = await _ensureLoaded();
    final kept = current.where((place) => place.areaId.isEmpty);
    _places = [...published, ...kept];
  }

  Future<List<PlaceResult>> listAll({bool preferArabic = true}) async {
    final places = _inActiveServiceAreas(await _ensureLoaded());
    return places
        .map((place) => place.toPlaceResult(preferArabic: preferArabic))
        .toList()
      ..sort((a, b) => a.label.compareTo(b.label));
  }

  Future<List<PlaceResult>> filter(
    String query, {
    bool preferArabic = true,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return listAll(preferArabic: preferArabic);
    }
    return search(trimmed, acceptLanguage: preferArabic ? 'ar' : 'en');
  }

  Future<String> arabicNameNear({
    required String label,
    required double latitude,
    required double longitude,
  }) async {
    final places = await _ready();
    return arabicPlaceMatch(
      label: label,
      latitude: latitude,
      longitude: longitude,
      places: [
        for (final place in places)
          CatalogPlaceName(
            nameEn: place.nameEn,
            nameAr: place.nameAr,
            keywords: place.keywords,
            latitude: place.lat,
            longitude: place.lon,
          ),
      ],
    );
  }

  Future<LocalPlace?> nearest(
    LatLng point, {
    double maxMeters = 150,
    String? areaId,
  }) async {
    final places = await _ready();
    LocalPlace? best;
    var bestMeters = maxMeters;
    for (final place in places) {
      if (areaId != null && areaId.isNotEmpty && place.areaId != areaId) {
        continue;
      }
      final meters = const Distance().as(
        LengthUnit.Meter,
        point,
        LatLng(place.lat, place.lon),
      );
      if (meters <= bestMeters) {
        bestMeters = meters;
        best = place;
      }
    }
    return best;
  }

  Future<List<PlaceResult>> search(
    String query, {
    String acceptLanguage = 'en',
    String? areaId,
  }) async {
    final trimmed = query.trim();
    final minLength = _arabicScript.hasMatch(trimmed) ? 1 : 2;
    if (trimmed.length < minLength) {
      return const [];
    }

    final places = await _ready();
    final preferArabic = acceptLanguage.startsWith('ar');
    final scored = <({LocalPlace place, int score})>[];

    for (final place in places) {
      var score = _scorePlace(place, trimmed);
      if (score <= 0) continue;
      if (areaId != null && areaId.isNotEmpty && place.areaId == areaId) {
        score += 5;
      }
      scored.add((place: place, score: score));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    return scored
        .take(8)
        .map((entry) => entry.place.toPlaceResult(preferArabic: preferArabic))
        .toList();
  }

  int _scorePlace(LocalPlace place, String query) {
    var score = 0;
    final names = [place.nameEn, place.nameAr, ...place.keywords];
    for (final name in names) {
      final ranked = rankPlaceName(query, name);
      if (ranked > score) score = ranked;
    }
    return score;
  }

  static final RegExp _arabicScript = RegExp(r'[\u0600-\u06FF]');

  bool isWithinServiceArea(double lat, double lon) {
    return ServiceAreaCatalog.instance.isWithinAnyActiveArea(LatLng(lat, lon));
  }
}

class _IosPlaceAreas {
  _IosPlaceAreas(this._areas) {
    _areas.addListener(_update);
    _update();
  }

  final ServiceAreaCatalog _areas;
  final _known = <String>{};
  Set<String> _excluded = const {};

  void _update() {
    if (!_areas.hasSynced) return;
    _known.addAll(_areas.subsForDistrict(null).map((area) => area.id));
    _excluded = _known.difference({
      for (final area in _areas.activeSubs) area.id,
    });
  }

  List<LocalPlace> filter(List<LocalPlace> places) => _excluded.isEmpty
      ? places
      // Unknown area IDs can be legitimate when only the places DB is
      // available offline. Known archived/deleted areas must not reappear.
      : places.where((place) => !_excluded.contains(place.areaId)).toList();
}
