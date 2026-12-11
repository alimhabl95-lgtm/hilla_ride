import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/help_center.dart';

void main() {
  test('customer help includes the ten published answers', () {
    final rows = HelpCenterContent.fallback().visible('customer');
    expect(rows, hasLength(10));
    expect(rows.first.questionAr, 'شلون أسجل كزبون جديد؟');
    expect(rows[3].answerAr, contains('الدبوس'));
    expect(rows.last.answerAr, contains('المكافآت'));
    expect(HelpCenterContent.fallback().visible('driver'), isNotEmpty);
  });
}
