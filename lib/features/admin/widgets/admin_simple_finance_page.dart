import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/promo_models.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/admin/screens/admin_driver_wallet_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_wallet_withdrawals_tab.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Wallets, welcome credit, promotional credit, compensation, and withdrawals.
class AdminSimpleFinancePage extends StatefulWidget {
  const AdminSimpleFinancePage({super.key});

  @override
  State<AdminSimpleFinancePage> createState() => _AdminSimpleFinancePageState();
}

class _AdminSimpleFinancePageState extends State<AdminSimpleFinancePage> {
  final _amount = TextEditingController();
  final _compensation = TextEditingController(text: '0');
  final _grantAmount = TextEditingController();
  final _grantNote = TextEditingController(text: 'رصيد ترويجي');
  final _driverQuery = TextEditingController();
  var _welcomeOn = true;
  var _loaded = false;
  var _compensationLoaded = false;
  var _busy = false;
  String _provinceId = '';
  String _districtId = '';
  String _subId = '';
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _compensation.dispose();
    _grantAmount.dispose();
    _grantNote.dispose();
    _driverQuery.dispose();
    super.dispose();
  }

  void _hydrate(WalletConfig config) {
    if (_loaded) return;
    _loaded = true;
    _welcomeOn = config.welcomeCreditEnabled && config.registrationBonusIqd > 0;
    _amount.text = '${config.registrationBonusIqd}';
  }

  Future<void> _saveWelcome(WalletConfig current) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    setState(() => _busy = true);
    try {
      final amount = int.tryParse(_amount.text.trim()) ?? 0;
      await context.read<AppState>().walletService.saveConfig(
            WalletConfig(
              minBalanceIqd: current.minBalanceIqd,
              lowBalanceWarningIqd: current.lowBalanceWarningIqd,
              minWithdrawalIqd: current.minWithdrawalIqd,
              maxWithdrawalIqd: current.maxWithdrawalIqd,
              withdrawalsEnabled: current.withdrawalsEnabled,
              registrationBonusIqd: amount < 0 ? 0 : amount,
              welcomeCreditEnabled: _welcomeOn && amount > 0,
              companySuperQiNumber: current.companySuperQiNumber,
              companySuperQiName: current.companySuperQiName,
              managerWhatsappNumber: current.managerWhatsappNumber,
              rechargeInstructionsEn: current.rechargeInstructionsEn,
              rechargeInstructionsAr: current.rechargeInstructionsAr,
              enabledMethods: current.enabledMethods,
            ),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'تم حفظ رصيد الترحيب' : 'Welcome credit saved')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveCompensation(LoyaltyConfig current) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final amount = int.tryParse(_compensation.text.trim()) ?? 0;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().promoService.saveLoyaltyConfig(
            LoyaltyConfig(
              enabled: current.enabled,
              ridesRequired: current.ridesRequired,
              repeats: current.repeats,
              compensationIqd: amount < 0 ? 0 : amount,
            ),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'تم حفظ تعويض المشوار المجاني' : 'Free-ride compensation saved')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _grant(DriverProfile driver) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final amount = int.tryParse(_grantAmount.text.trim()) ?? 0;
    final note = _grantNote.text.trim();
    if (amount <= 0 || note.isEmpty) {
      setState(() => _error = isAr ? 'أدخل المبلغ وسبباً' : 'Enter an amount and a note');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().walletService.adjustWallet(
            driverId: driver.uid,
            amountIqd: amount,
            note: note,
            promotional: true,
            idempotencyKey: 'PROMO-${driver.uid}-$amount-${DateTime.now().microsecondsSinceEpoch}',
          );
      if (!mounted) return;
      _grantAmount.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'تمت إضافة الرصيد الترويجي' : 'Promotional credit added')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final app = context.watch<AppState>();
    final catalog = ServiceAreaCatalog.instance;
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
                ? 'رصيد الترحيب للعمولة فقط وغير قابل للسحب. تعويض المشوار المجاني يذهب إلى الرصيد القابل للسحب.'
                : 'Welcome credit pays commission only and cannot be withdrawn. Free-ride compensation is withdrawable.',
            style: const TextStyle(color: Color(0xFF667085)),
          ),
          const SizedBox(height: 16),
          StreamBuilder<WalletConfig>(
            stream: app.walletService.watchConfig(),
            builder: (context, snap) {
              final config = snap.data ?? const WalletConfig();
              _hydrate(config);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(isAr ? 'رصيد ترحيب للسائقين الجدد' : 'Welcome credit for new drivers'),
                        subtitle: Text(
                          isAr
                              ? 'يُضاف مرة واحدة عند الموافقة'
                              : 'Added once when a driver is approved',
                        ),
                        value: _welcomeOn,
                        onChanged: (v) => setState(() => _welcomeOn = v),
                      ),
                      TextField(
                        controller: _amount,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: isAr ? 'المبلغ (د.ع)' : 'Amount (IQD)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _busy ? null : () => _saveWelcome(config),
                        child: Text(isAr ? 'حفظ' : 'Save'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          StreamBuilder<List<DriverProfile>>(
            stream: app.adminService.watchAllDrivers(),
            builder: (context, snap) {
              final all = (snap.data ?? const <DriverProfile>[])
                  .where((d) => d.isApproved && !d.isRemoved)
                  .toList();
              final query = _driverQuery.text.trim();
              final matches = all.where((d) {
                if (query.isEmpty) return true;
                return d.name.contains(query) || d.phone.contains(query);
              }).toList();
              final districts = catalog.districtsForProvince(_provinceId.isEmpty ? null : _provinceId);
              final subs = _districtId.isEmpty
                  ? const <ServiceSubDistrict>[]
                  : catalog.subsForDistrict(_districtId);
              final visible = all.where((d) {
                if (_districtId.isNotEmpty && d.assignedDistrictId != _districtId) return false;
                if (_subId.isNotEmpty && d.assignedSubDistrictId != _subId) return false;
                if (_provinceId.isNotEmpty && _districtId.isEmpty) {
                  final ids = districts.map((x) => x.id).toSet();
                  if (!ids.contains(d.assignedDistrictId)) return false;
                }
                return true;
              }).toList();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            isAr ? 'رصيد ترويجي لسائق' : 'Promotional credit for one driver',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _driverQuery,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: isAr ? 'اسم السائق أو هاتفه' : 'Driver name or phone',
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _grantAmount,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(labelText: isAr ? 'المبلغ (د.ع)' : 'Amount (IQD)'),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _grantNote,
                            decoration: InputDecoration(labelText: isAr ? 'السبب' : 'Note'),
                          ),
                          const SizedBox(height: 8),
                          for (final driver in matches.take(5))
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(driver.name.isEmpty ? driver.phone : driver.name),
                              subtitle: Text(driver.phone),
                              trailing: FilledButton(
                                onPressed: _busy ? null : () => _grant(driver),
                                child: Text(isAr ? 'إضافة' : 'Add'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isAr ? 'محافظ السائقين' : 'Driver wallets',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _provinceId,
                    decoration: InputDecoration(labelText: isAr ? 'المحافظة' : 'Governorate'),
                    items: [
                      DropdownMenuItem(value: '', child: Text(isAr ? 'الكل' : 'All')),
                      for (final p in catalog.provincesForAdminFilters)
                        DropdownMenuItem(
                          value: p.id,
                          child: Text(catalog.localizedProvinceName(p.id, isAr: isAr)),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _provinceId = v ?? '';
                      _districtId = '';
                      _subId = '';
                    }),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: districts.any((d) => d.id == _districtId) ? _districtId : '',
                    decoration: InputDecoration(labelText: isAr ? 'القضاء' : 'District'),
                    items: [
                      DropdownMenuItem(value: '', child: Text(isAr ? 'الكل' : 'All')),
                      for (final d in districts)
                        DropdownMenuItem(
                          value: d.id,
                          child: Text(catalog.localizedDistrictName(d.id, isAr: isAr)),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _districtId = v ?? '';
                      _subId = '';
                    }),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: subs.any((s) => s.id == _subId) ? _subId : '',
                    decoration: InputDecoration(labelText: isAr ? 'المنطقة' : 'Subdistrict'),
                    items: [
                      DropdownMenuItem(value: '', child: Text(isAr ? 'الكل' : 'All')),
                      for (final s in subs)
                        DropdownMenuItem(value: s.id, child: Text(isAr ? s.nameAr : s.nameEn)),
                    ],
                    onChanged: (v) => setState(() => _subId = v ?? ''),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        showCheckboxColumn: false,
                        columns: [
                          DataColumn(label: Text(isAr ? 'الاسم' : 'Name')),
                          DataColumn(label: Text(isAr ? 'الهاتف' : 'Phone')),
                          DataColumn(label: Text(isAr ? 'ترويجي' : 'Promotional')),
                          DataColumn(label: Text(isAr ? 'قابل للسحب' : 'Withdrawable')),
                        ],
                        rows: [
                          for (final driver in visible)
                            DataRow(
                              onSelectChanged: (_) {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => AdminDriverWalletScreen(
                                      driverId: driver.uid,
                                      driverName: driver.name,
                                      driverPhone: driver.phone,
                                    ),
                                  ),
                                );
                              },
                              cells: [
                                DataCell(Text(driver.name.isEmpty ? '—' : driver.name)),
                                DataCell(Text(driver.phone)),
                                DataCell(Text(money.format(driver.walletWelcomeLockedIqd))),
                                DataCell(Text(money.format(
                                  (driver.walletBalanceIqd - driver.walletWelcomeLockedIqd)
                                      .clamp(0, 1 << 31),
                                ))),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
          ],
          const SizedBox(height: 20),
          Text(
            isAr ? 'طلبات السحب' : 'Withdrawal requests',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 420,
            child: Card(
              child: AdminWalletWithdrawalsTab(fare: const FareService(), isAr: isAr),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            isAr ? 'تعويض المشاوير المجانية' : 'Free-ride compensation',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          StreamBuilder<LoyaltyConfig>(
            stream: app.promoService.watchLoyaltyConfig(),
            builder: (context, loyaltySnap) {
              final loyalty = loyaltySnap.data ?? const LoyaltyConfig();
              if (!_compensationLoaded && loyaltySnap.hasData) {
                _compensationLoaded = true;
                _compensation.text = '${loyalty.compensationIqd}';
              }
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _compensation,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: isAr ? 'تعويض السائق (د.ع)' : 'Driver compensation (IQD)',
                          helperText: isAr
                              ? '0 = أجر المشوار. يسري على المشاوير الجديدة فقط.'
                              : '0 = the quoted fare. Applies to newly booked rides.',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _busy ? null : () => _saveCompensation(loyalty),
                        child: Text(isAr ? 'حفظ التعويض' : 'Save compensation'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.doc('promotionStats/totals').snapshots(),
            builder: (context, snap) {
              final data = snap.data?.data() ?? const <String, dynamic>{};
              final amount = ((data['customerFreeRidesIqd'] as num?)?.toInt() ?? 0) +
                  ((data['legacyLoyaltyIqd'] as num?)?.toInt() ?? 0);
              final count = ((data['customerFreeRidesIqdCount'] as num?)?.toInt() ?? 0) +
                  ((data['legacyLoyaltyIqdCount'] as num?)?.toInt() ?? 0);
              return Card(
                child: ListTile(
                  title: Text(isAr ? 'تكلفة Hello Tuk-Tuk' : 'Hello Tuk-Tuk cost'),
                  subtitle: Text(
                    isAr
                        ? 'يُسجل تلقائياً بعد إكمال المشوار المجاني ويُضاف لرصيد السائق القابل للسحب'
                        : 'Recorded when a free ride is completed and paid into the driver withdrawable balance',
                  ),
                  trailing: Text('${money.format(amount)}\n$count'),
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('freeRideCompensations')
                .orderBy('createdAt', descending: true)
                .limit(40)
                .snapshots(),
            builder: (context, snap) {
              final docs = snap.data?.docs ?? const [];
              if (docs.isEmpty) {
                return Text(isAr ? 'لا توجد تعويضات بعد' : 'No compensation entries yet');
              }
              return Card(
                child: Column(
                  children: [
                    for (final doc in docs)
                      ListTile(
                        title: Text('${money.format((doc.data()['amountIqd'] as num?)?.toInt() ?? 0)} ${isAr ? 'د.ع' : 'IQD'}'),
                        subtitle: Text(
                          [
                            '${doc.data()['driverName'] ?? ''}'.trim().isEmpty
                                ? '${doc.data()['driverId'] ?? ''}'
                                : '${doc.data()['driverName']}',
                            '${doc.data()['rideNumber'] ?? ''}'.trim().isEmpty
                                ? '${doc.data()['rideId'] ?? ''}'
                                : '${doc.data()['rideNumber']}',
                            '${doc.data()['serviceArea'] ?? ''}',
                          ].where((part) => part.trim().isNotEmpty).join(' • '),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          Text(
            isAr ? 'التعويضات والحركات' : 'Compensation and transactions',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          StreamBuilder<List<WalletLedgerEntry>>(
            stream: app.walletService.watchRecentLedger(limit: 80),
            builder: (context, snap) {
              final rows = snap.data ?? const <WalletLedgerEntry>[];
              if (rows.isEmpty) {
                return Text(isAr ? 'لا توجد حركات' : 'No transactions yet');
              }
              return Card(
                child: Column(
                  children: [
                    for (final row in rows.take(40))
                      ListTile(
                        title: Text(row.displayDescription.isEmpty ? row.type.name : row.displayDescription),
                        subtitle: Text(row.referenceId),
                        trailing: Text(money.format(row.amountIqd)),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
