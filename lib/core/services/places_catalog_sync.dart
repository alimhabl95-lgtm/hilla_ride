import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/models/app_models.dart';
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
      final rows = _memoryRows ?? await PlacesLocalStore.readRows();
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
      if (_ios) {
        _remoteVersion = version;
        _expectedCount = expected;
        await _refreshIos(
          version: version,
          expected: expected,
          local: await _safe(PlacesLocalStore.version, null),
          data: data,
        );
        return;
      }
      final local = await PlacesLocalStore.version();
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
    } catch (error) {
      if (_ios) _lastError = '$error';
    }
  }

  static bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Places downloaded on iOS when local storage cannot be written. Search
  /// uses them instead of the copy shipped inside the app.
  static List<Map<String, Object>>? _memoryRows;
  static int? _remoteVersion;
  static int? _expectedCount;
  static String _lastError = '';
  static String _lastAction = '';
  static int _lastDownloaded = 0;
  static DateTime? _lastSyncAt;

  static Future<T> _safe<T>(Future<T> Function() run, T fallback) async {
    try {
      return await run();
    } catch (error) {
      _lastError = '$error';
      return fallback;
    }
  }

  static Future<int> _storedCount() async =>
      (await _safe(PlacesLocalStore.readRows, null))?.length ?? 0;

  /// Text shown in the iOS pin screen diagnostics.
  static Future<String> diagnosticsReport(
    LocalPlacesService places, {
    bool forceSync = false,
  }) async {
    if (forceSync) await refresh(force: true);
    final stored = await _storedCount();
    final searchable = await places.loadedCount();
    final saida = await places.search('شارع سعيدة', acceptLanguage: 'ar');
    final test = await places.search('مكان اختبار المزامنة', acceptLanguage: 'ar');
    bool found(List<PlaceResult> results, String name) =>
        results.any((place) => place.label.trim() == name);
    return [
      'places remote v$_remoteVersion published $_expectedCount',
      'stored $stored memory ${_memoryRows?.length ?? 0} '
          'searchable $searchable source ${LocalPlacesService.loadedSource}',
      'last $_lastAction downloaded $_lastDownloaded '
          'at ${_lastSyncAt?.toIso8601String() ?? '-'}',
      'شارع سعيدة ${found(saida, 'شارع سعيدة') ? 'FOUND' : 'MISSING'} · '
          'مكان اختبار المزامنة '
          '${found(test, 'مكان اختبار المزامنة') ? 'FOUND' : 'MISSING'}',
      if (_lastError.isNotEmpty) 'error $_lastError',
    ].join('\n');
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
    final memory = _memoryRows;
    final full = memory != null
        ? _memoryFullVersion
        : await _safe(PlacesLocalStore.fullSyncVersion, null);
    final localVersion = memory != null ? _memoryVersion : local;
    final localCount = memory?.length ?? await _storedCount();
    final plan = planIosPlaceSync(
      localVersion: localVersion,
      remoteVersion: version,
      completedFullVersion: full,
      localCount: localCount,
      expectedCount: expected,
    );
    if (!plan.fullReplace && !plan.mergeChanges) {
      _lastAction = 'current';
      return;
    }

    if (plan.fullReplace) {
      final replaced = await _replaceFromServer(version);
      if (replaced && await _iosCatalogComplete(expected)) {
        await _iosMarkFull(version);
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
    _lastAction = 'merge';
    _lastDownloaded = extra.rows.length;
    _lastSyncAt = DateTime.now();
    await _iosMerge(version, extra.rows, [...removed, ...extra.missing]);
    if (await _iosCatalogComplete(expected)) {
      await _iosMarkFull(version);
    }
  }

  static int? _memoryVersion;
  static int? _memoryFullVersion;

  static Future<void> _iosMerge(
    int version,
    List<Map<String, Object>> upserts,
    List<String> removedIds,
  ) async {
    final memory = _memoryRows;
    if (memory == null) {
      try {
        await PlacesLocalStore.merge(version, upserts, removedIds);
        LocalPlacesService.invalidate();
        return;
      } catch (error) {
        _lastError = '$error';
        return;
      }
    }
    final drop = {...removedIds, for (final row in upserts) '${row['id']}'};
    _memoryRows = [
      for (final row in memory)
        if (!drop.contains('${row['id']}')) row,
      ...upserts,
    ];
    _memoryVersion = version;
    LocalPlacesService.invalidate();
  }

  static Future<void> _iosMarkFull(int version) async {
    if (_memoryRows != null) {
      _memoryFullVersion = version;
      return;
    }
    await _safe(() => PlacesLocalStore.markFullSync(version), null);
  }

  static Future<bool> _iosCatalogComplete(int? expected) async {
    if (expected == null || expected <= 0) return true;
    final count = _memoryRows?.length ?? await _storedCount();
    return count == expected;
  }

  /// Server read, without the ordered page cursor. When the phone cannot
  /// write local storage the download is kept in memory, so search still
  /// uses the server copy and not the file shipped inside the app.
  static Future<bool> _replaceFromServer(int version) async {
    final rows = await _iosPublishedRows();
    _lastAction = 'full';
    _lastDownloaded = rows.length;
    _lastSyncAt = DateTime.now();
    if (rows.isEmpty) return false;
    try {
      await PlacesLocalStore.replace(version, rows);
      final stored = await _storedCount();
      if (stored != rows.length) {
        throw StateError('stored $stored of ${rows.length} places');
      }
      _memoryRows = null;
    } catch (error) {
      _lastError = '$error';
      _memoryRows = rows;
      _memoryVersion = version;
    }
    LocalPlacesService.invalidate();
    return true;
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
