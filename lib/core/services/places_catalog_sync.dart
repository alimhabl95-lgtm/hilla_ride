import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/places_local_store.dart';
import 'package:hilla_ride/core/services/places_sync_plan.dart';

/// Published places stay in local storage and update when the admin catalog
/// changes. The first copy is a full read. Later changes read only places
/// edited since the previous sync, plus removals recorded on the catalog.
///
/// A failed sync leaves the previous cached copy in place. Search keeps
/// using that copy, or the file shipped with the app.
class PlacesCatalogSync {
  PlacesCatalogSync._();

  /// Nearest local place used for a manually moved pin. Read from
  /// config/placesCatalog.pinMatchMeters when an administrator changes it.
  static int pinMatchMeters = 300;

  static StreamSubscription<User?>? _authSub;
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _catalogSub;
  static Future<void>? _inFlight;
  static DateTime? _checkedAt;

  /// One listener for the signed-in user. A publish, edit, delete, or
  /// unpublish updates the catalog document and this pulls only that change.
  static void start() {
    _authSub ??= FirebaseAuth.instance.authStateChanges().listen((user) {
      _listen(user != null);
    });
  }

  /// Reattach the catalog listener when the app returns to the foreground.
  /// A publish made while the phone was locked is pulled without a restart.
  static Future<void> resume() async {
    start();
    _listen(FirebaseAuth.instance.currentUser != null);
    await refresh(force: true);
  }

  static void _listen(bool signedIn) {
    unawaited(_catalogSub?.cancel());
    _catalogSub = null;
    if (!signedIn) return;
    _catalogSub = FirebaseFirestore.instance
        .doc('config/placesCatalog')
        .snapshots()
        .listen(
          (snap) => unawaited(refresh(catalog: snap, force: true)),
          onError: (_) {},
        );
  }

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

  static Future<void> refresh({
    DocumentSnapshot<Map<String, dynamic>>? catalog,
    bool force = false,
  }) {
    final now = DateTime.now();
    if (!force &&
        catalog == null &&
        _checkedAt != null &&
        now.difference(_checkedAt!) < const Duration(seconds: 20)) {
      return _inFlight ?? Future<void>.value();
    }
    final run = (_inFlight ?? Future<void>.value()).then((_) => _refresh(catalog));
    late final Future<void> tracked;
    tracked = run.whenComplete(() {
      _checkedAt = DateTime.now();
      if (identical(_inFlight, tracked)) _inFlight = null;
    });
    _inFlight = tracked;
    return run;
  }

  static Future<void> _refresh(
    DocumentSnapshot<Map<String, dynamic>>? catalog,
  ) async {
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final remote = catalog ??
          await FirebaseFirestore.instance.doc('config/placesCatalog').get();
      final data = remote.data();
      if (data == null) return;
      final meters = data['pinMatchMeters'];
      if (meters is num && meters >= 30 && meters <= 1000) {
        pinMatchMeters = meters.round();
      }
      final version = (data['version'] as num?)?.toInt() ?? 0;
      if (version <= 0) return;
      final expected = (data['publishedCount'] as num?)?.toInt();
      final local = await PlacesLocalStore.version();
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        await _refreshIos(
          version: version,
          expected: expected,
          local: local,
          data: data,
        );
        return;
      }
      if (local == version) {
        await _repairCount(version, expected);
        return;
      }
      final removed = [
        for (final id in (data['removedIds'] as List?) ?? const []) '$id',
      ];
      final changedIds = [
        for (final id in (data['changedIds'] as List?) ?? const []) '$id',
      ];
      final syncedAt = DateTime.tryParse(await PlacesLocalStore.lastSyncIso() ?? '');
      final stale = syncedAt == null ||
          DateTime.now().toUtc().difference(syncedAt.toUtc()) >
              const Duration(days: 7);
      if (local == null || stale || removed.length >= 80) {
        await _replaceAll(version);
        return;
      }
      final since = _cursor(syncedAt);
      final changed = await _placesChangedSince(since);
      if (changed == null) {
        await _replaceAll(version);
        return;
      }
      final known = {for (final row in changed) '${row['id']}'};
      final extra = await _rowsForChangedIds(changedIds, known);
      await PlacesLocalStore.merge(
        version,
        [...changed, ...extra.rows],
        [...removed, ...extra.missing],
      );
      LocalPlacesService.invalidate();
      await _repairCount(version, expected);
    } catch (_) {}
  }

  /// A phone clock that is ahead of the server used to skip a new place and
  /// then mark the catalog as already synced. Look back a few minutes, and
  /// never start the cursor in the future.
  static DateTime _cursor(DateTime syncedAt) {
    final now = DateTime.now().toUtc();
    var since = syncedAt.toUtc().subtract(const Duration(minutes: 3));
    final latest = now.subtract(const Duration(minutes: 3));
    if (since.isAfter(latest)) since = latest;
    return since;
  }

  static Future<void> _repairCount(int version, int? expected) async {
    if (expected == null || expected <= 0) return;
    final rows = await PlacesLocalStore.readRows();
    if ((rows?.length ?? 0) == expected) return;
    await _replaceAll(version);
  }

  /// iOS must not stop after one failed ordered query. That failure used to
  /// leave the bundled catalog in place, and شارع سعيدة is not in that file.
  static Future<void> _refreshIos({
    required int version,
    required int? expected,
    required int? local,
    required Map<String, dynamic> data,
  }) async {
    final full = await PlacesLocalStore.fullSyncVersion();
    final localCount = (await PlacesLocalStore.readRows())?.length ?? 0;
    final plan = planIosPlaceSync(
      localVersion: local,
      remoteVersion: version,
      completedFullVersion: full,
      localCount: localCount,
      expectedCount: expected,
    );
    if (!plan.fullReplace && !plan.mergeChanges) return;

    if (plan.fullReplace) {
      final replaced = await _replaceFromServer(version);
      if (replaced && await _iosCatalogComplete(expected)) {
        await PlacesLocalStore.markFullSync(version);
        return;
      }
    }

    final removed = [
      for (final id in (data['removedIds'] as List?) ?? const []) '$id',
    ];
    final changedIds = [
      for (final id in (data['changedIds'] as List?) ?? const []) '$id',
    ];
    final extra = await _rowsForChangedIds(changedIds, const {});
    if (extra.rows.isNotEmpty ||
        removed.isNotEmpty ||
        extra.missing.isNotEmpty) {
      await PlacesLocalStore.merge(
        version,
        extra.rows,
        [...removed, ...extra.missing],
      );
      LocalPlacesService.invalidate();
    }
    if (local != version) {
      final syncedAt =
          DateTime.tryParse(await PlacesLocalStore.lastSyncIso() ?? '');
      if (syncedAt != null) {
        final changed = await _placesChangedSince(_cursor(syncedAt));
        if (changed != null && changed.isNotEmpty) {
          await PlacesLocalStore.merge(version, changed, const []);
          LocalPlacesService.invalidate();
        }
      }
    }
    if (await _iosCatalogComplete(expected)) {
      await PlacesLocalStore.markFullSync(version);
    }
  }

  static Future<bool> _iosCatalogComplete(int? expected) async {
    if (expected == null || expected <= 0) return true;
    final count = (await PlacesLocalStore.readRows())?.length ?? 0;
    return count == expected;
  }

  /// Server read, without the ordered page cursor. A cursor failure used to
  /// abort the whole iOS sync.
  static Future<bool> _replaceFromServer(int version) async {
    final rows = await _iosPublishedRows();
    if (rows.isEmpty) return false;
    try {
      await PlacesLocalStore.replace(version, rows);
      LocalPlacesService.invalidate();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Map<String, Object>>> _iosPublishedRows() async {
    try {
      final rows = await _allPublishedFromServer();
      if (rows.isNotEmpty) return rows;
    } catch (_) {}
    try {
      return await _publishedPlaces(fromServer: true);
    } catch (_) {
      return const [];
    }
  }

  static Future<List<Map<String, Object>>> _allPublishedFromServer() async {
    final snap = await FirebaseFirestore.instance
        .collection('places')
        .where('published', isEqualTo: true)
        .get(const GetOptions(source: Source.server));
    return [
      for (final doc in snap.docs) _row(doc.data(), doc.id),
    ];
  }

  static Future<bool> _replaceAll(int version) async {
    final rows = await _publishedPlaces();
    if (rows.isEmpty) return false;
    await PlacesLocalStore.replace(version, rows);
    LocalPlacesService.invalidate();
    return true;
  }

  static Future<List<Map<String, Object>>> _publishedPlaces({
    bool fromServer = false,
  }) async {
    final rows = <Map<String, Object>>[];
    QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
    while (rows.length < 8000) {
      var query = FirebaseFirestore.instance
          .collection('places')
          .where('published', isEqualTo: true)
          .orderBy('updatedAt')
          .limit(500);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final snap = fromServer
          ? await query.get(const GetOptions(source: Source.server))
          : await query.get();
      for (final doc in snap.docs) {
        rows.add(_row(doc.data(), doc.id));
      }
      if (snap.docs.length < 500) break;
      cursor = snap.docs.last;
    }
    return rows;
  }

  /// Returns null when the incremental query cannot run, so the caller
  /// downloads the published catalog instead.
  static Future<({List<Map<String, Object>> rows, List<String> missing})>
      _rowsForChangedIds(List<String> ids, Set<String> already) async {
    final rows = <Map<String, Object>>[];
    final missing = <String>[];
    for (final id in ids.take(80)) {
      if (id.isEmpty || already.contains(id)) continue;
      final doc = await FirebaseFirestore.instance.collection('places').doc(id).get();
      final data = doc.data();
      if (!doc.exists || data == null || data['published'] != true) {
        missing.add(id);
        continue;
      }
      rows.add(_row(data, id));
    }
    return (rows: rows, missing: missing);
  }

  static Future<List<Map<String, Object>>?> _placesChangedSince(DateTime since) async {
    try {
      final rows = <Map<String, Object>>[];
      QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
      while (rows.length < 8000) {
        var query = FirebaseFirestore.instance
            .collection('places')
            .where('published', isEqualTo: true)
            .where(
              'updatedAt',
              isGreaterThan: Timestamp.fromDate(since.toUtc()),
            )
            .orderBy('updatedAt')
            .limit(500);
        if (cursor != null) query = query.startAfterDocument(cursor);
        final snap = await query.get();
        for (final doc in snap.docs) {
          rows.add(_row(doc.data(), doc.id));
        }
        if (snap.docs.length < 500) break;
        cursor = snap.docs.last;
      }
      return rows;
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
