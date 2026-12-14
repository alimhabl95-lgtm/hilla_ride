import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/utils/driving_route_select.dart';

void main() {
  test('shortest route by leg distance', () {
    final body = {
      'status': 'OK',
      'routes': [
        {
          'legs': [
            {
              'distance': {'value': 34570},
              'duration': {'value': 2400},
            },
          ],
        },
        {
          'legs': [
            {
              'distance': {'value': 13510},
              'duration': {'value': 1080},
            },
          ],
        },
      ],
    };
    final route = DrivingRouteSelect.shortestRouteMap(body);
    expect(route, isNotNull);
    expect(DrivingRouteSelect.totalLegMeters(route!), 13510);
  });
}