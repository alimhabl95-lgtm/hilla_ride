import 'dart:convert';

import 'package:sqflite/sqflite.dart';

class PlacesLocalStore {
  static Database? _db;

  static Future<Database> _database() async {
    final existing = _db;
    if (existing != null) return existing;
    final path = '${await getDatabasesPath()}/hello_places.db';
    final opened = await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) => _create(db),
      onUpgrade: (db, oldVersion, newVersion) async {
        await db.execute('DROP TABLE IF EXISTS places');
        await db.execute('DROP TABLE IF EXISTS meta');
        await _create(db);
      },
    );
    _db = opened;
    return opened;
  }

  static Future<void> _create(Database db) async {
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
    await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
  }

  static Future<int?> version() async {
    final db = await _database();
    final rows = await db.query('meta', where: 'key = ?', whereArgs: ['version'], limit: 1);
    if (rows.isEmpty) return null;
    return int.tryParse('${rows.first['value']}');
  }

  static Future<int?> fullSyncVersion() async {
    final db = await _database();
    final rows = await db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['ios_full_sync'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return int.tryParse('${rows.first['value']}');
  }

  static Future<void> markFullSync(int version) async {
    final db = await _database();
    await db.insert(
      'meta',
      {'key': 'ios_full_sync', 'value': '$version'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<String?> lastSyncIso() async {
    final db = await _database();
    final rows = await db.query('meta', where: 'key = ?', whereArgs: ['synced_at'], limit: 1);
    if (rows.isEmpty) return null;
    return '${rows.first['value']}';
  }

  static Future<List<Map<String, Object>>?> readRows() async {
    try {
      final db = await _database();
      final rows = await db.query('places');
      if (rows.isEmpty) return null;
      return [
        for (final row in rows)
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
    } catch (_) {
      return null;
    }
  }

  static Future<void> replace(int version, List<Map<String, Object>> rows) async {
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
    await txn.insert(
      'meta',
      {'key': 'version', 'value': '$version'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await txn.insert(
      'meta',
      {'key': 'synced_at', 'value': now},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
