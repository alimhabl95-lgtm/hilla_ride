import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/admin/widgets/admin_account_control_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_account_actions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ui_kit.dart';
import 'package:provider/provider.dart';

/// Full customer profile with authorized account actions.
class AdminCustomerDetailScreen extends StatefulWidget {
  const AdminCustomerDetailScreen({super.key, required this.customer});

  final AppUser customer;

  @override
  State<AdminCustomerDetailScreen> createState() =>
      _AdminCustomerDetailScreenState();
}

class _AdminCustomerDetailScreenState extends State<AdminCustomerDetailScreen> {
  late AppUser _customer;
  late final TextEditingController _name;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
    _name = TextEditingController(text: _customer.name);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final fresh =
        await context.read<AppState>().adminService.getUser(_customer.uid);
    if (fresh != null && mounted) {
      setState(() {
        _customer = fresh;
        _name.text = fresh.name;
      });
    }
  }

  Future<void> _saveName() async {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    setState(() => _saving = true);
    try {
      await context.read<AppState>().adminService.updateCustomerProfile(
            userId: _customer.uid,
            name: _name.text,
          );
      await _reload();
      if (mounted) {
        AdminUi.snack(context, isAr ? 'تم الحفظ' : 'Saved');
      }
    } catch (_) {
      if (mounted) {
        AdminUi.snack(
          context,
          isAr ? 'تعذر الحفظ' : 'Save failed',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleBlock() async {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final next = !_customer.isBlocked;
    final ok = await AdminUi.confirm(
      context,
      title: next
          ? (isAr ? 'حظر الزبون؟' : 'Block customer?')
          : (isAr ? 'إلغاء الحظر؟' : 'Unblock customer?'),
      body: next
          ? (isAr
              ? 'لن يتمكن الزبون من تسجيل الدخول أو الحجز.'
              : 'The customer will not be able to sign in or book.')
          : (isAr
              ? 'سيُسمح للزبون باستخدام التطبيق مجدداً.'
              : 'The customer can use the app again.'),
      confirmLabel: next ? (isAr ? 'حظر' : 'Block') : (isAr ? 'تفعيل' : 'Unblock'),
      destructive: next,
    );
    if (!ok || !mounted) return;
    await context.read<AppState>().adminService.setCustomerBlocked(
          userId: _customer.uid,
          blocked: next,
        );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final c = _customer;
    final area = [
      if (c.lastBookedDistrictId.isNotEmpty) c.lastBookedDistrictId,
      if (c.lastBookedSubDistrictId.isNotEmpty) c.lastBookedSubDistrictId,
    ].join(' / ');

    return Scaffold(
      backgroundColor: AdminUi.pageBg(context),
      appBar: AppBar(
        title: Text(isAr ? 'ملف الزبون' : 'Customer profile'),
        actions: [
          AdminCopyButton(value: c.uid, tooltip: isAr ? 'نسخ المعرّف' : 'Copy ID'),
          AdminCopyButton(
            value: c.phone,
            tooltip: isAr ? 'نسخ الهاتف' : 'Copy phone',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AdminSurfaceCard(
            title: isAr ? 'الهوية' : 'Identity',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: isAr ? 'الاسم' : 'Name',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${isAr ? 'الهاتف' : 'Phone'}: ${c.phone.isEmpty ? '—' : c.phone}',
                      ),
                    ),
                    AdminStatusChip(
                      label: c.isBlocked
                          ? (isAr ? 'محظور' : 'Blocked')
                          : (isAr ? 'نشط' : 'Active'),
                      tone: c.isBlocked
                          ? AdminStatusTone.danger
                          : AdminStatusTone.success,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${isAr ? 'المعرّف' : 'UID'}: ${c.uid}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (area.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${isAr ? 'آخر منطقة معروفة' : 'Last known area'}: $area',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _saving ? null : _saveName,
                      child: Text(isAr ? 'حفظ الاسم' : 'Save name'),
                    ),
                    OutlinedButton(
                      onPressed: () => AdminAccountActions.changePhone(
                        context,
                        userId: c.uid,
                        role: 'customer',
                        currentPhone: c.phone,
                      ).then((_) => _reload()),
                      child: Text(isAr ? 'تغيير الهاتف' : 'Change phone'),
                    ),
                    OutlinedButton(
                      onPressed: () => AdminAccountActions.resetPassword(
                        context,
                        userId: c.uid,
                        role: 'customer',
                        displayName: c.name.isEmpty ? c.phone : c.name,
                      ),
                      child: Text(
                        isAr ? 'إعادة تعيين كلمة المرور' : 'Reset password',
                      ),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.isBlocked
                            ? AdminChrome.success
                            : AdminChrome.danger,
                      ),
                      onPressed: _toggleBlock,
                      child: Text(
                        c.isBlocked
                            ? (isAr ? 'إلغاء الحظر' : 'Unblock')
                            : (isAr ? 'حظر' : 'Block'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AdminAccountControlPanel(
            userId: c.uid,
            role: 'customer',
            displayName: c.name,
            phone: c.phone,
          ),
          const SizedBox(height: 12),
          AdminSurfaceCard(
            title: isAr ? 'النشاط' : 'Activity',
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _Stat(
                  label: isAr ? 'مكتمل' : 'Completed',
                  value: '${c.completedRidesCount}',
                ),
                _Stat(
                  label: isAr ? 'ملغى' : 'Cancelled',
                  value: '${c.cancelledRidesCount}',
                ),
                if (c.promoCode.isNotEmpty)
                  _Stat(
                    label: isAr ? 'عرض' : 'Promo',
                    value: c.promoCode,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AdminSurfaceCard(
            title: isAr ? 'ملاحظات أمنية' : 'Security notes',
            child: Text(
              isAr
                  ? 'كلمة المرور الحالية لا تُعرض أبداً. تغيير الهاتف يحافظ على نفس المعرّف والرصيد والسجل. الدوال الجديدة تحتاج موافقة نشر منفصلة.'
                  : 'The current password is never shown. Phone changes keep the same UID, balance, and history. New callables need separate deploy approval.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 120,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AdminUi.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AdminChrome.sidebarMuted,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
        ],
      ),
    );
  }
}
