import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';

void main() {
  test('Arabic and Persian phone digits stay valid Iraqi numbers', () {
    expect(
      PhoneAuthCredentials.westernDigits('٧٧٠١٢٣٤٥٦٧'),
      '7701234567',
    );
    expect(
      PhoneAuthCredentials.westernDigits('۷۷۰۱۲۳۴۵۶۷'),
      '7701234567',
    );
    expect(
      PhoneAuthCredentials.isValidIraqiPhone('٧٧٠١٢٣٤٥٦٧'),
      isTrue,
    );
    expect(
      PhoneAuthCredentials.isValidIraqiPhone('7701234567'),
      isTrue,
    );
    expect(PhoneAuthCredentials.isValidIraqiPhone(''), isFalse);
  });

  test('iPhone Safari phone formats normalize to the staging manager email', () {
    const expected = '9647700000209@hello-tiktok.app';
    for (final raw in [
      '7700000209',
      '07700000209',
      '+9647700000209',
      '9647700000209',
      '770 000 0209',
      '٧٧٠٠٠٠٠٢٠٩',
    ]) {
      expect(PhoneAuthCredentials.isValidIraqiPhone(raw), isTrue, reason: raw);
      expect(
        PhoneAuthCredentials.toAuthEmail(
          PhoneAuthCredentials.normalizePhone(raw),
        ),
        expected,
        reason: raw,
      );
    }
  });
}
