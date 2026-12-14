import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/customer_location_guard.dart';

void main() {
  test('a weak fix outside the area is not called out of service', () {
    expect(
      classifyCustomerLocation(
        serviceEnabled: true,
        permissionGranted: true,
        accuracyMeters: 400,
        insideArea: false,
      ),
      CustomerLocationBlock.inaccurate,
    );
  });

  test('a precise fix outside the area stays out of service', () {
    expect(
      classifyCustomerLocation(
        serviceEnabled: true,
        permissionGranted: true,
        accuracyMeters: 40,
        insideArea: false,
      ),
      CustomerLocationBlock.outside,
    );
  });

  test('a point inside the area can book up to one kilometre', () {
    expect(
      classifyCustomerLocation(
        serviceEnabled: true,
        permissionGranted: true,
        accuracyMeters: 800,
        insideArea: true,
      ),
      CustomerLocationBlock.none,
    );
    expect(
      classifyCustomerLocation(
        serviceEnabled: true,
        permissionGranted: true,
        accuracyMeters: 1200,
        insideArea: true,
      ),
      CustomerLocationBlock.inaccurate,
    );
  });

  test('disabled location and denied permission are separate from GPS quality', () {
    expect(
      classifyCustomerLocation(
        serviceEnabled: false,
        permissionGranted: true,
        accuracyMeters: 10,
        insideArea: true,
      ),
      CustomerLocationBlock.serviceDisabled,
    );
    expect(
      classifyCustomerLocation(
        serviceEnabled: true,
        permissionGranted: false,
        accuracyMeters: 10,
        insideArea: true,
      ),
      CustomerLocationBlock.permissionDenied,
    );
  });

  test('missing accuracy config stays at 150 meters', () {
    expect(normalizeCustomerGpsAccuracyMeters(null), 150);
    expect(normalizeCustomerGpsAccuracyMeters(400), 400);
    expect(normalizeCustomerGpsAccuracyMeters(5000), 1000);
  });
}
