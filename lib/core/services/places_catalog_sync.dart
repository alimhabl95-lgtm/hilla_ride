import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/places_local_store.dart';

/// Published places stay in local storage and update when the admin catalog
/// changes. The first copy is a full read. Later changes read only places
/// edited since the previous sync, plus removals recorded on the catalog.
///
/// A failed sync leaves the previous cached copy in place. Search keeps
/// using that copy, or the file shipped with the app.
class PlacesCatalogSync {
  PlacesCatalogSync._();

  static Future<List<LocalPlace>?> readCache() async {
    try {
      final rows = await PlacesLocalStore.readRows();
      if (rows == null || rows.isEmpty) return null;
      return rows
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
      final local = await PlacesLocalStore.version();
      if (local == version) return;
      final removed = [
        for (final id in (remote.data()?['removedIds'] as List?) ?? const [])
            '$id',
      ];
      final syncedAt = DateTime.tryParse(await PlacesLocalStore.lastSyncIso() ?? '');
      final stale = syncedAt == null ||
          DateTime.now().toUtc().difference(syncedAt.toUtc()) >
              const Duration(days: 7);
      if (local == null || stale || removed.length >= 80) {
        await _replaceAll(version);
        return;
      }
      final changed = await _placesChangedSince(syncedAt);
      if (changed == null) {
        await _replaceAll(version);
        return;
      }
      await PlacesLocalStore.merge(version, changed, removed);
      LocalPlacesService.invalidate();
    } catch (_) {}
  }

  static Future<void> _replaceAll(int version) async {
    final rows = await _publishedPlaces();
    if (rows.isEmpty) return;
    await PlacesLocalStore.replace(version, rows);
    LocalPlacesService.invalidate();
  }

  static Future<List<Map<String, Object>>> _publishedPlaces() async {
    final snap = await FirebaseFirestore.instance
        .collection('places')
        .where('published', isEqualTo: true)
        .limit(2000)
        .get();
    return [
      for (final doc in snap.docs) _row(doc.data(), doc.id),
    ];
  }

  /// Returns null when the incremental query cannot run, so the caller
  /// downloads the published catalog instead.
  static Future<List<Map<String, Object>>?> _placesChangedSince(DateTime since) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('places')
          .where('published', isEqualTo: true)
          .where(
            'updatedAt',
            isGreaterThan: Timestamp.fromDate(since.toUtc()),
          )
          .orderBy('updatedAt')
          .limit(500)
          .get();
      return [
        for (final doc in snap.docs) _row(doc.data(), doc.id),
      ];
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object> _row(Map<String, dynamic> data, String id) {
    final aliases = (data['aliases'] as List?)?.map((item) => '$item') ?? const [];
    return {
      'id': id,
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
