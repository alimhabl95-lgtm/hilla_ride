import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/promotion_models.dart';
import 'package:hilla_ride/core/services/promotion_service.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ui_kit.dart';
import 'package:intl/intl.dart';

/// Shows platform spend already recorded in Firestore (`promotionStats`) and
/// operational volume available without GCP Billing API. Google Cloud invoice
/// figures require BigQuery export + viewer roles (listed below; not activated).
class AdminCostMonitoringScreen extends StatefulWidget {
  const AdminCostMonitoringScreen({super.key});

  @override
  State<AdminCostMonitoringScreen> createState() =>
      _AdminCostMonitoringScreenState();
}

class _AdminCostMonitoringScreenState extends State<AdminCostMonitoringScreen> {
  final _promo = PromotionService();
  var _opsLoading = true;
  String? _opsError;
  int _rides24h = 0;
  int _cancelled24h = 0;
  int _completed24h = 0;
  int _activeDrivers = 0;
  int _openSupport = 0;

  @override
  void initState() {
    super.initState();
    _loadOps();
  }

  String _monthKey([DateTime? when]) {
    final d = when ?? DateTime.now().toUtc();
    final m = d.month.toString().padLeft(2, '0');
    return '${d.year}-$m';
  }

  Future<void> _loadOps() async {
    setState(() {
      _opsLoading = true;
      _opsError = null;
    });
    try {
      final db = FirebaseFirestore.instance;
      final since = DateTime.now().toUtc().subtract(const Duration(hours: 24));
      final sinceTs = Timestamp.fromDate(since);

      final ridesSnap = await db
          .collection('rides')
          .where('createdAt', isGreaterThanOrEqualTo: sinceTs)
          .orderBy('createdAt', descending: true)
          .limit(500)
          .get();

      var cancelled = 0;
      var completed = 0;
      for (final doc in ridesSnap.docs) {
        final status = '${doc.data()['status'] ?? ''}'.toLowerCase();
        if (status == 'cancelled') cancelled += 1;
        if (status == 'completed') completed += 1;
      }

      final driversSnap = await db
          .collection('drivers')
          .where('isOnline', isEqualTo: true)
          .limit(200)
          .get();

      var openSupport = 0;
      try {
        final supportSnap = await db
            .collection('supportThreads')
            .where('status', isEqualTo: 'open')
            .limit(100)
            .get();
        openSupport = supportSnap.size;
      } catch (_) {
        // Collection name / index may differ; leave zero.
      }

      if (!mounted) return;
      setState(() {
        _rides24h = ridesSnap.size;
        _cancelled24h = cancelled;
        _completed24h = completed;
        _activeDrivers = driversSnap.size;
        _openSupport = openSupport;
        _opsLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _opsLoading = false;
        _opsError = '$error';
      });
    }
  }

  String _iqd(int value) {
    final fmt = NumberFormat.decimalPattern();
    return '${fmt.format(value)} IQD';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final month = _monthKey();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AdminToolbar(
          title: isAr ? 'مراقبة التكاليف' : 'Cost monitoring',
          subtitle: isAr
              ? 'أرقام المنصة المسجّلة فعلياً. فاتورة Google Cloud تتطلب ربطاً منفصلاً.'
              : 'Live platform spend already recorded. Google Cloud invoices need a separate link.',
          actions: [
            IconButton(
              tooltip: isAr ? 'تحديث' : 'Refresh',
              onPressed: _opsLoading ? null : _loadOps,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          isAr ? 'إنفاق المنصة (مسجّل)' : 'Platform spend (recorded)',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        StreamBuilder<PromotionExpenseStats>(
          stream: _promo.watchExpenses(month),
          builder: (context, monthSnap) {
            return StreamBuilder<PromotionExpenseStats>(
              stream: _promo.watchExpenses('totals'),
              builder: (context, totalSnap) {
                final m = monthSnap.data ?? const PromotionExpenseStats({});
                final t = totalSnap.data ?? const PromotionExpenseStats({});
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 200,
                      child: AdminKpiTile(
                        label: isAr ? 'هذا الشهر' : 'This month',
                        value: _iqd(m.helloxTotal),
                        icon: Icons.calendar_month_outlined,
                        accent: AdminChrome.brandOrange,
                      ),
                    ),
                    SizedBox(
                      width: 200,
                      child: AdminKpiTile(
                        label: isAr ? 'الإجمالي' : 'All time',
                        value: _iqd(t.helloxTotal),
                        icon: Icons.account_balance_wallet_outlined,
                        accent: AdminChrome.info,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
        const SizedBox(height: 12),
        StreamBuilder<PromotionExpenseStats>(
          stream: _promo.watchExpenses(month),
          builder: (context, snap) {
            final stats = snap.data ?? const PromotionExpenseStats({});
            return AdminSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isAr
                        ? 'تفصيل إنفاق المكافآت ($month)'
                        : 'Rewards spend breakdown ($month)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  for (final field in PromotionExpenseStats.helloxFields)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(expenseFieldLabel(field, isAr)),
                          ),
                          Text(_iqd(stats.value(field))),
                          const SizedBox(width: 12),
                          Text('×${stats.count(field)}'),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        Text(
          isAr ? 'حجم التشغيل (آخر 24 ساعة)' : 'Operations volume (last 24h)',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (_opsError != null)
          Text(_opsError!, style: const TextStyle(color: AdminChrome.danger)),
        if (_opsLoading) const LinearProgressIndicator(),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 160,
              child: AdminKpiTile(
                label: isAr ? 'مشاوير جديدة' : 'New rides',
                value: '$_rides24h',
                icon: Icons.route_outlined,
                accent: AdminChrome.brandOrange,
              ),
            ),
            SizedBox(
              width: 160,
              child: AdminKpiTile(
                label: isAr ? 'مكتملة' : 'Completed',
                value: '$_completed24h',
                icon: Icons.check_circle_outline,
                accent: AdminChrome.success,
              ),
            ),
            SizedBox(
              width: 160,
              child: AdminKpiTile(
                label: isAr ? 'ملغاة' : 'Cancelled',
                value: '$_cancelled24h',
                icon: Icons.cancel_outlined,
                accent: AdminChrome.warning,
              ),
            ),
            SizedBox(
              width: 160,
              child: AdminKpiTile(
                label: isAr ? 'سائقون متصلون' : 'Drivers online',
                value: '$_activeDrivers',
                icon: Icons.badge_outlined,
                accent: AdminChrome.info,
              ),
            ),
            SizedBox(
              width: 160,
              child: AdminKpiTile(
                label: isAr ? 'دعم مفتوح' : 'Open support',
                value: '$_openSupport',
                icon: Icons.support_agent_outlined,
                accent: AdminChrome.danger,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        AdminSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isAr
                    ? 'فاتورة Google Cloud (غير مفعّلة)'
                    : 'Google Cloud billing (not activated)',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                isAr
                    ? 'لا تُعرض مبالغ GCP هنا لأنها غير مربوطة. قبل التفعيل يلزم:'
                    : 'GCP invoice amounts are not shown here because billing export is not linked. Before activation you need:',
              ),
              const SizedBox(height: 8),
              Text(
                isAr
                    ? '1) تفعيل Billing export إلى BigQuery على حساب الفوترة.\n'
                        '2) صلاحيات Billing Viewer و Monitoring Viewer لحساب الخدمة أو المشرف.\n'
                        '3) واجهة Cloud Monitoring / Cloud Billing API مفعّلة على المشروع.\n'
                        '4) موافقة منفصلة قبل ربط لوحة الإدارة ببيانات الفاتورة.'
                    : '1) Enable Billing export to BigQuery on the billing account.\n'
                        '2) Grant Billing Viewer and Monitoring Viewer to the dashboard/service account.\n'
                        '3) Enable Cloud Monitoring and Cloud Billing API on the project.\n'
                        '4) Separate approval before wiring invoice data into Admin.',
              ),
              const SizedBox(height: 8),
              Text(
                isAr
                    ? 'بحث الأماكن للزبائن يعتمد القاعدة المحلية ولا يستدعي Google Places مع كل حرف.'
                    : 'Customer place search uses the local catalog and does not call Google Places on each keystroke.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
