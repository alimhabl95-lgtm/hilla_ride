import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/utils/driver_place_label.dart';

void main() {
  test('english booking keeps the source name and shows the pin in Arabic', () {
    final label = driverPlaceLabel(
      label: 'Al Hashimiyah',
      latitude: 32.37,
      longitude: 44.65,
      isAr: true,
    );
    expect(label, contains('Al Hashimiyah'));
    expect(label, contains('+'));
    expect(label, isNot(contains('32.37000')));
  });

  test('an Arabic name is not rewritten', () {
    expect(
      driverPlaceLabel(
        label: 'الهاشمية',
        latitude: 1,
        longitude: 2,
        isAr: true,
      ),
      'الهاشمية',
    );
  });
}
