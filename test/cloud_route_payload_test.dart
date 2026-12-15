import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/driving_distance_service.dart';

void main() {
  test('fare quotes call getDrivingRoute like published 1.1.3', () {
    final payload = DrivingDistanceService.cloudRouteRequestPayload(
      originLat: 32.45,
      originLng: 44.45,
      destLat: 32.46,
      destLng: 44.46,
    );

    expect(payload.keys.toList(), [
      'originLat',
      'originLng',
      'destLat',
      'destLng',
      'language',
    ]);
    expect(payload.containsKey('purpose'), isFalse);
    expect(payload.containsKey('districtId'), isFalse);
    expect(payload.containsKey('subDistrictId'), isFalse);
    expect(payload.containsKey('customerLat'), isFalse);
  });
}
