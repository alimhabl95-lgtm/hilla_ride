import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/ios_places_snapshot.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/places_local_store_io.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite/sqflite.dart';

const _latitude = 32.323333080134;
const _longitude = 44.91332687348492;

const _saida = IosPublishedPlace('fixture-saida', {
  'published': true,
  'nameAr': 'شارع سعيدة',
  'nameEn': 'Saida Street',
  'aliases': ['Saeeda', 'سعيده'],
  'lat': _latitude,
  'lng': _longitude,
  'areaId': 'fixture-subdistrict',
});

IosPlacesSnapshot _snapshot(int version, List<IosPublishedPlace> places) =>
    IosPlacesSnapshot(
      IosPlacesManifest.fromData({
        'version': version,
        'publishedCount': places.length,
      }),
      places,
    );

Future<T> _wait<T>(Future<T> work) => work.timeout(const Duration(seconds: 30));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'iOS SQLite keeps a legacy catalog searchable across schema upgrade',
    (_) async {
      final path =
          '${await _wait(getDatabasesPath())}/'
          'ios_places_legacy_${DateTime.now().microsecondsSinceEpoch}.db';
      final store = IosPlacesSqliteStore(databasePath: path);
      addTearDown(() async {
        await _wait(store.close());
        await _wait(deleteDatabase(path));
      });
      final legacy = await _wait(
        openDatabase(
          path,
          version: 1,
          onCreate: (db, _) async {
            await db.execute('''
            CREATE TABLE places (
              id INTEGER PRIMARY KEY,
              name_ar TEXT NOT NULL,
              name_en TEXT NOT NULL,
              keywords TEXT NOT NULL,
              lat REAL NOT NULL,
              lon REAL NOT NULL,
              area_id TEXT NOT NULL
            )
          ''');
            await db.execute(
              'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
            );
            await db.insert('places', {
              'id': 42,
              'name_ar': 'شارع سعيدة',
              'name_en': 'Saida Street',
              'keywords': '[]',
              'lat': _latitude,
              'lon': _longitude,
              'area_id': 'fixture-subdistrict',
            });
            await db.insert('meta', {'key': 'version', 'value': '1'});
          },
        ),
      );
      await _wait(legacy.close());

      final migrated = await _wait(store.readSnapshot());
      expect(migrated.verifiedVersion, isNull);
      expect(migrated.rows!.single['nameAr'], 'شارع سعيدة');
      expect(migrated.rows!.single['lat'], _latitude);
      await _wait(store.replaceSnapshot(_snapshot(2, [_saida])));
      expect((await _wait(store.readSnapshot())).verifiedVersion, 2);
    },
    skip: !Platform.isIOS,
  );

  testWidgets(
    'iOS SQLite rolls back failed replacement and reopens the last good catalog',
    (_) async {
      final path =
          '${await _wait(getDatabasesPath())}/'
          'ios_places_fixture_${DateTime.now().microsecondsSinceEpoch}.db';
      final store = IosPlacesSqliteStore(databasePath: path);
      addTearDown(() async {
        await _wait(store.close());
        await _wait(deleteDatabase(path));
      });

      expect((await _wait(store.readSnapshot())).rows, isNull);
      await _wait(store.replaceSnapshot(_snapshot(1, [_saida])));

      // Abort a new insert after the transaction's delete has already run.
      // The public store path still has to preserve all rows and metadata.
      final database = await _wait(openDatabase(path));
      await _wait(
        database.execute('''
        CREATE TRIGGER reject_fixture_insert BEFORE INSERT ON places
        BEGIN SELECT RAISE(ABORT, 'fixture write failure'); END
      '''),
      );
      await expectLater(
        _wait(store.replaceSnapshot(_snapshot(2, [_saida]))),
        throwsA(isA<DatabaseException>()),
      );
      await _wait(database.execute('DROP TRIGGER reject_fixture_insert'));
      await _wait(store.close());
      final previous = await _wait(store.readSnapshot());
      expect(previous.verifiedVersion, 1);
      expect(previous.rows!.single['id'], 'fixture-saida');

      final places = LocalPlacesService.iosFixture(() async {
        final snapshot = await store.readSnapshot();
        return snapshot.rows?.map(LocalPlace.fromJson).toList();
      });
      final arabic = await _wait(places.search('سعيده', acceptLanguage: 'ar'));
      final english = await _wait(
        places.search('saeeda', acceptLanguage: 'en'),
      );
      expect(arabic.single.label, 'شارع سعيدة');
      expect(english.single.label, 'Saida Street');
      expect(arabic.single.latitude, _latitude);
      expect(arabic.single.longitude, _longitude);

      await _wait(store.replaceSnapshot(_snapshot(3, [])));
      await _wait(store.close());
      final empty = await _wait(store.readSnapshot());
      expect(empty.verifiedVersion, 3);
      expect(empty.rows, isEmpty);
      final afterRemoval = LocalPlacesService.iosFixture(() async {
        final snapshot = await store.readSnapshot();
        return snapshot.rows?.map(LocalPlace.fromJson).toList();
      });
      expect(await _wait(afterRemoval.listAll()), isEmpty);
      expect(LocalPlacesService.loadedSource, 'synced 0');
    },
    skip: !Platform.isIOS,
  );
}
