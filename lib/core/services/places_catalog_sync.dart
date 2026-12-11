import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Downloads published places when the admin catalog version changes.
///
/// A failed sync leaves the previous cached copy in place. Search keeps
/// using that copy, or the file shipped with the app.
class PlacesCatalogSync {
  PlacesCatalogSync._();

  static const _versionKey = 'places_catalog_version';
  static const _cacheKey = 'places_catalog_json';

  static Future<List<LocalPlace>?> readCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List || decoded.isEmpty) return null;
      return decoded
          .whereType<Map>()
          .map((item) => LocalPlace.fromJson(Map<String, dynamic>.from(item)))
          .where((place) => place.nameAr.isNotEmpty)
          .toList();
    } catch (_) {
      return null;
    }
  }

  static Future<void> refresh() async {
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final remote = await FirebaseFirestore.instance
          .doc('config/placesCatalog')
          .get();
      final version = (remote.data()?['version'] as num?)?.toInt() ?? 0;
      if (version <= 0) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getInt(_versionKey) == version) return;
      final snap = await FirebaseFirestore.instance
          .collection('places')
          .where('published', isEqualTo: true)
          .limit(2000)
          .get();
      final rows = [
        for (final doc in snap.docs) _row(doc.data()),
      ];
      if (rows.isEmpty) return;
      await prefs.setString(_cacheKey, jsonEncode(rows));
      await prefs.setInt(_versionKey, version);
      LocalPlacesService.invalidate();
    } catch (_) {}
  }

  static Map<String, Object> _row(Map<String, dynamic> data) {
    final aliases = (data['aliases'] as List?)?.map((item) => '$item') ?? const [];
    return {
      'nameAr': '${data['nameAr'] ?? ''}',
      'nameEn': '${data['nameEn'] ?? data['nameAr'] ?? ''}',
      'keywords': [
        '${data['nameAr'] ?? ''}',
        '${data['nameEn'] ?? ''}',
        ...aliases,
        '${data['category'] ?? ''}',
      ],
      'lat': (data['lat'] as num?)?.toDouble() ?? 0,
      'lon': (data['lng'] as num?)?.toDouble() ?? 0,
      'areaId': '${data['areaId'] ?? ''}',
    };
  }
}
