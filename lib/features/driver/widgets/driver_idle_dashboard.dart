import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/features/driver/screens/driver_trip_history_screen.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_announcements_card.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_controls.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_daily_stat_cards.dart';
import 'package:hilla_ride/features/driver/widgets/driver_delivery_orders_panel.dart';
import 'package:hilla_ride/features/driver/widgets/driver_reward_progress_card.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

class DriverIdleDashboard extends StatelessWidget {
  const DriverIdleDashboard({
    super.key,
    required this.driver,
    required this.isAr,
    required this.isUpdatingOnline,
    required this.walletConfig,
    required this.onToggleOnline,
    required this.onChangeWorkArea,
  });

  final DriverProfile driver;
  final bool isAr;
  final bool isUpdatingOnline;
  final Stream<WalletConfig> walletConfig;
  final ValueChanged<bool> onToggleOnline;
  final VoidCallback onChangeWorkArea;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final catalog = ServiceAreaCatalog.instance;
    return SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          DriverDashboardGreeting(driver: driver),
          const SizedBox(height: 14),
          ListenableBuilder(
            listenable: catalog,
            builder: (context, _) => DriverAvailabilityCard(
              isOnline: driver.isOnline,
              isUpdating: isUpdatingOnline,
              hasWorkArea: driver.hasAssignedWorkArea,
              workArea: !driver.hasAssignedWorkArea
                  ? l10n.driverWorkDistrictRequired
                  : catalog.localizedSubName(
                      driver.assignedSubDistrictId,
                      isAr: isAr,
                    ),
              canChangeArea: !driver.hasActiveRide,
              onChangeWorkArea: onChangeWorkArea,
              onToggleOnline: onToggleOnline,
            ),
          ),
          StreamBuilder<WalletConfig>(
            stream: walletConfig,
            builder: (context, snapshot) {
              final config = snapshot.data ?? const WalletConfig();
              final blocked =
                  driver.walletStatus == 'blocked' ||
                  driver.walletBalanceIqd < config.minBalanceIqd;
              if (!blocked &&
                  driver.walletBalanceIqd > config.lowBalanceWarningIqd) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: AppBanner(
                  message: blocked
                      ? (isAr
                            ? 'المحفظة محظورة — اشحن لاستقبال الرحلات'
                            : 'Wallet blocked — recharge to receive trips')
                      : (isAr ? 'رصيد المحفظة منخفض' : 'Wallet balance is low'),
                  icon: Icons.warning_amber_outlined,
                  tone: blocked ? AppBannerTone.danger : AppBannerTone.warning,
                ),
              );
            },
          ),
          DriverRewardProgressCard(driver: driver),
          const SizedBox(height: 14),
          DriverDashboardDailyStatCards(driverId: driver.uid),
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: CustomerPalette.navy,
              ),
              onPressed: () =>
                  DriverTripHistoryScreen.open(context, driver.uid),
              icon: const Icon(Icons.receipt_long_outlined, size: 19),
              label: Text(l10n.myTripsTitle),
            ),
          ),
          DriverDeliveryOrdersPanel(driverId: driver.uid),
          const DriverDashboardAnnouncementsCard(),
        ],
      ),
    );
  }
}
