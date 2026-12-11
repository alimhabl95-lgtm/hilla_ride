import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/admin/screens/admin_driver_wallet_screen.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Dedicated Driver Wallet Management: balances, filters, low-balance list,
/// configurable threshold, and audited manual top-ups.
class AdminDriverWalletsPage extends StatefulWidget {
  const AdminDriverWalletsPage({super.key});

  @override
  State<AdminDriverWalletsPage> createState() => _AdminDriverWalletsPageState();
}

class _AdminDriverWalletsPageState extends State<AdminDriverWalletsPage> {
  static const _fare = FareService();
  final _searchCtrl = TextEditingController();
  final _minBalanceCtrl = TextEditingController();
  final _maxBalanceCtrl = TextEditingController();
  final _thresholdCtrl = TextEditingController();
  String? _districtFilter;
  var _savingThreshold = false;
  var _thresholdSeeded = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _minBalanceCtrl.dispose();
    _maxBalanceCtrl.dispose();
    _thresholdCtrl.dispose();
    super.dispose();
  }

  String _areaLabel(DriverProfile driver, bool isAr) {
    final catalog = ServiceAreaCatalog.instance;
    final provinceId = catalog.provinceIdForDistrict(driver.assignedDistrictId);
    final parts = <String>[
      if (provinceId != null && provinceId.isNotEmpty)
        catalog.localizedProvinceName(provinceId, isAr: isAr),
      if (driver.assignedDistrictId.isNotEmpty)
        catalog.localizedDistrictName(driver.assignedDistrictId, isAr: isAr),
      if (driver.assignedSubDistrictId.isNotEmpty)
        catalog.localizedSubName(driver.assignedSubDistrictId, isAr: isAr),
    ].where((p) => p.trim().isNotEmpty).toList();
    return parts.isEmpty ? '—' : parts.join(' • ');
  }

  /// Admin-facing wallet status: Normal / Low / Ride requests suspended.
  (String label, Color color) _walletStatusUi(
    DriverProfile driver,
    int threshold,
    bool isAr,
  ) {
    final suspended = driver.walletStatus == 'blocked' ||
        driver.walletBalanceIqd <= 0;
    if (suspended) {
      return (
        isAr
            ? 'موقوف عن الطلبات (رصيد غير كافٍ)'
            : 'Ride requests suspended (insufficient balance)',
        const Color(0xFFB42318),
      );
    }
    if (driver.walletStatus == 'low' ||
        driver.walletBalanceIqd <= threshold) {
      return (
        isAr ? 'رصيد منخفض' : 'Low balance',
        const Color(0xFFB54708),
      );
    }
    return (
      isAr ? 'رصيد طبيعي' : 'Normal balance',
      const Color(0xFF067647),
    );
  }

  List<DriverProfile> _filterDrivers(
    List<DriverProfile> all, {
    required String query,
    required int? minBal,
    required int? maxBal,
    required String? districtId,
  }) {
    final q = query.trim().toLowerCase();
    return all.where((d) {
      if (districtId != null &&
          districtId.isNotEmpty &&
          d.assignedDistrictId != districtId) {
        return false;
      }
      if (minBal != null && d.walletBalanceIqd < minBal) return false;
      if (maxBal != null && d.walletBalanceIqd > maxBal) return false;
      if (q.isEmpty) return true;
      final area = _areaLabel(d, false).toLowerCase();
      final areaAr = _areaLabel(d, true).toLowerCase();
      return d.name.toLowerCase().contains(q) ||
          d.phone.toLowerCase().contains(q) ||
          d.uid.toLowerCase().contains(q) ||
          area.contains(q) ||
          areaAr.contains(q) ||
          d.walletBalanceIqd.toString().contains(q);
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<void> _saveThreshold(bool isAr, WalletConfig current) async {
    final value = int.tryParse(_thresholdCtrl.text.trim().replaceAll(',', ''));
    if (value == null || value < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'أدخل حداً صالحاً' : 'Enter a valid threshold',
          ),
        ),
      );
      return;
    }
    setState(() => _savingThreshold = true);
    try {
      await context.read<AppState>().walletService.saveConfig(
            WalletConfig(
              minBalanceIqd: current.minBalanceIqd,
              lowBalanceWarningIqd: value,
              minWithdrawalIqd: current.minWithdrawalIqd,
              maxWithdrawalIqd: current.maxWithdrawalIqd,
              withdrawalsEnabled: current.withdrawalsEnabled,
              registrationBonusIqd: current.registrationBonusIqd,
              welcomeCreditEnabled: current.welcomeCreditEnabled,
              companySuperQiNumber: current.companySuperQiNumber,
              companySuperQiName: current.companySuperQiName,
              managerWhatsappNumber: current.managerWhatsappNumber,
              rechargeInstructionsEn: current.rechargeInstructionsEn,
              rechargeInstructionsAr: current.rechargeInstructionsAr,
              enabledMethods: current.enabledMethods,
              superQi: current.superQi,
              zainCash: current.zainCash,
            ),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'تم حفظ حد التنبيه' : 'Low-balance threshold saved',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _savingThreshold = false);
    }
  }

  void _openDriver(DriverProfile driver) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AdminDriverWalletScreen(
          driverId: driver.uid,
          driverName: driver.name,
          driverPhone: driver.phone,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final app = context.watch<AppState>();
    final money = NumberFormat.decimalPattern('en');
    final districts = ServiceAreaCatalog.instance.districtsForAdminFilters;

    return ColoredBox(
      color: const Color(0xFFF2F4F7),
      child: StreamBuilder<WalletConfig>(
        stream: app.walletService.watchConfig(),
        builder: (context, configSnap) {
          final config = configSnap.data ?? const WalletConfig();
          if (!_thresholdSeeded && configSnap.hasData) {
            _thresholdSeeded = true;
            _thresholdCtrl.text = config.lowBalanceWarningIqd.toString();
          }
          final threshold = config.lowBalanceWarningIqd;

          return StreamBuilder<List<DriverProfile>>(
            stream: app.adminService.watchAllDrivers(),
            builder: (context, snap) {
              final approved = (snap.data ?? const <DriverProfile>[])
                  .where((d) => d.isApproved && !d.isRemoved)
                  .toList();
              final minBal = int.tryParse(
                _minBalanceCtrl.text.trim().replaceAll(',', ''),
              );
              final maxBal = int.tryParse(
                _maxBalanceCtrl.text.trim().replaceAll(',', ''),
              );
              final filtered = _filterDrivers(
                approved,
                query: _searchCtrl.text,
                minBal: minBal,
                maxBal: maxBal,
                districtId: _districtFilter,
              );
              final lowBalance = approved
                  .where((d) => d.walletBalanceIqd <= threshold)
                  .toList()
                ..sort(
                  (a, b) => a.walletBalanceIqd.compareTo(b.walletBalanceIqd),
                );

              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    isAr ? 'إدارة محافظ السائقين' : 'Driver Wallet Management',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isAr
                        ? 'أرصدة فورية بالدينار العراقي، سجل العمليات، تنبيهات الرصيد المنخفض، وشحن إداري يدوي.'
                        : 'Live IQD balances, full ledgers, low-balance alerts, and manual administrative top-ups.',
                    style: const TextStyle(color: Color(0xFF667085)),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isAr
                                ? 'حد تنبيه الرصيد المنخفض'
                                : 'Low-balance alert threshold',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isAr
                                ? 'يُشعر السائق مرة واحدة يومياً طالما بقي الرصيد عند الحد أو أقل، ويتوقف تلقائياً بعد تجاوز الحد. الافتراضي 2000 د.ع.'
                                : 'Notifies each driver once per day while balance stays at or below this amount, and stops automatically after recovery. Default is 2,000 IQD.',
                            style: const TextStyle(
                              color: Color(0xFF667085),
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _thresholdCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  decoration: InputDecoration(
                                    labelText: isAr
                                        ? 'الحد (د.ع)'
                                        : 'Threshold (IQD)',
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              FilledButton(
                                onPressed: _savingThreshold
                                    ? null
                                    : () => _saveThreshold(isAr, config),
                                child: _savingThreshold
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Text(isAr ? 'حفظ' : 'Save'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${isAr ? 'الحد الحالي' : 'Current'}: ${money.format(threshold)} IQD',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFB54708),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    color: const Color(0xFFFFF7ED),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                color: Color(0xFFB54708),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  isAr
                                      ? 'سائقون برصيد منخفض (${lowBalance.length})'
                                      : 'Drivers with low wallet balance (${lowBalance.length})',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFFB54708),
                                      ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (lowBalance.isEmpty)
                            Text(
                              isAr
                                  ? 'لا يوجد سائقون تحت الحد حالياً.'
                                  : 'No drivers are at or below the threshold.',
                            )
                          else
                            ...lowBalance.take(40).map(
                                  (d) => ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      d.name.isEmpty ? d.uid : d.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      [
                                        d.phone.isEmpty ? '—' : d.phone,
                                        _areaLabel(d, isAr),
                                      ].join(' · '),
                                    ),
                                    trailing: Text(
                                      _fare.formatIqd(
                                        d.walletBalanceIqd,
                                        locale: isAr ? 'ar' : 'en',
                                      ),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFFB54708),
                                      ),
                                    ),
                                    onTap: () => _openDriver(d),
                                  ),
                                ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isAr ? 'بحث وتصفية' : 'Search & filters',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search),
                              hintText: isAr
                                  ? 'اسم، هاتف، منطقة، أو رصيد'
                                  : 'Name, phone, area, or balance',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              SizedBox(
                                width: 220,
                                child: DropdownButtonFormField<String?>(
                                  value: _districtFilter,
                                  decoration: InputDecoration(
                                    labelText:
                                        isAr ? 'منطقة العمل' : 'Work area',
                                    border: const OutlineInputBorder(),
                                  ),
                                  items: [
                                    DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text(
                                        isAr ? 'كل المناطق' : 'All areas',
                                      ),
                                    ),
                                    for (final d in districts)
                                      DropdownMenuItem<String?>(
                                        value: d.id,
                                        child: Text(
                                          isAr ? d.nameAr : d.nameEn,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _districtFilter = v),
                                ),
                              ),
                              SizedBox(
                                width: 160,
                                child: TextField(
                                  controller: _minBalanceCtrl,
                                  onChanged: (_) => setState(() {}),
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: isAr
                                        ? 'أدنى رصيد'
                                        : 'Min balance',
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 160,
                                child: TextField(
                                  controller: _maxBalanceCtrl,
                                  onChanged: (_) => setState(() {}),
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: isAr
                                        ? 'أعلى رصيد'
                                        : 'Max balance',
                                    border: const OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isAr
                        ? 'جميع السائقين (${filtered.length})'
                        : 'All drivers (${filtered.length})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: snap.connectionState == ConnectionState.waiting &&
                            !snap.hasData
                        ? const Padding(
                            padding: EdgeInsets.all(32),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columns: [
                                DataColumn(
                                  label: Text(isAr ? 'الاسم' : 'Name'),
                                ),
                                DataColumn(
                                  label: Text(isAr ? 'الهاتف' : 'Phone'),
                                ),
                                DataColumn(
                                  label:
                                      Text(isAr ? 'منطقة العمل' : 'Work area'),
                                ),
                                DataColumn(
                                  label: Text(
                                    isAr ? 'الرصيد (د.ع)' : 'Balance (IQD)',
                                  ),
                                ),
                                DataColumn(
                                  label: Text(isAr ? 'الحالة' : 'Status'),
                                ),
                                DataColumn(
                                  label: Text(isAr ? 'إجراء' : 'Action'),
                                ),
                              ],
                              rows: [
                                for (final d in filtered)
                                  DataRow(
                                    cells: [
                                      DataCell(
                                        Text(
                                          d.name.isEmpty ? '—' : d.name,
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          d.phone.isEmpty ? '—' : d.phone,
                                        ),
                                      ),
                                      DataCell(Text(_areaLabel(d, isAr))),
                                      DataCell(
                                        Text(
                                          money.format(d.walletBalanceIqd),
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: d.walletBalanceIqd <=
                                                    threshold
                                                ? const Color(0xFFB54708)
                                                : const Color(0xFF0F766E),
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Builder(
                                          builder: (_) {
                                            final (label, color) =
                                                _walletStatusUi(
                                              d,
                                              threshold,
                                              isAr,
                                            );
                                            return Text(
                                              label,
                                              style: TextStyle(
                                                color: color,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      DataCell(
                                        TextButton(
                                          onPressed: () => _openDriver(d),
                                          child: Text(
                                            isAr
                                                ? 'المحفظة والسجل'
                                                : 'Wallet & ledger',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
