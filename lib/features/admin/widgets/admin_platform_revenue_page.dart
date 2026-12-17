import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/commission_config.dart';
import 'package:hilla_ride/core/models/commission_rate_history.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Platform commission settings + commission revenue analytics.
class AdminPlatformRevenuePage extends StatefulWidget {
  const AdminPlatformRevenuePage({super.key});

  @override
  State<AdminPlatformRevenuePage> createState() =>
      _AdminPlatformRevenuePageState();
}

class _AdminPlatformRevenuePageState extends State<AdminPlatformRevenuePage> {
  final _percentCtrl = TextEditingController();
  var _saving = false;
  var _percentSeeded = false;

  @override
  void dispose() {
    _percentCtrl.dispose();
    super.dispose();
  }

  DateTime get _todayStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  DateTime get _weekStart => _todayStart.subtract(Duration(days: _todayStart.weekday - 1));

  DateTime get _monthStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month, 1);
  }

  bool _isCompletedCommissionRide(Ride r) {
    return r.status == RideStatus.completed &&
        r.platformCommissionIqd > 0 &&
        !r.privateTesting;
  }

  int _sumCommission(Iterable<Ride> rides, DateTime? since) {
    var sum = 0;
    for (final r in rides) {
      if (!_isCompletedCommissionRide(r)) continue;
      final t = r.completedAt ?? r.createdAt;
      if (since != null && (t == null || t.isBefore(since))) continue;
      sum += r.platformCommissionIqd;
    }
    return sum;
  }

  String _areaLabel(Ride r, bool isAr) {
    final catalog = ServiceAreaCatalog.instance;
    final parts = <String>[
      if (r.districtId.isNotEmpty)
        catalog.localizedDistrictName(r.districtId, isAr: isAr),
      if (r.subDistrictId.isNotEmpty)
        catalog.localizedSubName(r.subDistrictId, isAr: isAr),
    ].where((p) => p.trim().isNotEmpty).toList();
    return parts.isEmpty ? '—' : parts.join(' • ');
  }

  String _fmtPct(double value) {
    return value
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'0+$'), '')
        .replaceAll(RegExp(r'\.$'), '');
  }

  Future<void> _savePercent(bool isAr, CommissionConfig current) async {
    final raw = double.tryParse(_percentCtrl.text.trim().replaceAll(',', ''));
    if (raw == null || raw < 0 || raw > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'أدخل نسبة بين 0 و 100'
                : 'Enter a percentage between 0 and 100',
          ),
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isAr ? 'تأكيد نسبة العمولة' : 'Confirm commission rate',
        ),
        content: Text(
          isAr
              ? 'تغيير عمولة المنصة من ${_fmtPct(current.platformPercent)}% إلى ${_fmtPct(raw)}%؟\n\nتسري فوراً على المشاوير التي تُطلب بعد وقت الحفظ (بتوقيت بغداد). المشاوير الحالية والمكتملة تحتفظ بنسبةها الأصلية.'
              : 'Change platform commission from ${_fmtPct(current.platformPercent)}% to ${_fmtPct(raw)}%?\n\nApplies immediately to rides requested after the save time (Baghdad time). Existing, accepted, ongoing, and completed rides keep their original rate.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isAr ? 'تأكيد' : 'Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final saved = await context.read<AppState>().commissionService.saveConfig(
            CommissionConfig(platformPercent: raw),
          );
      if (!mounted) return;
      _percentCtrl.text = _fmtPct(saved.platformPercent);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تم حفظ نسبة العمولة — تسري على المشاوير الجديدة فوراً'
                : 'Commission rate saved — applies to new ride requests immediately',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final app = context.watch<AppState>();
    final money = NumberFormat.decimalPattern('en');
    final historyStart = _monthStart.subtract(const Duration(days: 60));

    return ColoredBox(
      color: const Color(0xFFF2F4F7),
      child: StreamBuilder<CommissionConfig>(
        stream: app.commissionService.watchConfig(),
        builder: (context, configSnap) {
          final config = configSnap.data ?? CommissionConfig.defaults;
          // Seed once from the first stream value (defaults included) so the
          // editable field is never blank while the current rate is visible.
          if (!_percentSeeded) {
            _percentSeeded = true;
            final seeded = _fmtPct(config.platformPercent);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _percentCtrl.text == seeded) return;
              _percentCtrl.text = seeded;
            });
            if (_percentCtrl.text.isEmpty) {
              _percentCtrl.text = seeded;
            }
          }

          return StreamBuilder<List<Ride>>(
            stream: app.adminService.watchCompletedRidesSince(
              historyStart,
              limit: 2000,
            ),
            builder: (context, ridesSnap) {
              final rides = ridesSnap.data ?? const <Ride>[];
              final today = _sumCommission(rides, _todayStart);
              final week = _sumCommission(rides, _weekStart);
              final month = _sumCommission(rides, _monthStart);

              return StreamBuilder<List<DriverProfile>>(
                stream: app.adminService.watchAllDrivers(),
                builder: (context, driversSnap) {
                  final drivers = (driversSnap.data ?? const <DriverProfile>[])
                      .where((d) => d.isApproved && !d.isRemoved)
                      .toList();
                  final totalLifetime = drivers.fold<int>(
                    0,
                    (s, d) => s + d.totalPlatformCommissionIqd,
                  );

                  final byDriver = <String, int>{};
                  final byArea = <String, int>{};
                  final driverNames = {
                    for (final d in drivers) d.uid: d.name,
                  };
                  for (final r in rides) {
                    if (!_isCompletedCommissionRide(r)) continue;
                    final t = r.completedAt ?? r.createdAt;
                    if (t == null || t.isBefore(_monthStart)) continue;
                    final did = r.driverId ?? '';
                    if (did.isNotEmpty) {
                      byDriver[did] = (byDriver[did] ?? 0) + r.platformCommissionIqd;
                    }
                    final area = _areaLabel(r, isAr);
                    byArea[area] = (byArea[area] ?? 0) + r.platformCommissionIqd;
                  }
                  final driverRows = byDriver.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value));
                  final areaRows = byArea.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value));

                  final history = rides
                      .where(_isCompletedCommissionRide)
                      .toList()
                    ..sort((a, b) {
                      final at = a.completedAt ?? a.createdAt ?? DateTime(1970);
                      final bt = b.completedAt ?? b.createdAt ?? DateTime(1970);
                      return bt.compareTo(at);
                    });

                  return ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(
                        isAr
                            ? 'عمولة المنصة والإيرادات'
                            : 'Platform commission & revenue',
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isAr
                            ? 'النسبة الافتراضية 10%. تُثبَّت النسبة عند إنشاء طلب المشوار وتُخصم مرة واحدة عند إكمال الرحلة فقط. التواريخ بتوقيت بغداد.'
                            : 'Default rate is 10%. The rate is stored permanently when a ride is requested and deducted once on completion. Timestamps use Baghdad time.',
                        style: const TextStyle(color: Color(0xFF667085)),
                      ),
                      const SizedBox(height: 16),
                      Card(
                        key: const Key('commission_rate_editor'),
                        color: const Color(0xFFECFDF5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(
                            color: Color(0xFF0F766E),
                            width: 1.5,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                isAr
                                    ? 'تعديل نسبة عمولة المنصة'
                                    : 'Edit platform commission percentage',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isAr
                                    ? 'أدخل النسبة الجديدة ثم اضغط «حفظ التغييرات». تسري على المشاوير الجديدة فقط.'
                                    : 'Enter the new rate, then tap Save Changes. Applies to newly requested rides only.',
                                style: const TextStyle(
                                  color: Color(0xFF667085),
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '${isAr ? 'النسبة الحالية' : 'Current rate'}: ${_fmtPct(config.platformPercent)}%',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: Color(0xFF0F766E),
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                key: const Key('commission_percent_field'),
                                controller: _percentCtrl,
                                enabled: !_saving,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.]'),
                                  ),
                                ],
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white,
                                  labelText: isAr
                                      ? 'نسبة العمولة الجديدة (0–100)'
                                      : 'New commission percent (0–100)',
                                  hintText: '10',
                                  suffixText: '%',
                                  border: const OutlineInputBorder(),
                                  enabledBorder: const OutlineInputBorder(
                                    borderSide: BorderSide(
                                      color: Color(0xFF0F766E),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                key: const Key('commission_save_button'),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                  backgroundColor: const Color(0xFF0F766E),
                                ),
                                onPressed: _saving
                                    ? null
                                    : () => _savePercent(isAr, config),
                                icon: _saving
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.save_outlined),
                                label: Text(
                                  isAr ? 'حفظ التغييرات' : 'Save Changes',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      StreamBuilder<List<CommissionRateHistoryEntry>>(
                        stream: app.commissionService.watchRateHistory(),
                        builder: (context, histSnap) {
                          final entries =
                              histSnap.data ?? const <CommissionRateHistoryEntry>[];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isAr
                                        ? 'سجل تغييرات نسبة العمولة'
                                        : 'Commission rate change history',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isAr
                                        ? 'السابقة → الجديدة · وقت السريان (بغداد) · المسؤول'
                                        : 'Previous → new · effective time (Baghdad) · administrator',
                                    style: const TextStyle(
                                      color: Color(0xFF667085),
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  if (entries.isEmpty)
                                    Text(
                                      isAr
                                          ? 'لا توجد تغييرات مسجّلة بعد.'
                                          : 'No rate changes recorded yet.',
                                    )
                                  else
                                    for (final e in entries.take(40))
                                      ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(
                                          '${_fmtPct(e.previousPercent)}% → ${_fmtPct(e.newPercent)}%',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        subtitle: Text(
                                          [
                                            formatBaghdadDateTime(e.effectiveAt),
                                            if (e.adminName.isNotEmpty)
                                              e.adminName
                                            else if (e.adminId.isNotEmpty)
                                              e.adminId,
                                          ].join(' · '),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _MetricCard(
                            title: isAr ? 'اليوم' : 'Today',
                            value: money.format(today),
                          ),
                          _MetricCard(
                            title: isAr ? 'هذا الأسبوع' : 'This week',
                            value: money.format(week),
                          ),
                          _MetricCard(
                            title: isAr ? 'هذا الشهر' : 'This month',
                            value: money.format(month),
                          ),
                          _MetricCard(
                            title: isAr ? 'الإجمالي' : 'Total',
                            value: money.format(totalLifetime),
                            highlight: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Text(
                        isAr
                            ? 'إيراد العمولة حسب السائق (هذا الشهر)'
                            : 'Commission by driver (this month)',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        child: driverRows.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(
                                  isAr
                                      ? 'لا توجد عمولات مكتملة هذا الشهر'
                                      : 'No completed commission this month',
                                ),
                              )
                            : Column(
                                children: [
                                  for (final e in driverRows.take(40))
                                    ListTile(
                                      title: Text(
                                        (driverNames[e.key] ?? '').isEmpty
                                            ? e.key
                                            : driverNames[e.key]!,
                                      ),
                                      trailing: Text(
                                        '${money.format(e.value)} IQD',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        isAr
                            ? 'إيراد العمولة حسب منطقة العمل (هذا الشهر)'
                            : 'Commission by work area (this month)',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        child: areaRows.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(
                                  isAr ? 'لا بيانات' : 'No data',
                                ),
                              )
                            : Column(
                                children: [
                                  for (final e in areaRows.take(40))
                                    ListTile(
                                      title: Text(e.key),
                                      trailing: Text(
                                        '${money.format(e.value)} IQD',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        isAr
                            ? 'سجل معاملات العمولة'
                            : 'Commission transaction history',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        child: ridesSnap.connectionState ==
                                    ConnectionState.waiting &&
                                !ridesSnap.hasData
                            ? const Padding(
                                padding: EdgeInsets.all(32),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            : SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  columns: [
                                    DataColumn(
                                      label: Text(isAr ? 'المشوار' : 'Ride'),
                                    ),
                                    DataColumn(
                                      label: Text(isAr ? 'الأجرة' : 'Fare'),
                                    ),
                                    DataColumn(
                                      label: Text(isAr ? 'النسبة' : '%'),
                                    ),
                                    DataColumn(
                                      label: Text(
                                        isAr ? 'المخصوم' : 'Deducted',
                                      ),
                                    ),
                                    DataColumn(
                                      label: Text(isAr ? 'التاريخ' : 'Date'),
                                    ),
                                  ],
                                  rows: [
                                    for (final r in history.take(150))
                                      DataRow(
                                        cells: [
                                          DataCell(
                                            Text(
                                              r.rideNumber.isNotEmpty
                                                  ? r.rideNumber
                                                  : r.id,
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              money.format(r.fareAmountIqd),
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              '${(r.commissionPercent ?? 0).toStringAsFixed(1)}%',
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              money.format(
                                                r.platformCommissionIqd,
                                              ),
                                            ),
                                          ),
                                          DataCell(
                                            Text(
                                              (r.completedAt ?? r.createdAt)
                                                      ?.toLocal()
                                                      .toString()
                                                      .substring(0, 16) ??
                                                  '—',
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isAr
                            ? 'ملاحظة: الشحن الإداري اليدوي لا يُحسب ضمن إيراد العمولة.'
                            : 'Note: Manual administrative wallet credits are not included in commission revenue.',
                        style: const TextStyle(
                          color: Color(0xFF667085),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    this.highlight = false,
  });

  final String title;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 180,
      child: Card(
        color: highlight ? const Color(0xFFECFDF5) : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xFF667085),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '$value IQD',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: highlight
                          ? const Color(0xFF047857)
                          : const Color(0xFF101828),
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
