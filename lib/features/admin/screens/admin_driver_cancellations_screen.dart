import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';

/// Cancellation monitoring. Penalties stay off until an admin saves
/// enabled=true. Nothing here changes customer booking.
class AdminDriverCancellationsScreen extends StatefulWidget {
  const AdminDriverCancellationsScreen({super.key});

  @override
  State<AdminDriverCancellationsScreen> createState() =>
      _AdminDriverCancellationsScreenState();
}

class _AdminDriverCancellationsScreenState
    extends State<AdminDriverCancellationsScreen> {
  final _search = TextEditingController();
  var _enabled = false;
  var _autoRestrict = false;
  var _amount = 500;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    unawaitedConfig();
  }

  Future<void> unawaitedConfig() async {
    final doc = await FirebaseFirestore.instance
        .collection('config')
        .doc('driverCancellationPenalties')
        .get();
    final data = doc.data() ?? const {};
    if (!mounted) return;
    setState(() {
      _enabled = data['enabled'] == true;
      _autoRestrict = data['autoRestrict'] == true;
      _amount = (data['penaltyAmountIqd'] as num?)?.toInt() ?? 500;
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final reason = await _askReason();
    if (reason == null || reason.isEmpty) return;
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('adminDriverCancellationAction')
          .call({
        'action': 'saveConfig',
        'reason': reason,
        'config': {
          'enabled': _enabled,
          'autoRestrict': _autoRestrict,
          'penaltyAmountIqd': _amount,
          'warningThreshold': 3,
          'restrictionThreshold': 5,
          'restrictionDurationHours': 24,
          'monitoringPeriodDays': 7,
        },
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ إعدادات الإلغاء')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askReason() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('سبب الإجراء'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(hintText: 'اكتب السبب'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    return ColoredBox(
      color: AdminChrome.contentBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'إدارة إلغاءات السائقين والغرامات',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const Text(
                  'الغرامات والقيود التلقائية متوقفة إلى أن يتم تفعيلها هنا. لا تُطبَّق على الرحلات القديمة.',
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تفعيل غرامة الإلغاء'),
                  value: _enabled,
                  onChanged: (value) => setState(() => _enabled = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تقييد تلقائي عند تكرار الإلغاء'),
                  value: _autoRestrict,
                  onChanged: (value) => setState(() => _autoRestrict = value),
                ),
                Row(
                  children: [
                    const Text('مبلغ الغرامة (د.ع)'),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 120,
                      child: TextField(
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(hintText: '$_amount'),
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          if (parsed != null) _amount = parsed;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: _busy ? null : _save,
                      child: const Text('حفظ'),
                    ),
                  ],
                ),
                TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    hintText: 'بحث بالاسم أو الهاتف',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('drivers')
                  .limit(200)
                  .snapshots(),
              builder: (context, snapshot) {
                final docs = (snapshot.data?.docs ?? []).where((doc) {
                  if (query.isEmpty) return true;
                  final data = doc.data();
                  final name = '${data['name'] ?? ''}';
                  final phone = '${data['phone'] ?? ''}';
                  return name.contains(query) || phone.contains(query);
                }).toList();
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('السائق')),
                        DataColumn(label: Text('الهاتف')),
                        DataColumn(label: Text('المنطقة')),
                        DataColumn(label: Text('الحالة')),
                        DataColumn(label: Text('متصل')),
                        DataColumn(label: Text('إلغاءات')),
                        DataColumn(label: Text('غير مبرر')),
                        DataColumn(label: Text('غرامات')),
                        DataColumn(label: Text('مستحق')),
                        DataColumn(label: Text('تقييد')),
                        DataColumn(label: Text('إجراء')),
                      ],
                      rows: [
                        for (final doc in docs)
                          _row(doc.id, doc.data()),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  DataRow _row(String id, Map<String, dynamic> data) {
    final restricted = data['cancellationRestrictionEnforced'] == true;
    final online = data['isOnline'] == true;
    final stale = _stale(data['locationUpdatedAt']);
    final seen = _stale(data['lastSeenAt']);
    final availability = !online
        ? 'غير متصل'
        : data['hasActiveRide'] == true
            ? 'مشغول'
            : seen
                ? 'انقطع الاتصال'
                : stale
                    ? 'متصل وموقع قديم'
                    : 'متصل ومؤهل';
    return DataRow(cells: [
      DataCell(Text('${data['name'] ?? id}')),
      DataCell(Text('${data['phone'] ?? ''}')),
      DataCell(Text('${data['assignedSubDistrictId'] ?? ''}')),
      DataCell(Text(data['isBlocked'] == true ? 'موقوف' : 'نشط')),
      DataCell(Text(availability)),
      DataCell(Text('${data['cancelledRidesCount'] ?? 0}')),
      DataCell(Text('${data['unjustifiedCancellationCount'] ?? 0}')),
      DataCell(Text('${data['penaltyTotalIqd'] ?? 0}')),
      DataCell(Text('${data['penaltyOutstandingIqd'] ?? 0}')),
      DataCell(Text(restricted ? 'مقيّد' : '—')),
      DataCell(
        PopupMenuButton<String>(
          onSelected: (action) => _act(id, action),
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'warn', child: Text('إرسال تحذير')),
            PopupMenuItem(value: 'refund', child: Text('استرداد الغرامة')),
            PopupMenuItem(value: 'waive', child: Text('إعفاء')),
            PopupMenuItem(value: 'approveJustification', child: Text('اعتماد المبرر')),
            PopupMenuItem(value: 'restrict', child: Text('تقييد مؤقت 24 ساعة')),
            PopupMenuItem(value: 'clearRestriction', child: Text('إزالة التقييد')),
            PopupMenuItem(value: 'suspend', child: Text('إيقاف الحساب')),
            PopupMenuItem(value: 'reactivate', child: Text('إعادة التفعيل')),
          ],
        ),
      ),
    ]);
  }

  Future<void> _act(String driverId, String action) async {
    final needsRide = action == 'refund' ||
        action == 'waive' ||
        action == 'approveJustification';
    final reasonController = TextEditingController();
    final rideController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('سبب الإجراء'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(hintText: 'اكتب السبب'),
            ),
            if (needsRide)
              TextField(
                controller: rideController,
                decoration: const InputDecoration(hintText: 'معرّف الرحلة'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    final reason = reasonController.text.trim();
    final rideId = rideController.text.trim();
    reasonController.dispose();
    rideController.dispose();
    if (confirmed != true || reason.isEmpty) return;
    if (needsRide && rideId.isEmpty) return;
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('adminDriverCancellationAction')
          .call({
        'action': action,
        'driverId': driverId,
        'reason': reason,
        if (needsRide) 'rideId': rideId,
        if (action == 'restrict') 'hours': 24,
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  bool _stale(dynamic value) {
    DateTime? at;
    if (value is Timestamp) at = value.toDate();
    if (at == null) return true;
    return DateTime.now().difference(at) > const Duration(minutes: 20);
  }
}
