import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';

void main() {
  test('customer profile complete with name only', () {
    final user = AppUser(
      uid: 'c1',
      phone: '+9647700000001',
      role: UserRole.customer,
      name: 'Test User',
      age: 0,
    );
    expect(user.isProfileComplete, isTrue);
  });

  test('customer profile incomplete without name', () {
    final user = AppUser(
      uid: 'c1',
      phone: '+9647700000001',
      role: UserRole.customer,
      name: '',
      age: 18,
    );
    expect(user.isProfileComplete, isFalse);
  });

  test('driver still requires age', () {
    final user = AppUser(
      uid: 'd1',
      phone: '+9647700000002',
      role: UserRole.driver,
      name: 'Driver',
      age: 0,
    );
    expect(user.isProfileComplete, isFalse);
  });
}