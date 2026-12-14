import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/widgets/admin_account_actions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ui_kit.dart';

/// Server-side account control. New callables stay undeployed until approval.
class AdminAccountControlService {
  AdminAccountControlService({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFunctions _functions;

  Future<Map<String, dynamic>> call(String name, Map<String, dynamic> data) async {
    final result = await _functions.httpsCallable(name).call(data);
    final raw = result.data;
    if (raw is Map) return raw.map((key, value) => MapEntry('$key', value));
    return {'ok': true};
  }
}

/// One control surface for every customer and driver. No account is hardcoded.
class AdminAccountControlPanel extends StatefulWidget {
  const AdminAccountControlPanel({
    super.key,
    required this.userId,
    required this.role,
    required this.displayName,
    required this.phone,
  });

  final String userId;
  final String role;
  final String displayName;
  final String phone;

  @override
  State<AdminAccountControlPanel> createState() => _AdminAccountControlPanelState();
}

class _AdminAccountControlPanelState extends State<AdminAccountControlPanel> {
  final _api = AdminAccountControlService();
  int? _balance;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _loadBalance();
  }

  Future<void> _loadBalance() async {
    final db = FirebaseFirestore.instance;
    final driver = await db.collection('drivers').doc(widget.userId).get();
    final raw = driver.data()?['walletBalanceIqd'] ??
        (await db.collection('users').doc(widget.userId).get()).data()?['walletBalanceIqd'];
    if (!mounted) return;
    setState(() => _balance = (raw as num?)?.toInt());
  }

  String _key(String prefix) =>
      '$prefix-${widget.userId}-${DateTime.now().microsecondsSinceEpoch}';

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _loadBalance();
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      AdminUi.snack(context, error.message ?? error.code);
    } catch (error) {
      if (!mounted) return;
      AdminUi.snack(context, '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<({String reason, String extra})?> _ask({
    required String title,
    required String preview,
    String extraLabel = '',
  }) async {
    final reason = TextEditingController();
    final extra = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(preview),
              if (extraLabel.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: extra,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: extraLabel),
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: reason,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'السبب (إلزامي)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد')),
        ],
      ),
    );
    if (ok != true) return null;
    return (reason: reason.text.trim(), extra: extra.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.displayName.isEmpty ? widget.phone : widget.displayName;
    final balance = _balance;
    return AdminSurfaceCard(
      title: 'إدارة الحساب',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('$name · ${widget.role} · ${widget.userId}'),
          Text('الرصيد الحالي: ${balance == null ? 'غير متوفر' : '$balance د.ع'}'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _btn('تعديل البيانات', () async {
                final asked = await _ask(
                  title: 'تعديل البيانات',
                  preview: 'الاسم الحالي: $name',
                  extraLabel: 'الاسم الجديد',
                );
                if (asked == null) return;
                await _run(() => _api.call('adminUpdateAccountProfile', {
                      'userId': widget.userId,
                      'reason': asked.reason,
                      'fields': {'name': asked.extra},
                    }));
              }),
              _btn('تغيير الهاتف', () => AdminAccountActions.changePhone(
                    context,
                    userId: widget.userId,
                    role: widget.role,
                    currentPhone: widget.phone,
                  )),
              _btn('إعادة تعيين كلمة المرور', () => AdminAccountActions.resetPassword(
                    context,
                    userId: widget.userId,
                    role: widget.role,
                    displayName: name,
                  )),
              _btn('إضافة أو خصم رصيد', () async {
                final asked = await _ask(
                  title: 'حركة محفظة',
                  preview: 'الرصيد الحالي $balance د.ع. أدخل مبلغاً موجباً للإضافة أو سالباً للخصم. لن يُستبدل الرصيد مباشرة.',
                  extraLabel: 'المبلغ (د.ع)',
                );
                if (asked == null || balance == null) return;
                final delta = int.tryParse(asked.extra) ?? 0;
                await _run(() => _api.call('adminSetWalletBalance', {
                      'userId': widget.userId,
                      'reason': asked.reason,
                      'deltaIqd': delta,
                      'idempotencyKey': _key('delta'),
                    }));
              }),
              _btn('تعيين الرصيد النهائي', () async {
                final asked = await _ask(
                  title: 'رصيد نهائي عبر قيد',
                  preview: 'الحالي: $balance د.ع. سيُسجَّل الفرق كحركة مراجعة دون حذف السجل.',
                  extraLabel: 'الرصيد المطلوب',
                );
                if (asked == null) return;
                await _run(() => _api.call('adminSetWalletBalance', {
                      'userId': widget.userId,
                      'reason': asked.reason,
                      'targetBalanceIqd': int.tryParse(asked.extra) ?? 0,
                      'idempotencyKey': _key('target'),
                    }));
              }),
              _btn('تصفير عداد المكافآت', () async {
                final asked = await _ask(
                  title: 'تصفير عداد الرحلات المؤهلة',
                  preview: 'يصفّر عداد المكافآت فقط. سجل الرحلات المكتملة يبقى.',
                );
                if (asked == null) return;
                await _run(() => _api.call('adminResetRewardCounters', {
                      'userId': widget.userId,
                      'reason': asked.reason,
                    }));
              }),
              _btn('إيقاف / استعادة المكافآت', () async {
                final asked = await _ask(
                  title: 'أهلية المكافآت',
                  preview: 'اكتب 1 للاستعادة أو 0 للإيقاف.',
                  extraLabel: '1 أو 0',
                );
                if (asked == null) return;
                await _run(() => _api.call('adminSetRewardEligibility', {
                      'userId': widget.userId,
                      'eligible': asked.extra == '1',
                      'reason': asked.reason,
                    }));
              }),
              if (widget.role == 'driver')
                _btn('تجميد السحب', () async {
                  final asked = await _ask(
                    title: 'تجميد السحب',
                    preview: '1 = تجميد، 0 = إلغاء التجميد. لا يغيّر الرصيد.',
                    extraLabel: '1 أو 0',
                  );
                  if (asked == null) return;
                  await _run(() => _api.call('adminSetWithdrawalFreeze', {
                        'userId': widget.userId,
                        'frozen': asked.extra == '1',
                        'reason': asked.reason,
                      }));
                }),
              _btn('إيقاف مؤقت', () async {
                final asked = await _ask(
                  title: 'إيقاف مؤقت',
                  preview: 'يُعلَّق الحساب مع الإبقاء على السجل.',
                );
                if (asked == null) return;
                await _run(() => _api.call('adminSetAccountAccess', {
                      'userId': widget.userId,
                      'mode': 'suspended',
                      'reason': asked.reason,
                    }));
              }),
              _btn('حظر', () async {
                final asked = await _ask(title: 'حظر الحساب', preview: 'الحظر يمنع الدخول. السجل المالي يبقى.');
                if (asked == null) return;
                await _run(() => _api.call('adminSetAccountAccess', {
                      'userId': widget.userId,
                      'mode': 'blocked',
                      'reason': asked.reason,
                    }));
              }),
              _btn('استعادة الدخول', () async {
                final asked = await _ask(title: 'استعادة الدخول', preview: 'يعيد الحساب إلى نشط.');
                if (asked == null) return;
                await _run(() => _api.call('adminSetAccountAccess', {
                      'userId': widget.userId,
                      'mode': 'active',
                      'reason': asked.reason,
                    }));
              }),
              _btn('تصفير مسابقة', () async {
                final asked = await _ask(
                  title: 'تصفير تقدم المسابقة',
                  preview: 'يصفّر عداد الرحلات المدفوعة داخل المسابقة دون حذف سجل الرحلات.',
                  extraLabel: 'معرّف المسابقة',
                );
                if (asked == null) return;
                await _run(() => _api.call('adminResetCompetitionProgress', {
                      'userId': widget.userId,
                      'competitionId': asked.extra,
                      'reason': asked.reason,
                    }));
              }),
            ],
          ),
          const SizedBox(height: 12),
          const Text('سجل الإجراءات', style: TextStyle(fontWeight: FontWeight.w700)),
          SizedBox(
            height: 160,
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('adminAuditLogs')
                  .where('entityId', isEqualTo: widget.userId)
                  .limit(30)
                  .snapshots(),
              builder: (context, snap) {
                final docs = snap.data?.docs ?? const [];
                if (docs.isEmpty) return const Text('لا إجراءات مسجّلة بعد.');
                return ListView(
                  children: [
                    for (final doc in docs)
                      Text('${doc.data()['action'] ?? doc.id} · ${doc.data()['details'] ?? ''}'),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _btn(String label, Future<void> Function() onPressed) {
    return OutlinedButton(
      onPressed: _busy ? null : () => onPressed(),
      child: Text(label),
    );
  }
}
