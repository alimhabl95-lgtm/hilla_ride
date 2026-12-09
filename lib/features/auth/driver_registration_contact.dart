/// Driver registration is handled by an administrator over WhatsApp.
class DriverRegistrationContact {
  DriverRegistrationContact._();

  static const buttonLabel = 'تواصل مع الإدارة للتسجيل';

  static const message =
      'للعمل مع هلو تكتك، يرجى التواصل مع الإدارة لإنشاء حسابك وتفعيله.';

  /// Opens the Admin Dashboard support WhatsApp number with [message] ready.
  static Uri? whatsAppUri(String rawNumber) {
    final digits = rawNumber.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 8) return null;
    return Uri.https('wa.me', '/$digits', {'text': message});
  }
}
