import 'package:hilla_ride/core/utils/geo_polygon.dart';
import 'package:hilla_ride/core/utils/place_text_match.dart';
import 'package:latlong2/latlong.dart';

enum ImportRowStatus { valid, duplicate, outside, reversed, invalid }

class ImportExistingPlace {
  const ImportExistingPlace({
    required this.name,
    required this.lat,
    required this.lng,
    required this.areaId,
  });

  final String name;
  final double lat;
  final double lng;
  final String areaId;
}

class ImportReviewRow {
  ImportReviewRow({
    required this.index,
    required this.nameAr,
    required this.nameEn,
    required this.category,
    required this.aliases,
    required this.source,
    required this.lat,
    required this.lng,
    required this.areaId,
    required this.status,
    required this.selected,
  });

  final int index;
  String nameAr;
  String nameEn;
  String category;
  String aliases;
  String source;
  double? lat;
  double? lng;
  String areaId;
  ImportRowStatus status;
  bool selected;

  bool get canBulkApprove => status == ImportRowStatus.valid && selected;

  Map<String, Object?> toRecord() {
    return {
      'id': importPlaceId(nameAr, lat ?? 0, lng ?? 0, areaId),
      'nameAr': nameAr,
      'nameEn': nameEn,
      'category': category,
      'aliases': aliases.split(RegExp(r'[,،|]')).map((item) => item.trim()).where((item) => item.isNotEmpty).toList(),
      'source': source.isEmpty ? 'import' : source,
      'lat': lat,
      'lng': lng,
      'areaId': areaId,
      'validation': status.name,
    };
  }
}

class ImportReviewSummary {
  const ImportReviewSummary({
    required this.total,
    required this.valid,
    required this.duplicates,
    required this.invalid,
    required this.outside,
    required this.reversed,
  });

  final int total;
  final int valid;
  final int duplicates;
  final int invalid;
  final int outside;
  final int reversed;
}

String importPlaceId(String name, double lat, double lng, String areaId) {
  final raw = '${normalizePlaceText(name)}|${lat.toStringAsFixed(6)}|${lng.toStringAsFixed(6)}|$areaId';
  var hash = 2166136261;
  for (final unit in raw.codeUnits) {
    hash ^= unit;
    hash = (hash * 16777619) & 0x7fffffff;
  }
  return 'imp_$hash';
}

/// Classifies one uploaded file. Same-name businesses that are not near each
/// other stay valid. Nothing is deleted or published here.
ImportReviewSummary classifyImportRows(
  List<ImportReviewRow> rows, {
  required List<ImportExistingPlace> existing,
  LatLng? areaCenter,
  double areaRadiusKm = 0,
  List<LatLng>? areaBoundary,
  bool resetSelection = true,
}) {
  final seen = <ImportReviewRow>[];
  for (final row in rows) {
    final keep = row.selected;
    row.status = _statusFor(row, seen: seen, existing: existing, areaCenter: areaCenter, areaRadiusKm: areaRadiusKm, areaBoundary: areaBoundary);
    final blocked = row.status == ImportRowStatus.invalid ||
        row.status == ImportRowStatus.outside ||
        row.status == ImportRowStatus.reversed;
    row.selected = resetSelection ? row.status == ImportRowStatus.valid : (blocked ? false : keep);
    if (row.lat != null && row.lng != null && row.nameAr.trim().isNotEmpty) {
      seen.add(row);
    }
  }
  return ImportReviewSummary(
    total: rows.length,
    valid: rows.where((row) => row.status == ImportRowStatus.valid).length,
    duplicates: rows.where((row) => row.status == ImportRowStatus.duplicate).length,
    invalid: rows.where((row) => row.status == ImportRowStatus.invalid).length,
    outside: rows.where((row) => row.status == ImportRowStatus.outside).length,
    reversed: rows.where((row) => row.status == ImportRowStatus.reversed).length,
  );
}

ImportRowStatus _statusFor(
  ImportReviewRow row, {
  required List<ImportReviewRow> seen,
  required List<ImportExistingPlace> existing,
  required LatLng? areaCenter,
  required double areaRadiusKm,
  required List<LatLng>? areaBoundary,
}) {
  final name = row.nameAr.trim();
  final lat = row.lat;
  final lng = row.lng;
  if (name.isEmpty || lat == null || lng == null) return ImportRowStatus.invalid;
  if (lat.abs() > 90 || lng.abs() > 180) return ImportRowStatus.invalid;
  if (_looksReversed(lat, lng)) return ImportRowStatus.reversed;
  final point = LatLng(lat, lng);
  if (areaCenter != null &&
      !GeoPolygon.isWithinBoundary(
        point: point,
        center: areaCenter,
        radiusKm: areaRadiusKm <= 0 ? 12 : areaRadiusKm,
        storedBoundary: areaBoundary,
      )) {
    return ImportRowStatus.outside;
  }
  final named = normalizePlaceText(name);
  bool nearNamed(String otherName, double otherLat, double otherLng) {
    if (named.isEmpty || normalizePlaceText(otherName) != named) return false;
    return const Distance().as(LengthUnit.Meter, point, LatLng(otherLat, otherLng)) <= 80;
  }

  for (final previous in seen) {
    if (previous.lat == null || previous.lng == null) continue;
    if (nearNamed(previous.nameAr, previous.lat!, previous.lng!)) {
      return ImportRowStatus.duplicate;
    }
  }
  for (final place in existing) {
    if (row.areaId.isNotEmpty && place.areaId.isNotEmpty && place.areaId != row.areaId) {
      continue;
    }
    if (nearNamed(place.name, place.lat, place.lng)) return ImportRowStatus.duplicate;
  }
  return ImportRowStatus.valid;
}

bool _looksReversed(double lat, double lng) {
  final latInIraq = lat >= 29 && lat <= 38;
  final lngInIraq = lng >= 38 && lng <= 49;
  final swappedLat = lng >= 29 && lng <= 38;
  final swappedLng = lat >= 38 && lat <= 49;
  return !latInIraq && !lngInIraq && swappedLat && swappedLng;
}

List<ImportReviewRow> rowsFromRecords(
  List<Map<String, Object?>> records, {
  required String areaId,
}) {
  return [
    for (var index = 0; index < records.length; index++)
      ImportReviewRow(
        index: index,
        nameAr: '${records[index]['nameAr'] ?? records[index]['name'] ?? ''}'.trim(),
        nameEn: '${records[index]['nameEn'] ?? ''}'.trim(),
        category: '${records[index]['category'] ?? ''}'.trim(),
        aliases: '${records[index]['aliases'] ?? ''}'.trim(),
        source: '${records[index]['source'] ?? ''}'.trim(),
        lat: double.tryParse('${records[index]['lat'] ?? ''}'.trim()),
        lng: double.tryParse('${records[index]['lng'] ?? ''}'.trim()),
        areaId: '${records[index]['areaId'] ?? ''}'.trim().isEmpty
            ? areaId
            : '${records[index]['areaId']}'.trim(),
        status: ImportRowStatus.invalid,
        selected: false,
      ),
  ];
}
