import 'dart:convert';
import 'dart:io';

import 'package:hilla_ride/core/services/ios_places_snapshot.dart';
import 'package:sqflite/sqflite.dart';

class PlacesLocalStore {
  static final _store = IosPlacesSqliteStore(
    preserveLegacyOnUpgrade: Platform.isIOS,
  );
  static Future<Database> _database() => _store._database();

  static Future<IosStoredPlaces> readIosSnapshot() => _store.readSnapshot();
  static Future<void> replaceIosSnapshot(IosPlacesSnapshot snapshot) =>
      _store.replaceSnapshot(snapshot);

  static Future<int?> version() async {
    final db = await _database();
    final rows = await db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['version'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return int.tryParse('${rows.first['value']}');
  }

  static Future<String?> lastSyncIso() async {
    final db = await _database();
    final rows = await db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['synced_at'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return '${rows.first['value']}';
  }

  static Future<List<Map<String, Object>>?> readRows() async {
    try {
      final rows = await _readRows(await _database());
      return rows.isEmpty ? null : rows;
    } catch (_) {
      return null;
    }
  }

  static Future<PlacesRows> _readRows(DatabaseExecutor db) async => [
    for (final row in await db.query('places'))
      {
        'id': '${row['place_key']}',
        'nameAr': '${row['name_ar']}',
        'nameEn': '${row['name_en']}',
        'keywords': jsonDecode('${row['keywords']}'),
        'lat': (row['lat'] as num).toDouble(),
        'lon': (row['lon'] as num).toDouble(),
        'areaId': '${row['area_id']}',
      },
  ];

  static Future<void> replace(
    int version,
    List<Map<String, Object>> rows,
  ) async {
    final db = await _database();
    await db.transaction((txn) async {
      await txn.delete('places');
      for (final row in rows) {
        await txn.insert('places', _columns(row));
      }
      await _stamp(txn, version);
    });
  }

  /// Applies changed and removed places without replacing the whole catalog.
  static Future<void> merge(
    int version,
    List<Map<String, Object>> upserts,
    List<String> removedIds,
  ) async {
    final db = await _database();
    await db.transaction((txn) async {
      for (final id in removedIds) {
        await txn.delete('places', where: 'place_key = ?', whereArgs: [id]);
      }
      for (final row in upserts) {
        await txn.insert(
          'places',
          _columns(row),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await _stamp(txn, version);
    });
  }

  static Map<String, Object> _columns(Map<String, Object> row) {
    final key = '${row['id'] ?? ''}'.trim().isEmpty
        ? '${row['areaId']}|${row['nameAr']}|${row['lat']}|${row['lon']}'
        : '${row['id']}';
    return {
      'place_key': key,
      'name_ar': '${row['nameAr'] ?? ''}',
      'name_en': '${row['nameEn'] ?? ''}',
      'keywords': jsonEncode(row['keywords'] ?? const []),
      'lat': (row['lat'] as num?)?.toDouble() ?? 0,
      'lon': (row['lon'] as num?)?.toDouble() ?? 0,
      'area_id': '${row['areaId'] ?? ''}',
    };
  }

  static Future<void> _stamp(Transaction txn, int version) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await txn.insert('meta', {
      'key': 'version',
      'value': '$version',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await txn.insert('meta', {
      'key': 'synced_at',
      'value': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// The application and native fixture use the same schema and transactions.
class IosPlacesSqliteStore {
  IosPlacesSqliteStore({
    String? databasePath,
    this.preserveLegacyOnUpgrade = true,
  }) : _path = databasePath;

  final String? _path;
  final bool preserveLegacyOnUpgrade;
  Future<Database>? _opening;
  static const _fullVersion = 'ios_snapshot_version';
  static const _fullCount = 'ios_snapshot_count';
  static const _publishedAt = 'ios_snapshot_published_at';

  Future<Database> _database() => _opening ??= _open();

  Future<Database> _open() async {
    try {
      final path = _path ?? '${await getDatabasesPath()}/hello_places.db';
      return await openDatabase(
        path,
        version: 2,
        onCreate: (db, _) => _create(db),
        onUpgrade: (db, oldVersion, _) async {
          if (preserveLegacyOnUpgrade && oldVersion == 1) {
            await db.execute('ALTER TABLE places RENAME TO places_v1');
            await _createPlaces(db);
            await db.execute('''
              INSERT INTO places (place_key, name_ar, name_en, keywords,
                                  lat, lon, area_id)
              SELECT 'legacy:' || id, name_ar, name_en, keywords, lat, lon,
                     area_id FROM places_v1
            ''');
            await db.execute('DROP TABLE places_v1');
            return;
          }
          // Keep the existing Android schema/migration behavior.
          await db.execute('DROP TABLE IF EXISTS places');
          await db.execute('DROP TABLE IF EXISTS meta');
          await _create(db);
        },
      );
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  static Future<void> _create(Database db) async {
    await _createPlaces(db);
    await db.execute(
      'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
  }

  static Future<void> _createPlaces(Database db) async {
    await db.execute('''
      CREATE TABLE places (
        place_key TEXT PRIMARY KEY,
        name_ar TEXT NOT NULL,
        name_en TEXT NOT NULL,
        keywords TEXT NOT NULL,
        lat REAL NOT NULL,
        lon REAL NOT NULL,
        area_id TEXT NOT NULL
      )
    ''');
  }

  Future<IosStoredPlaces> readSnapshot() async {
    final db = await _database();
    return db.transaction((txn) async {
      final meta = {
        for (final row in await txn.query('meta'))
          row['key'] as String: row['value'] as String,
      };
      final rows = await PlacesLocalStore._readRows(txn);
      final version = int.tryParse(meta['version'] ?? '');
      final fullVersion = int.tryParse(meta[_fullVersion] ?? '');
      final fullCount = int.tryParse(meta[_fullCount] ?? '');
      if (fullVersion != null && fullVersion == version) {
        if (fullCount != rows.length) {
          return (verifiedVersion: null, publishedAt: null, rows: null);
        }
        return (
          verifiedVersion: fullVersion,
          publishedAt: DateTime.tryParse(meta[_publishedAt] ?? ''),
          rows: rows,
        );
      }
      return (
        verifiedVersion: null,
        publishedAt: null,
        rows: rows.isEmpty ? null : rows,
      );
    });
  }

  Future<void> replaceSnapshot(IosPlacesSnapshot snapshot) async {
    final db = await _database();
    final manifest = snapshot.manifest;
    await db.transaction((txn) async {
      final batch = txn.batch();
      batch.delete('places');
      for (final row in snapshot.rows) {
        batch.insert('places', PlacesLocalStore._columns(row));
      }
      for (final entry in {
        _fullVersion: '${manifest.version}',
        _fullCount: '${manifest.count}',
        _publishedAt: manifest.updatedAt?.toUtc().toIso8601String() ?? '',
      }.entries) {
        batch.insert('meta', {
          'key': entry.key,
          'value': entry.value,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
      await PlacesLocalStore._stamp(txn, manifest.version);
    });
  }

  /// Allows a native test to reopen its own DB and verify offline persistence.
  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }
}
