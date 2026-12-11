import 'package:hilla_ride/core/constants/hilla_constants.dart';

/// Maps Iraqi phone numbers to Firebase Auth email identifiers (no OTP).
class PhoneAuthCredentials {
  PhoneAuthCredentials._();

  /// Arabic-Indic and Persian digits become 0-9. Other characters stay.
  static String westernDigits(String raw) {
    return raw
        .replaceAllMapped(RegExp(r'[٠-٩]'), (match) {
          return String.fromCharCode(match.group(0)!.codeUnitAt(0) - 1632 + 48);
        })
        .replaceAllMapped(RegExp(r'[۰-۹]'), (match) {
          return String.fromCharCode(match.group(0)!.codeUnitAt(0) - 1776 + 48);
        });
  }

  static String normalizePhone(String raw) {
    var digits = westernDigits(raw).replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('964')) {
      digits = digits.substring(3);
    }
    if (digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    return '${HillaConstants.defaultCountryCode}$digits';
  }

  static String toAuthEmail(String phoneE164) {
    final digits = phoneE164.replaceAll(RegExp(r'\D'), '');
    return '$digits@hello-tiktok.app';
  }

  static bool isValidPassword(String password) => password.length >= 6;

  static bool isValidIraqiPhone(String raw) {
    var digits = normalizePhone(raw).replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('964')) {
      digits = digits.substring(3);
    }
    if (digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    return RegExp(r'^7\d{9}$').hasMatch(digits);
  }
}
