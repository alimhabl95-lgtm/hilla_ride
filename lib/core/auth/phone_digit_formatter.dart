import 'package:flutter/services.dart';
import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';

/// Accepts the Arabic and Persian phone keypads and stores Western digits.
class PhoneDigitFormatter extends TextInputFormatter {
  const PhoneDigitFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = PhoneAuthCredentials.westernDigits(newValue.text);
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: newValue.selection,
      composing: TextRange.empty,
    );
  }
}
