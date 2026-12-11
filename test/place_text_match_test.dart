import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/utils/place_text_match.dart';

void main() {
  test('Arabic place search ignores alef and teh marbuta spelling', () {
    expect(
      placeTextMatches('الهاشميه', const ['الهاشمية', 'Hashimiya']),
      isTrue,
    );
    expect(
      placeTextMatches('مستشفى', const ['مستشفى الهاشمية العام']),
      isTrue,
    );
    expect(placeTextMatches('قاسم', const ['الشوملي']), isFalse);
  });

  test('English place search ignores letter case', () {
    expect(
      placeTextMatches('danfosh', const ['أزياء دنفوش', 'Danfosh Fashion']),
      isTrue,
    );
  });
}
