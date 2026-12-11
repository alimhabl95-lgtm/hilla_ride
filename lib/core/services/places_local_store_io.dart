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
      version: 1,
      onCreate: (db, version) async {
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
        await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      },
    );
    _db = opened;
    return opened;
  }

  static Future<int?> version() async {
    final db = await _database();
    final rows = await db.query('meta', where: 'key = ?', whereArgs: ['version'], limit: 1);
    if (rows.isEmpty) return null;
    return int.tryParse('${rows.first['value']}');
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
      var id = 1;
      for (final row in rows) {
        await txn.insert('places', {
          'id': id,
          'name_ar': '${row['nameAr'] ?? ''}',
          'name_en': '${row['nameEn'] ?? ''}',
          'keywords': jsonEncode(row['keywords'] ?? const []),
          'lat': (row['lat'] as num?)?.toDouble() ?? 0,
          'lon': (row['lon'] as num?)?.toDouble() ?? 0,
          'area_id': '${row['areaId'] ?? ''}',
        });
        id += 1;
      }
      final now = DateTime.now().toUtc().toIso8601String();
      await txn.insert('meta', {'key': 'version', 'value': '$version'},
          conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.insert('meta', {'key': 'synced_at', 'value': now},
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }
}
