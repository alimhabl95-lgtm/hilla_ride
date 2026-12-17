import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_controls.dart';
import 'package:hilla_ride/features/driver/widgets/driver_incoming_offer_page.dart';
import 'package:hilla_ride/features/driver/widgets/driver_v115_dashboard.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

const _driver = DriverProfile(
  uid: 'driver-216',
  phone: '7700000000',
  name: 'علي محمد',
  vehicleType: 'tuk',
  vehiclePlate: '12345',
  licenseNumber: '1',
  approvalStatus: DriverApprovalStatus.approved,
  isOnline: true,
  rating: 4.8,
  ratingCount: 12,
  completedRidesCount: 37,
  walletBalanceIqd: 25000,
  totalRewardsEarnedIqd: 1500,
  assignedDistrictId: 'hashimiya',
  assignedSubDistrictId: 'shumali',
  latitude: 32.328,
  longitude: 44.918,
);

Ride _offer() {
  final created = DateTime.now().subtract(const Duration(seconds: 20));
  return Ride(
    id: 'ride-216',
    customerId: 'customer',
    pickupLabel: 'Shomali market',
    pickupLabelAr: 'سوق الشوملي',
    destinationLabel: 'Hashimiya center',
    destinationLabelAr: 'مركز الهاشمية',
    pickupLat: 32.33,
    pickupLng: 44.92,
    destinationLat: 32.35,
    destinationLng: 44.95,
    status: RideStatus.matched,
    createdAt: created,
    matchedAt: created,
    distanceKm: 4.2,
    fareAmountIqd: 5000,
    offeredDriverIds: const ['driver-216'],
  );
}

Widget _host(Widget child) {
  return MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('driver home matches the approved layout', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            DriverDashboardHeader(onMenu: () {}, onWallet: () {}),
            Expanded(
              child: DriverV115Dashboard(
                driver: _driver,
                isUpdatingOnline: false,
                walletConfig: Stream<WalletConfig>.value(const WalletConfig())
                    .asBroadcastStream(),
                onToggleOnline: (_) {},
                onChangeWorkArea: () {},
                onMenu: () {},
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('مفتوح'), findsOneWidget);
    expect(find.text('25,000 د.ع'), findsOneWidget);
    expect(find.text('ناحية الشوملي'), findsOneWidget);
    expect(find.text('علي محمد'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/driver_home_216.png'),
    );
  });

  testWidgets('incoming request uses the approved offer screen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      _host(
        DriverIncomingOfferPage(
          rideId: 'ride-216',
          initialRide: _offer(),
          driver: _driver,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('طلب رحلة جديد'), findsOneWidget);
    expect(find.text('قبول الرحلة'), findsOneWidget);
    expect(find.text('رفض'), findsOneWidget);
    expect(find.text('سوق الشوملي'), findsOneWidget);
    await expectLater(
      find.byType(DriverIncomingOfferPage),
      matchesGoldenFile('goldens/driver_incoming_216.png'),
    );
  });
}
