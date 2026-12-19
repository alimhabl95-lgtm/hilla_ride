import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/features/admin/utils/admin_booking_failure_format.dart';
import 'package:hilla_ride/features/admin/utils/admin_geo_coords.dart';
import 'package:hilla_ride/features/admin/utils/admin_ride_raw_fields.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('admin geo rejects null island and invalid coords', () {
    expect(adminHasValidMapCoord(0, 0), isFalse);
    expect(adminHasValidMapCoord(32.48, 44.42), isTrue);
  });

  test('booking failure title maps known codes', () {
    final data = {'errorCode': 'outside_area', 'reason': 'stack'};
    expect(
      AdminBookingFailureFormat.title(data: data, isAr: false),
      'Outside the service area',
    );
  });

  test('recorded route only uses stored polyline', () {
    expect(adminRecordedRouteFromRaw(const {}), isEmpty);
    expect(
      adminRecordedRouteFromRaw({
        'routePoints': [
          {'lat': 32.1, 'lng': 44.1},
          {'lat': 32.2, 'lng': 44.2},
        ],
      }),
      [
        const LatLng(32.1, 44.1),
        const LatLng(32.2, 44.2),
      ],
    );
  });
}