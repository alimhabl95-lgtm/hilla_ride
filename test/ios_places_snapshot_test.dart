import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/ios_places_snapshot.dart';

IosPlacesManifest _manifest(int version, int count, {DateTime? updatedAt}) =>
    IosPlacesManifest.fromData({
      'version': version,
      'publishedCount': count,
    }, updatedAt: updatedAt);

IosPublishedPlace _place(
  String id, {
  String name = 'شارع سعيدة',
  String area = 'shumali',
  bool published = true,
  num latitude = 32.323333080134,
  DateTime? updatedAt,
}) => IosPublishedPlace(id, {
  'published': published,
  'nameAr': name,
  'nameEn': 'Saida Street',
  'aliases': ['Saeeda', 'سعيده'],
  'lat': latitude,
  'lng': 44.91332687348492,
  'areaId': area,
}, updatedAt: updatedAt);

class _Rig {
  _Rig({List<Duration> retryDelays = const []}) {
    sync = IosPlacesRefresh(
      readManifest: () async {
        manifestReads++;
        if (serverError) throw StateError('offline');
        return manifest;
      },
      readPublished: () async {
        downloads++;
        return download == null ? published : await download!.future;
      },
      readStore: () async => store,
      replaceStore: (snapshot) async {
        if (diskError) throw StateError('SQLite write failed');
        writes++;
        store = (
          verifiedVersion: snapshot.manifest.version,
          publishedAt: snapshot.manifest.updatedAt,
          rows: snapshot.rows,
        );
      },
      onApplied: (stored, {required replaced}) => applied.add(stored),
      onError: errors.add,
      retryDelays: retryDelays,
    )..setEnabled(true);
  }

  late final IosPlacesRefresh sync;
  final errors = <Object>[];
  final applied = <IosStoredPlaces>[];
  var manifest = _manifest(2, 1);
  var published = [_place('old-id')];
  IosStoredPlaces store = (
    verifiedVersion: null,
    publishedAt: null,
    rows: null,
  );
  var manifestReads = 0;
  var downloads = 0;
  var writes = 0;
  var serverError = false;
  var diskError = false;
  Completer<List<IosPublishedPlace>>? download;
}

void main() {
  test('only explicit integral versions and counts define completeness', () {
    expect(_manifest(1, 0).count, 0);
    for (final data in [
      null,
      {'version': 1},
      {'version': 0, 'publishedCount': 0},
      {'version': 1, 'publishedCount': -1},
      {'version': 1, 'publishedCount': 0.5},
    ]) {
      expect(() => IosPlacesManifest.fromData(data), throwsFormatException);
    }
  });

  test('rejects short, excessive, duplicate, private and corrupt results', () {
    expect(() => IosPlacesSnapshot(_manifest(2, 1), []), throwsStateError);
    expect(
      () => IosPlacesSnapshot(_manifest(2, 0), [_place('extra')]),
      throwsStateError,
    );
    for (final rows in [
      [_place('duplicate'), _place('duplicate')],
      [_place('private', published: false)],
      [_place('invalid', latitude: double.nan)],
      [_place('off-earth', latitude: 91)],
    ]) {
      expect(
        () => IosPlacesSnapshot(_manifest(2, rows.length), rows),
        throwsFormatException,
      );
    }
    final publishedAt = DateTime.utc(2026, 12, 12);
    expect(
      () => IosPlacesSnapshot(_manifest(2, 1, updatedAt: publishedAt), [
        _place('newer', updatedAt: publishedAt.add(const Duration(seconds: 1))),
      ]),
      throwsStateError,
    );
  });

  test(
    'upgrades a legacy copy, replaces changed and removed rows, then empties',
    () async {
      final rig = _Rig();
      rig.store = (
        verifiedVersion: null,
        publishedAt: null,
        rows: [_place('legacy').toRow()],
      );
      await rig.sync.request();
      expect(rig.store.verifiedVersion, 2);
      expect(rig.store.rows!.single['id'], 'old-id');
      final afterFirstSync = rig.manifestReads;
      await rig.sync.observe(rig.manifest);
      expect(rig.manifestReads, afterFirstSync);
      await rig.sync.request(restart: true);
      expect(rig.downloads, 1);

      rig.manifest = _manifest(3, 1);
      rig.published = [_place('new-id', area: 'changed-area')];
      await rig.sync.observe(rig.manifest);
      expect(rig.store.verifiedVersion, 3);
      expect(rig.store.rows!.single['id'], 'new-id');
      expect(rig.store.rows!.single['areaId'], 'changed-area');
      expect(rig.store.rows!.single['lat'], 32.323333080134);
      expect(rig.store.rows!.single['lon'], 44.91332687348492);

      rig.manifest = _manifest(4, 0);
      rig.published = [];
      await rig.sync.observe(rig.manifest);
      expect(rig.store.verifiedVersion, 4);
      expect(rig.store.rows, isEmpty);
      await rig.sync.request();
      expect(rig.writes, 3);
      expect(rig.downloads, 3);
    },
  );

  test(
    'short downloads and write errors preserve the last committed version',
    () async {
      final rig = _Rig();
      await rig.sync.request();
      final previous = rig.store;

      rig.manifest = _manifest(3, 2);
      await rig.sync.observe(rig.manifest);
      expect(rig.store, previous);
      expect(rig.applied, hasLength(1));

      rig.published = [_place('a'), _place('b')];
      rig.diskError = true;
      await rig.sync.request(restart: true);
      expect(rig.store, previous);
      expect(rig.applied, hasLength(1));

      rig.diskError = false;
      await rig.sync.request(restart: true);
      expect(rig.store.verifiedVersion, 3);
      expect(rig.store.rows, hasLength(2));
      expect(rig.errors, hasLength(2));
    },
  );

  test('coalesces requests and rejects an intervening publication', () async {
    final rig = _Rig();
    rig.download = Completer();
    final first = rig.sync.request();
    expect(rig.sync.request(), same(first));
    await Future<void>.delayed(Duration.zero);
    expect(rig.downloads, 1);

    rig.manifest = _manifest(3, 1);
    rig.download!.complete([_place('old-id')]);
    rig.download = null;
    rig.published = [_place('current')];
    unawaited(rig.sync.observe(rig.manifest));
    await first;
    await rig.sync.request();
    expect(rig.errors, hasLength(1));
    expect(rig.writes, 1);
    expect(rig.store.verifiedVersion, 3);
    expect(rig.store.rows!.single['id'], 'current');
  });

  test('never downgrades a verified offline store', () async {
    final rig = _Rig();
    rig.store = (
      verifiedVersion: 3,
      publishedAt: null,
      rows: [_place('newer').toRow()],
    );
    await rig.sync.request();
    expect(rig.writes, 0);
    expect(rig.downloads, 0);
    expect(rig.store.verifiedVersion, 3);
  });

  test('an edit with the same version and count is not skipped', () async {
    final rig = _Rig();
    final firstPublication = DateTime.utc(2026, 12, 12);
    rig.manifest = _manifest(2, 1, updatedAt: firstPublication);
    await rig.sync.request();

    final secondPublication = firstPublication.add(const Duration(seconds: 1));
    rig.manifest = _manifest(2, 1, updatedAt: secondPublication);
    rig.published = [_place('old-id', name: 'اسم جديد')];
    await rig.sync.observe(rig.manifest);
    expect(rig.store.verifiedVersion, 2);
    expect(rig.store.publishedAt, secondPublication);
    expect(rig.store.rows!.single['nameAr'], 'اسم جديد');
    expect(rig.writes, 2);
  });

  testWidgets('retries with a finite backoff and restarts on foreground', (
    tester,
  ) async {
    final rig = _Rig(
      retryDelays: const [Duration(seconds: 1), Duration(seconds: 2)],
    )..serverError = true;

    await rig.sync.request();
    for (var i = 0; i < 10; i++) {
      await rig.sync.request(restart: true);
    }
    expect(rig.manifestReads, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(rig.manifestReads, 2);
    await tester.pump(const Duration(seconds: 1));
    expect(rig.manifestReads, 2);
    await tester.pump(const Duration(seconds: 1));
    expect(rig.manifestReads, 3);
    await tester.pump(const Duration(minutes: 5));
    expect(rig.manifestReads, 3);

    rig.serverError = false;
    await rig.sync.request(restart: true);
    expect(rig.store.verifiedVersion, 2);
    expect(rig.writes, 1);
  });

  testWidgets('sign-out cancels retry and in-flight work cannot apply', (
    tester,
  ) async {
    final rig = _Rig(retryDelays: const [Duration(seconds: 1)]);
    rig.download = Completer();
    final first = rig.sync.request();
    await tester.pump();
    expect(rig.downloads, 1);
    rig.sync.setEnabled(false);
    rig.download!.complete([_place('old-id')]);
    await first;
    expect(rig.writes, 0);

    rig.sync.setEnabled(true);
    rig.serverError = true;
    await rig.sync.request();
    rig.sync.setEnabled(false);
    await tester.pump(const Duration(seconds: 3));
    expect(rig.manifestReads, 2);
  });
}
