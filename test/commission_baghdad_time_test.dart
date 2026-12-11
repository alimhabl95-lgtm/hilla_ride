import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/commission_rate_history.dart';

void main() {
  test('Baghdad formatting uses UTC+3', () {
    final utc = DateTime.utc(2026, 12, 10, 8, 30);
    expect(formatBaghdadDateTime(utc), '2026-12-10 11:30 Asia/Baghdad');
  });

  test('null timestamp is a dash', () {
    expect(formatBaghdadDateTime(null), '—');
  });
}
