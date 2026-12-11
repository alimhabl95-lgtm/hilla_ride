import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/features/customer/widgets/customer_daily_popup.dart';

void main() {
  final now = DateTime.utc(2026, 12, 10, 8);

  test('the popup is hidden during a ride and after it was seen today', () {
    expect(
      shouldShowCustomerPopup(
        enabled: true,
        blocked: true,
        hasImage: true,
        today: '2026-12-10',
        seenDay: null,
        nowUtc: now,
        districtIds: const [],
        districtId: '',
      ),
      isFalse,
    );
    expect(
      shouldShowCustomerPopup(
        enabled: true,
        blocked: false,
        hasImage: true,
        today: '2026-12-10',
        seenDay: '2026-12-10',
        nowUtc: now,
        districtIds: const [],
        districtId: '',
      ),
      isFalse,
    );
  });

  test('a scheduled image shows once for the selected area', () {
    expect(
      shouldShowCustomerPopup(
        enabled: true,
        blocked: false,
        hasImage: true,
        today: '2026-12-10',
        seenDay: '2026-12-09',
        nowUtc: now,
        startUtc: DateTime.utc(2026, 12, 10, 7),
        endUtc: DateTime.utc(2026, 12, 10, 9),
        districtIds: const ['hashimiya'],
        districtId: 'hashimiya',
      ),
      isTrue,
    );
    expect(
      shouldShowCustomerPopup(
        enabled: true,
        blocked: false,
        hasImage: true,
        today: '2026-12-10',
        seenDay: null,
        nowUtc: now,
        districtIds: const ['hashimiya'],
        districtId: 'hilla',
      ),
      isFalse,
    );
  });
}
