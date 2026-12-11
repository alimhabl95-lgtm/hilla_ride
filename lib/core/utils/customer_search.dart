import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';
import 'package:hilla_ride/core/models/app_models.dart';

/// Admin customer search helpers (name + Iraqi phone variants).
class CustomerSearch {
  CustomerSearch._();

  static String normalizeQuery(String raw) =>
      PhoneAuthCredentials.westernDigits(raw).trim().toLowerCase();

  /// Digits only, without leading country / trunk prefixes when present.
  static String phoneDigits(String raw) {
    var digits = PhoneAuthCredentials.westernDigits(raw).replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('964')) {
      digits = digits.substring(3);
    }
    if (digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    return digits;
  }

  static bool matchesPhone(String customerPhone, String query) {
    final qDigits = phoneDigits(query);
    if (qDigits.isEmpty) return false;
    final stored = phoneDigits(customerPhone);
    if (stored.isEmpty) return false;
    if (stored.contains(qDigits) || qDigits.contains(stored)) return true;
    // Common Iraqi local forms: 07XXXXXXXXX vs 7XXXXXXXXX vs +9647…
    final qLocal = qDigits.startsWith('7') ? qDigits : '7$qDigits';
    final sLocal = stored.startsWith('7') ? stored : '7$stored';
    return sLocal.contains(qDigits) ||
        qLocal.contains(stored) ||
        sLocal.endsWith(qDigits) ||
        qLocal.endsWith(stored);
  }

  static bool matchesName(String customerName, String query) {
    final q = normalizeQuery(query);
    if (q.isEmpty) return true;
    final name = customerName.trim().toLowerCase();
    if (name.isEmpty) return false;
    if (name.contains(q)) return true;
    // Partial tokens: "أحمد علي" matches "أحمد" or "علي"
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    return tokens.every((t) => name.contains(t));
  }

  static bool matchesCustomer(AppUser customer, String rawQuery) {
    final q = normalizeQuery(rawQuery);
    if (q.isEmpty) return true;

    if (matchesName(customer.name, q)) return true;
    if (matchesPhone(customer.phone, q)) return true;

    final uid = customer.uid.toLowerCase();
    if (uid.contains(q)) return true;

    final email = (customer.email ?? '').toLowerCase();
    if (email.isNotEmpty && email.contains(q)) return true;

    // Raw phone as typed (07 / 964 / +964) against stored display
    final phoneLower = customer.phone.toLowerCase();
    if (phoneLower.contains(q.replaceAll(RegExp(r'\s+'), ''))) return true;

    return false;
  }
}
