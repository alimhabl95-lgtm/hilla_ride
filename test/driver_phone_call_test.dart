import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/utils/driver_phone_call.dart';

void main() {
  test('call is available only after acceptance and during the active ride', () {
    expect(customerMayCallAssignedDriver(RideStatus.searching), isFalse);
    expect(customerMayCallAssignedDriver(RideStatus.matched), isFalse);
    expect(customerMayCallAssignedDriver(RideStatus.accepted), isTrue);
    expect(customerMayCallAssignedDriver(RideStatus.inProgress), isTrue);
    expect(
      customerMayCallAssignedDriver(RideStatus.awaitingCashPayment),
      isTrue,
    );
    expect(customerMayCallAssignedDriver(RideStatus.completed), isFalse);
    expect(customerMayCallAssignedDriver(RideStatus.cancelled), isFalse);
  });

  test('dialer URI uses the registered number and skips an empty number', () {
    expect(driverDialUri(''), isNull);
    expect(driverDialUri('   '), isNull);
    expect(driverDialUri('123'), isNull);
    expect(
      driverDialUri('+964 770 000 0000'),
      Uri.parse('tel:+9647700000000'),
    );
    expect(driverDialUri('07700000000'), Uri.parse('tel:07700000000'));
  });
}
