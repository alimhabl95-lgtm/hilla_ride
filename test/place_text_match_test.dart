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

  test('Exact street name outranks a shared word', () {
    expect(rankPlaceName('شارع سعيدة', 'شارع سعيدة'), 100);
    expect(rankPlaceName('Saida Street', 'Saida Street'), 100);
    expect(rankPlaceName('شارع سعيدة', 'شارع السعادة'), 0);
    expect(rankPlaceName('شارع سعيدة', 'شارع'), 0);
    expect(
      rankPlaceName('شارع سعيدة', 'شارع سعيدة'),
      greaterThan(rankPlaceName('شارع سعيدة', 'شارع المدرسة')),
    );
  });

  test('English place search ignores letter case', () {
    expect(
      placeTextMatches('danfosh', const ['أزياء دنفوش', 'Danfosh Fashion']),
      isTrue,
    );
  });
}
