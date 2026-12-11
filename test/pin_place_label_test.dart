import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/utils/pin_place_label.dart';

void main() {
  test('a nearby place keeps its name and an empty match stays a map pin', () {
    expect(
      pinPlaceLabel(arabic: true, nearestName: 'مدرسة النهوض'),
      'مدرسة النهوض',
    );
    expect(
      pinPlaceLabel(arabic: true, nearestName: '  '),
      mapPinSelectedAr,
    );
    expect(
      pinPlaceLabel(arabic: false, nearestName: null),
      mapPinSelectedEn,
    );
  });
}
