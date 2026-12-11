import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:hilla_ride/core/services/places_catalog_sync.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/utils/arabic_place_match.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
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
  LocalPlacesService();

  static List<LocalPlace>? _places;
  static Future<List<LocalPlace>>? _loadFuture;

  static void invalidate() {
    _places = null;
    _loadFuture = null;
  }

  Future<List<LocalPlace>> _ensureLoaded() {
    return _loadFuture ??= _loadPlaces();
  }

  Future<List<LocalPlace>> _loadPlaces() async {
    final hillaRaw = await rootBundle.loadString('assets/data/hilla_places.json');
    final publishedRaw =
        await rootBundle.loadString('assets/data/published_places.json');
    final hilla = _decodePlaces(hillaRaw).where((place) => place.areaId.isEmpty);
    final cached = await PlacesCatalogSync.readCache();
    final published = (cached != null && cached.isNotEmpty)
        ? cached
        : _decodePlaces(publishedRaw);
    _places = [...published, ...hilla];
    unawaited(PlacesCatalogSync.refresh());
    return _places!;
  }

  List<LocalPlace> _decodePlaces(String raw) {
    final data = jsonDecode(raw) as List<dynamic>;
    return data
        .map((item) => LocalPlace.fromJson(item as Map<String, dynamic>))
        .where((place) => place.lat != 0 && place.lon != 0 && place.nameAr.isNotEmpty)
        .toList();
  }

  Future<void> replacePublished(List<LocalPlace> published) async {
    final current = await _ensureLoaded();
    final kept = current.where((place) => place.areaId.isEmpty);
    _places = [...published, ...kept];
  }

  Future<List<PlaceResult>> listAll({bool preferArabic = true}) async {
    final places = await _ensureLoaded();
    return places
        .map((place) => place.toPlaceResult(preferArabic: preferArabic))
        .toList()
      ..sort((a, b) => a.label.compareTo(b.label));
  }

  Future<List<PlaceResult>> filter(String query, {bool preferArabic = true}) async {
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
    final places = await _ensureLoaded();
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
    final places = await _ensureLoaded();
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

    final normalizedQuery = _normalize(trimmed);

    final places = await _ensureLoaded();
    final preferArabic = acceptLanguage.startsWith('ar');
    final scored = <({LocalPlace place, int score})>[];

    for (final place in places) {
      if (areaId != null && areaId.isNotEmpty && place.areaId != areaId) {
        continue;
      }
      final score = _scorePlace(place, normalizedQuery);
      if (score > 0) {
        scored.add((place: place, score: score));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    return scored
        .take(8)
        .map((entry) => entry.place.toPlaceResult(preferArabic: preferArabic))
        .toList();
  }

  int _scorePlace(LocalPlace place, String query) {
    var score = 0;
    final names = [
      _normalize(place.nameEn),
      _normalize(place.nameAr),
      ...place.keywords.map(_normalize),
    ];

    for (final name in names) {
      if (_normalize(name) == query) {
        score = maxScore(score, 100);
      } else if (_normalize(name).startsWith(query)) {
        score = maxScore(score, 80);
      } else if (query.startsWith(_normalize(name)) && name.length >= 2) {
        score = maxScore(score, 70);
      } else if (_containsIgnoreCase(name, query)) {
        score = maxScore(score, 60);
      }
    }

    return score;
  }

  int maxScore(int current, int candidate) => candidate > current ? candidate : current;

  String _normalize(String value) {
    return value
        .trim()
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');
  }

  bool _containsIgnoreCase(String haystack, String needle) {
    if (_arabicScript.hasMatch(needle)) {
      return _normalize(haystack).contains(_normalize(needle));
    }
    return haystack.toLowerCase().contains(needle.toLowerCase());
  }

  static final RegExp _arabicScript = RegExp(r'[\u0600-\u06FF]');

  bool isWithinServiceArea(double lat, double lon) {
    return ServiceAreaCatalog.instance.isWithinAnyActiveArea(LatLng(lat, lon));
  }
}
