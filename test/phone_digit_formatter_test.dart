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
}
