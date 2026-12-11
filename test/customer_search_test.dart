import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/utils/customer_search.dart';

AppUser _customer({
  String name = '',
  String phone = '',
  String uid = 'u1',
}) {
  return AppUser(
    uid: uid,
    role: UserRole.customer,
    name: name,
    phone: phone,
    age: 25,
  );
}

void main() {
  test('matches Arabic and English partial names', () {
    final c = _customer(name: 'أحمد علي', phone: '+9647701112233');
    expect(CustomerSearch.matchesCustomer(c, 'أحمد'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, 'علي'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, 'أحمد علي'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, 'محمد'), isFalse);

    final en = _customer(name: 'Sara Hassan');
    expect(CustomerSearch.matchesCustomer(en, 'sara'), isTrue);
    expect(CustomerSearch.matchesCustomer(en, 'Has'), isTrue);
  });

  test('matches Iraqi phone formats including Arabic digits', () {
    final c = _customer(phone: '+9647701234567');
    expect(CustomerSearch.matchesCustomer(c, '07701234567'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, '7701234567'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, '9647701234567'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, '+9647701234567'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, '٠٧٧٠١٢٣٤٥٦٧'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, '1234567'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, '07999999999'), isFalse);
  });

  test('includes customers without a work area', () {
    final c = _customer(name: 'No Area', phone: '+9647711111111');
    expect(c.lastBookedDistrictId, isEmpty);
    expect(CustomerSearch.matchesCustomer(c, 'No Area'), isTrue);
    expect(CustomerSearch.matchesCustomer(c, '07711111111'), isTrue);
  });
}
