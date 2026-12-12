import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/ios_places_snapshot.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/places_local_store.dart';

/// iOS verifies and replaces complete snapshots; other platforms keep the
/// existing incremental sync. In both cases search uses the local catalog.
class PlacesCatalogSync {
  PlacesCatalogSync._();

  /// Nearest local place used for a manually moved pin. Read from
  /// config/placesCatalog.pinMatchMeters when an administrator changes it.
  static int pinMatchMeters = 300;

  static StreamSubscription<User?>? _authSub;
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _catalogSub;
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _iosCatalogSub;
  static Future<void>? _inFlight;
  static DateTime? _checkedAt;
  static String? _iosUid;

  /// One version listener for the signed-in user.
  static void start() {
    _authSub ??= FirebaseAuth.instance.authStateChanges().listen((user) {
      if (usesOfflineSearch) {
        _setIosUser(user?.uid);
        unawaited(_iosRefresh.request());
        return;
      }
      _listen(user != null);
    });
  }

  /// Reattach the catalog listener when the app returns to the foreground.
  /// A publish made while the phone was locked is pulled without a restart.
  static Future<void> resume() async {
    start();
    if (usesOfflineSearch) {
      _setIosUser(FirebaseAuth.instance.currentUser?.uid);
      return _iosRefresh.request(restart: true);
    }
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

  static bool get usesOfflineSearch =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static DocumentReference<Map<String, dynamic>> get _manifestDoc =>
      FirebaseFirestore.instance.doc('config/placesCatalog');

  static void _setIosUser(String? uid) {
    if (_iosUid != uid) {
      _iosUid = uid;
      _iosRefresh.setEnabled(false);
      unawaited(_iosCatalogSub?.cancel());
      _iosCatalogSub = null;
      _iosRefresh.setEnabled(uid != null);
    }
    _ensureIosListener();
  }

  static void _ensureIosListener() {
    final uid = _iosUid;
    if (uid == null || _iosCatalogSub != null) return;
    late final StreamSubscription<DocumentSnapshot<Map<String, dynamic>>> sub;
    var awaitingServer = false;
    void disconnected() {
      if (!identical(_iosCatalogSub, sub)) return;
      _iosCatalogSub = null;
      // Share the bounded retry loop with server and disk failures.
      unawaited(_iosRefresh.request());
    }

    sub = _manifestDoc
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snap) {
            if (!identical(_iosCatalogSub, sub)) return;
            if (snap.metadata.isFromCache) {
              awaitingServer = true;
              return;
            }
            if (snap.metadata.hasPendingWrites) return;
            final reconnected = awaitingServer;
            awaitingServer = false;
            try {
              unawaited(_iosRefresh.observe(_iosManifest(snap.data())));
              if (reconnected) unawaited(_iosRefresh.request(restart: true));
            } on FormatException catch (error) {
              _lastError = '$error';
            }
          },
          onError: (Object error) {
            _lastError = _describeIosError(error);
            disconnected();
          },
          onDone: disconnected,
          cancelOnError: true,
        );
    _iosCatalogSub = sub;
  }

  static Future<List<LocalPlace>?> readCache() async {
    if (usesOfflineSearch) {
      final revision = _iosCacheRevision;
      try {
        final stored = await PlacesLocalStore.readIosSnapshot();
        if (revision == _iosCacheRevision && stored.rows != null) {
          _rememberIosRows(stored);
        }
      } catch (error) {
        _lastError = _describeIosError(error);
      }
      return _lastGoodIosRows?.map(LocalPlace.fromJson).toList();
    }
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
    if (usesOfflineSearch) {
      _setIosUser(FirebaseAuth.instance.currentUser?.uid);
      return _iosRefresh.request(restart: force);
    }
    final now = DateTime.now();
    if (!force &&
        catalog == null &&
        _checkedAt != null &&
        now.difference(_checkedAt!) < const Duration(seconds: 20)) {
      return _inFlight ?? Future<void>.value();
    }
    final run = (_inFlight ?? Future<void>.value()).then(
      (_) => _refresh(catalog),
    );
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
      final remote =
          catalog ??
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
      final syncedAt = DateTime.tryParse(
        await PlacesLocalStore.lastSyncIso() ?? '',
      );
      final stale =
          syncedAt == null ||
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

  static PlacesRows? _lastGoodIosRows;
  static int? _loadedIosVersion;
  static int _iosCacheRevision = 0;
  static int? _remoteVersion;
  static int? _expectedCount;
  static String _lastError = '';

  static final _iosRefresh = IosPlacesRefresh(
    readManifest: _readIosManifest,
    readPublished: _readIosPublished,
    readStore: () async {
      final stored = await PlacesLocalStore.readIosSnapshot();
      if (_lastGoodIosRows == null && stored.rows != null) {
        _rememberIosRows(stored);
        LocalPlacesService.invalidate();
      }
      return stored;
    },
    replaceStore: PlacesLocalStore.replaceIosSnapshot,
    onApplied: (stored, {required replaced}) {
      final changed =
          replaced ||
          _lastGoodIosRows == null ||
          _loadedIosVersion != stored.verifiedVersion ||
          _lastGoodIosRows!.length != stored.rows!.length;
      _rememberIosRows(stored);
      _lastError = '';
      if (changed) LocalPlacesService.invalidate();
    },
    onError: (error) => _lastError = _describeIosError(error),
  );

  static void _rememberIosRows(IosStoredPlaces stored) {
    _iosCacheRevision++;
    _lastGoodIosRows = stored.rows;
    _loadedIosVersion = stored.verifiedVersion;
  }

  static String _describeIosError(Object error) =>
      error is FirebaseException ? '${error.plugin}/${error.code}' : '$error';

  static IosPlacesManifest _iosManifest(Map<String, dynamic>? data) {
    final meters = data?['pinMatchMeters'];
    if (meters is num && meters >= 30 && meters <= 1000) {
      pinMatchMeters = meters.round();
    }
    final manifest = IosPlacesManifest.fromData(
      data,
      updatedAt: _updatedAt(data),
    );
    _remoteVersion = manifest.version;
    _expectedCount = manifest.count;
    return manifest;
  }

  static DateTime? _updatedAt(Map<String, dynamic>? data) {
    final raw = data?['updatedAt'];
    return raw is Timestamp ? raw.toDate().toUtc() : null;
  }

  static const _fromServer = GetOptions(source: Source.server);
  static const _serverTimeout = Duration(seconds: 15);

  static Future<IosPlacesManifest> _readIosManifest() async {
    _ensureIosListener();
    final snap = await _manifestDoc.get(_fromServer).timeout(_serverTimeout);
    if (snap.metadata.isFromCache || snap.metadata.hasPendingWrites) {
      throw StateError('Places manifest is not from the server');
    }
    return _iosManifest(snap.data());
  }

  static Future<List<IosPublishedPlace>> _readIosPublished() async {
    // Not ordered by updatedAt: that order excludes documents without it.
    // Do not request individual IDs; they may now be private or deleted.
    final snap = await FirebaseFirestore.instance
        .collection('places')
        .where('published', isEqualTo: true)
        .get(_fromServer)
        .timeout(_serverTimeout);
    if (snap.metadata.isFromCache || snap.metadata.hasPendingWrites) {
      throw StateError('Published Places snapshot is not from the server');
    }
    return [
      for (final doc in snap.docs)
        IosPublishedPlace(
          doc.id,
          doc.data(),
          updatedAt: _updatedAt(doc.data()),
        ),
    ];
  }

  /// Text shown in the iOS pin screen diagnostics.
  static Future<String> diagnosticsReport(
    LocalPlacesService places, {
    bool forceSync = false,
  }) async {
    if (forceSync) await refresh(force: true);
    final searchable = await places.loadedCount();
    final stored = usesOfflineSearch
        ? _lastGoodIosRows?.length
        : (await PlacesLocalStore.readRows())?.length;
    final saida = await places.search('شارع سعيدة', acceptLanguage: 'ar');
    final test = await places.search(
      'مكان اختبار المزامنة',
      acceptLanguage: 'ar',
    );
    bool found(List<PlaceResult> results, String name) =>
        results.any((place) => place.label.trim() == name);
    return [
      'places remote v$_remoteVersion published $_expectedCount',
      'stored v$_loadedIosVersion count $stored '
          'searchable $searchable source ${LocalPlacesService.loadedSource}',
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

  static Future<bool> _replaceAll(int version) async {
    final rows = await _publishedPlaces();
    if (rows.isEmpty) return false;
    await PlacesLocalStore.replace(version, rows);
    LocalPlacesService.invalidate();
    return true;
  }

  static Future<List<Map<String, Object>>> _publishedPlaces() async {
    final rows = <Map<String, Object>>[];
    QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
    while (rows.length < 8000) {
      var query = FirebaseFirestore.instance
          .collection('places')
          .where('published', isEqualTo: true)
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
  }

  /// Returns null when the incremental query cannot run, so the caller
  /// downloads the published catalog instead.
  static Future<({List<Map<String, Object>> rows, List<String> missing})>
  _rowsForChangedIds(List<String> ids, Set<String> already) async {
    final rows = <Map<String, Object>>[];
    final missing = <String>[];
    for (final id in ids.take(80)) {
      if (id.isEmpty || already.contains(id)) continue;
      final doc = await FirebaseFirestore.instance
          .collection('places')
          .doc(id)
          .get();
      final data = doc.data();
      if (!doc.exists || data == null || data['published'] != true) {
        missing.add(id);
        continue;
      }
      rows.add(_row(data, id));
    }
    return (rows: rows, missing: missing);
  }

  static Future<List<Map<String, Object>>?> _placesChangedSince(
    DateTime since,
  ) async {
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
    final aliases =
        (data['aliases'] as List?)?.map((item) => '$item') ?? const [];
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
