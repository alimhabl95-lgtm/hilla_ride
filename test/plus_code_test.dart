import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/utils/plus_code.dart';
import 'package:hilla_ride/core/utils/street_address_formatter.dart';

void main() {
  test('a known coordinate encodes to the Open Location Code test vector', () {
    expect(PlusCode.encode(47.0000625, 8.0000625), '8FVC2222+22');
  });

  test('an admin-only label is not a street address', () {
    expect(
      StreetAddressFormatter.isCoarseAdminLabel('Babylon, Al Shomali'),
      isTrue,
    );
    expect(
      StreetAddressFormatter.isCoarseAdminLabel('شارع سعيدة، الشوملي'),
      isFalse,
    );
  });
}
