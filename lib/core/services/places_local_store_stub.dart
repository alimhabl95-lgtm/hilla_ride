import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class PlacesLocalStore {
  static const _versionKey = 'places_catalog_version';
  static const _cacheKey = 'places_catalog_json';
  static const _syncKey = 'places_catalog_synced_at';
  static const _fullKey = 'places_catalog_ios_full';

  static Future<int?> version() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_versionKey);
  }

  static Future<int?> fullSyncVersion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_fullKey);
  }

  static Future<void> markFullSync(int version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_fullKey, version);
  }

  static Future<String?> lastSyncIso() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_syncKey);
  }

  static Future<List<Map<String, Object>>?> readRows() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List || decoded.isEmpty) return null;
      return [
        for (final item in decoded)
          if (item is Map) Map<String, Object>.from(item),
      ];
    } catch (_) {
      return null;
    }
  }

  static Future<void> replace(int version, List<Map<String, Object>> rows) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(rows));
    await prefs.setInt(_versionKey, version);
    await prefs.setString(_syncKey, DateTime.now().toUtc().toIso8601String());
  }

  static Future<void> merge(
    int version,
    List<Map<String, Object>> upserts,
    List<String> removedIds,
  ) async {
    final current = await readRows() ?? <Map<String, Object>>[];
    final byId = <String, Map<String, Object>>{
      for (final row in current) '${row['id'] ?? row['nameAr']}': row,
    };
    for (final id in removedIds) {
      byId.remove(id);
    }
    for (final row in upserts) {
      byId['${row['id'] ?? row['nameAr']}'] = row;
    }
    await replace(version, byId.values.toList());
  }
}
