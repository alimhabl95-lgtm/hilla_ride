import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/features/admin/widgets/admin_wallet_withdrawals_tab.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Driver balances only. Promotional credit is set when a driver is approved.
class AdminSimpleFinancePage extends StatelessWidget {
  const AdminSimpleFinancePage({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final app = context.watch<AppState>();
    final money = NumberFormat.decimalPattern('en');

    return ColoredBox(
      color: const Color(0xFFF2F4F7),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            isAr ? 'المالية' : 'Finance',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            isAr
                ? 'الرصيد الترويجي للعمولة فقط وغير قابل للسحب. الرصيد القابل للسحب منفصل عنه.'
                : 'Promotional balance pays commission only and cannot be withdrawn. Withdrawable balance is separate.',
            style: const TextStyle(color: Color(0xFF667085)),
          ),
          const SizedBox(height: 16),
          StreamBuilder<List<DriverProfile>>(
            stream: app.adminService.watchAllDrivers(),
            builder: (context, snap) {
              final drivers = (snap.data ?? const <DriverProfile>[])
                  .where((d) => d.isApproved && !d.isRemoved)
                  .toList()
                ..sort((a, b) => a.name.compareTo(b.name));
              return Card(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: [
                      DataColumn(label: Text(isAr ? 'اسم السائق' : 'Driver name')),
                      DataColumn(label: Text(isAr ? 'الهاتف' : 'Phone')),
                      DataColumn(label: Text(isAr ? 'الرصيد الترويجي' : 'Promotional balance')),
                      DataColumn(label: Text(isAr ? 'الرصيد القابل للسحب' : 'Withdrawable balance')),
                    ],
                    rows: [
                      for (final driver in drivers)
                        DataRow(
                          cells: [
                            DataCell(Text(driver.name.isEmpty ? '—' : driver.name)),
                            DataCell(Text(driver.phone.isEmpty ? '—' : driver.phone)),
                            DataCell(Text(money.format(driver.walletWelcomeLockedIqd))),
                            DataCell(Text(money.format(
                              (driver.walletBalanceIqd -
                                      driver.walletWelcomeLockedIqd -
                                      driver.walletWithdrawalReservedIqd)
                                  .clamp(0, 1 << 31),
                            ))),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          Text(
            isAr ? 'طلبات السحب' : 'Withdrawal requests',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 720,
            child: Card(
              child: AdminWalletWithdrawalsTab(fare: const FareService(), isAr: isAr),
            ),
          ),
        ],
      ),
    );
  }
}
