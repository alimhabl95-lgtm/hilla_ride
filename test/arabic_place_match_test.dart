import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/utils/arabic_place_match.dart';

void main() {
  const hashimiya = CatalogPlaceName(
    nameEn: 'Al-Hashimiya',
    nameAr: 'الهاشمية',
    keywords: ['hashimiya', 'hashimiyah'],
    latitude: 32.374,
    longitude: 44.665,
  );

  test('an English catalog name near the pin uses the stored Arabic name', () {
    expect(
      arabicPlaceMatch(
        label: 'Al Hashimiya',
        latitude: 32.375,
        longitude: 44.666,
        places: const [hashimiya],
      ),
      'الهاشمية',
    );
  });

  test('an unknown English shop is not given an invented Arabic name', () {
    expect(
      arabicPlaceMatch(
        label: 'Noor Pharmacy',
        latitude: 32.375,
        longitude: 44.666,
        places: const [hashimiya],
      ),
      '',
    );
  });

  test('a matching name far from the pin is not used', () {
    expect(
      arabicPlaceMatch(
        label: 'Al-Hashimiya',
        latitude: 33.3,
        longitude: 44.4,
        places: const [hashimiya],
      ),
      '',
    );
  });
}
