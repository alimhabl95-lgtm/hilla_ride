/// Phone lookup result. Names and other private fields are never included.
enum CustomerAccountStatus {
  /// No auth user and no profile. Registration is allowed.
  available,

  /// Existing customer, or an auth account whose role is not a driver-only profile.
  customer,

  /// A captain account. Do not open customer registration.
  driverOnly,

  /// Lookup failed or was rate-limited. Never treat this as a new customer.
  unavailable,
}

CustomerAccountStatus classifyCustomerAccount({
  required List<String> roles,
  required bool authAccountExists,
  required bool lookupFailed,
}) {
  if (lookupFailed) return CustomerAccountStatus.unavailable;
  if (roles.contains('customer')) return CustomerAccountStatus.customer;
  if (roles.contains('driver')) return CustomerAccountStatus.driverOnly;
  if (roles.isNotEmpty || authAccountExists) {
    return CustomerAccountStatus.customer;
  }
  return CustomerAccountStatus.available;
}

/// Iraqi mobiles in 07… and +964… forms share one identity.
String canonicalIraqiMobile(String raw) {
  var digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('964')) digits = digits.substring(3);
  while (digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  return digits;
}

List<String> iraqiPhoneVariants(String raw) {
  final local = canonicalIraqiMobile(raw);
  if (!RegExp(r'^7\d{9}$').hasMatch(local)) return const [];
  return ['+964$local', '0$local', local, '964$local'];
}
