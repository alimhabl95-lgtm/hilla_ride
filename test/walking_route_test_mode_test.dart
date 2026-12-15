import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/config/maps_config.dart';

void main() {
  test('walking test mode is off without dart-define', () {
    // Default unit-test compile does not pass HILLA_TEST_ROUTE_MODE.
    expect(MapsConfig.useWalkingRouteTest, isFalse);
  });
}