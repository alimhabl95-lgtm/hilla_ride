import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_card.dart';
import 'package:hilla_ride/features/admin/widgets/driver_dispatch_status.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

DriverProfile _driver({
  bool online = true,
  bool busy = false,
  bool token = true,
  DateTime? gps,
  int wallet = 5000,
}) {
  return DriverProfile(
    uid: 'driver',
    phone: '',
    name: 'Driver',
    vehicleType: 'tukTuk',
    vehiclePlate: '',
    licenseNumber: '',
    approvalStatus: DriverApprovalStatus.approved,
    isOnline: online,
    hasActiveRide: busy,
    hasNotificationToken: token,
    latitude: 32.3,
    longitude: 44.9,
    locationUpdatedAt: gps,
    walletBalanceIqd: wallet,
    walletStatus: 'active',
    assignedDistrictId: 'hashimiya',
    assignedSubDistrictId: 'shumali',
  );
}

void main() {
  test('stale GPS stays ineligible even when the driver is online', () {
    final driver = _driver(
      gps: DateTime.now().subtract(const Duration(hours: 3)),
    );
    expect(driver.gpsFreshForDispatch, isFalse);
    expect(driver.dispatchEligible, isFalse);
    final labels = driverDispatchStatusLabels(driver, isAr: true)
        .map((label) => label.label);
    expect(labels, contains('موقع قديم'));
    expect(labels, isNot(contains('مؤهل للإرسال')));
  });

  test('a fresh fix without a notification token is not dispatch eligible', () {
    final driver = _driver(gps: DateTime.now(), token: false);
    expect(driver.dispatchSelectable, isTrue);
    expect(driver.dispatchEligible, isFalse);
    final labels = driverDispatchStatusLabels(driver, isAr: false)
        .map((label) => label.label);
    expect(labels, contains('Notifications unavailable'));
    expect(labels, isNot(contains('Dispatch eligible')));
  });

  test('admin list refreshes when eligibility changes and ignores GPS ticks', () {
    final fresh = _driver(gps: DateTime.now());
    final moved = _driver(gps: DateTime.now().subtract(const Duration(seconds: 5)));
    final stale = _driver(gps: DateTime.now().subtract(const Duration(hours: 2)));
    final noToken = _driver(gps: DateTime.now(), token: false);
    expect(fresh.adminListSignature(), moved.adminListSignature());
    expect(fresh.adminListSignature(), isNot(stale.adminListSignature()));
    expect(fresh.adminListSignature(), isNot(noToken.adminListSignature()));
  });

  test('fresh GPS, token, and an open wallet are dispatch eligible', () {
    final driver = _driver(gps: DateTime.now());
    expect(driver.dispatchEligible, isTrue);
    expect(
      driverDispatchStatusLabels(driver, isAr: true).map((label) => label.label),
      contains('مؤهل للإرسال'),
    );
  });

  testWidgets('driver card shows stale GPS separately from online', (tester) async {
    final driver = _driver(
      gps: DateTime.now().subtract(const Duration(minutes: 90)),
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: SizedBox(
          width: 900,
          child: AdminDriverCard(driver: driver),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('موقع قديم'), findsOneWidget);
    expect(find.text('مؤهل للإرسال'), findsNothing);
    expect(find.text('متصل'), findsOneWidget);
  });
}
