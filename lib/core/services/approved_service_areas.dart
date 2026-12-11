import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/geo_polygon.dart';
import 'package:latlong2/latlong.dart';

class ApprovedArea {
  const ApprovedArea({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.priority,
    required this.ring,
    required this.area,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final int priority;
  final List<LatLng> ring;
  final double area;
}

/// Resolves one service area for a GPS point.
///
/// Al Siyahi has a higher priority. When priorities match, the smaller
/// polygon wins so a town centre is not swallowed by a neighbouring area.
class ApprovedServiceAreas {
  ApprovedServiceAreas._();

  static Future<List<ApprovedArea>>? _loading;

  static Future<List<ApprovedArea>> load() {
    return _loading ??= _read();
  }

  static Future<List<ApprovedArea>> _read() async {
    final raw = await rootBundle.loadString('assets/data/five_area_boundaries.json');
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final list = (data['areas'] as List<dynamic>).map((item) {
      final map = item as Map<String, dynamic>;
      final ring = (map['ring'] as List<dynamic>)
          .map((point) {
            final row = point as Map<String, dynamic>;
            return LatLng(
              (row['lat'] as num).toDouble(),
              (row['lng'] as num).toDouble(),
            );
          })
          .toList();
      return ApprovedArea(
        id: map['id'] as String,
        nameAr: map['nameAr'] as String? ?? '',
        nameEn: map['nameEn'] as String? ?? '',
        priority: (map['priority'] as num?)?.toInt() ?? 1,
        ring: ring,
        area: (map['area'] as num?)?.toDouble() ?? ring.length.toDouble(),
      );
    }).toList();
    return list;
  }

  static Future<ApprovedArea?> resolve(LatLng point) async {
    final bundled = await load();
    final hits = <({String id, int priority, double area, ApprovedArea? bundled})>[];

    for (final sub in ServiceAreaCatalog.instance.activeSubs) {
      final boundary = sub.boundary;
      if (boundary == null || boundary.length < 3) continue;
      if (!GeoPolygon.pointInPolygon(point, boundary)) continue;
      hits.add((
        id: sub.id,
        priority: sub.priority,
        area: _ringArea(boundary),
        bundled: null,
      ));
    }

    for (final area in bundled) {
      if (hits.any((hit) => hit.id == area.id)) continue;
      if (!GeoPolygon.pointInPolygon(point, area.ring)) continue;
      hits.add((
        id: area.id,
        priority: area.priority,
        area: area.area,
        bundled: area,
      ));
    }

    if (hits.isEmpty) {
      const distance = Distance();
      var bestKm = double.infinity;
      var nearestId = '';
      var nearestAr = '';
      var nearestEn = '';
      var nearestPriority = 0;
      var nearestRadius = 0.0;
      for (final sub in ServiceAreaCatalog.instance.activeSubs) {
        final boundary = sub.boundary;
        if (boundary != null && boundary.length >= 3) continue;
        final km = distance.as(LengthUnit.Kilometer, point, sub.center);
        if (km <= sub.searchRadiusKm && km < bestKm) {
          bestKm = km;
          nearestId = sub.id;
          nearestAr = sub.nameAr;
          nearestEn = sub.nameEn;
          nearestPriority = sub.priority;
          nearestRadius = sub.searchRadiusKm;
        }
      }
      if (nearestId.isEmpty) return null;
      return ApprovedArea(
        id: nearestId,
        nameAr: nearestAr,
        nameEn: nearestEn,
        priority: nearestPriority,
        ring: const [],
        area: nearestRadius,
      );
    }
    hits.sort((a, b) {
      final priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      return a.area.compareTo(b.area);
    });
    final winner = hits.first;
    for (final area in bundled) {
      if (area.id == winner.id) return area;
    }
    return ApprovedArea(
      id: winner.id,
      nameAr: ServiceAreaCatalog.instance.localizedSubName(winner.id, isAr: true),
      nameEn: ServiceAreaCatalog.instance.localizedSubName(winner.id, isAr: false),
      priority: winner.priority,
      ring: const [],
      area: winner.area,
    );
  }

  /// When the live catalog has not loaded, keep a trip that is inside the
  /// saved boundaries. A live inactive or closed area is left unchanged.
  static Future<String?> confirmUnsyncedArea({
    required String subDistrictId,
    required String? catalogError,
    required bool catalogSynced,
    LatLng? pickup,
    LatLng? destination,
  }) async {
    if (catalogError == null || catalogSynced || catalogError != 'area_inactive') {
      return catalogError;
    }
    final selected = subDistrictId.trim();
    if (selected.isEmpty) return catalogError;
    if (pickup != null) {
      final area = await resolve(pickup);
      if (area?.id != selected) return 'outside_area';
    }
    if (destination != null) {
      final area = await resolve(destination);
      if (area == null) return 'outside_area';
    }
    return null;
  }

  static double _ringArea(List<LatLng> ring) {
    var sum = 0.0;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      sum += (ring[j].longitude + ring[i].longitude) *
          (ring[j].latitude - ring[i].latitude);
    }
    return sum.abs();
  }
}
