import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/place_import_review.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('500 imported rows keep valid places and flag duplicates and bad coordinates', () {
    final records = <Map<String, Object?>>[
      for (var i = 0; i < 497; i++)
        {
          'nameAr': 'مكان $i',
          'nameEn': 'Place $i',
          'lat': '${32.32 + (i % 20) * 0.002}',
          'lng': '${44.90 + (i % 15) * 0.002}',
        },
      {
        'nameAr': 'مكان 0',
        'lat': '32.32000',
        'lng': '44.90000',
      },
      {'nameAr': '', 'lat': '32.33', 'lng': '44.91'},
      {'nameAr': 'خارج المنطقة', 'lat': '33.30', 'lng': '44.40'},
    ];
    final rows = rowsFromRecords(records, areaId: 'shumali');
    final summary = classifyImportRows(
      rows,
      existing: const [],
      areaCenter: const LatLng(32.328, 44.918),
      areaRadiusKm: 8,
    );

    expect(summary.total, 500);
    expect(summary.duplicates, 1);
    expect(summary.invalid, 1);
    expect(summary.outside, 1);
    expect(summary.valid, 497);
    expect(rows.where((row) => row.canBulkApprove).length, 497);
    expect(rows.first.lat, 32.32);

    classifyImportRows(rows, existing: const [], areaCenter: const LatLng(32.328, 44.918), areaRadiusKm: 8);
    final again = rows.where((row) => row.status == ImportRowStatus.valid).length;
    expect(again, 497);
  });

  test('the same name far away is not treated as a duplicate', () {
    final rows = rowsFromRecords(const [
      {'nameAr': 'مدرسة النهوض', 'lat': '32.3257538', 'lng': '44.9174277'},
      {'nameAr': 'مدرسة النهوض', 'lat': '32.3600000', 'lng': '44.9500000'},
    ], areaId: 'shumali');
    final summary = classifyImportRows(
      rows,
      existing: const [],
      areaCenter: const LatLng(32.328, 44.918),
      areaRadiusKm: 20,
    );
    expect(summary.duplicates, 0);
    expect(summary.valid, 2);
  });
}
