import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/features/auth/driver_registration_contact.dart';

void main() {
  test('driver registration opens the admin WhatsApp number', () {
    final uri = DriverRegistrationContact.whatsAppUri('+964 773 534 9061');

    expect(uri, isNotNull);
    expect(uri!.scheme, 'https');
    expect(uri.host, 'wa.me');
    expect(uri.path, '/9647735349061');
    expect(uri.queryParameters['text'], DriverRegistrationContact.message);
    expect(
      DriverRegistrationContact.buttonLabel,
      'تواصل مع الإدارة للتسجيل',
    );
    expect(
      DriverRegistrationContact.message,
      'للعمل مع هلو تكتك، يرجى التواصل مع الإدارة لإنشاء حسابك وتفعيله.',
    );
  });

  test('missing WhatsApp number does not open a chat', () {
    expect(DriverRegistrationContact.whatsAppUri(''), isNull);
    expect(DriverRegistrationContact.whatsAppUri('123'), isNull);
  });
}
