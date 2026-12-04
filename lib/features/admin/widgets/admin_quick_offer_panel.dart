import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/core/models/promotion_models.dart';
import 'package:hilla_ride/core/services/promotion_service.dart';
import 'package:hilla_ride/features/admin/admin_hub_models.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';

/// Simple form: write an offer in plain language, show it on customer/driver home, track rides.
class AdminQuickOfferPanel extends StatefulWidget {
  const AdminQuickOfferPanel({
    super.key,
    required this.adminUser,
    this.onNavigate,
  });

  final AppUser adminUser;
  final AdminNavigate? onNavigate;

  @override
  State<AdminQuickOfferPanel> createState() => _AdminQuickOfferPanelState();
}

class _AdminQuickOfferPanelState extends State<AdminQuickOfferPanel> {
  final _service = PromotionService();
  final _titleAr = TextEditingController();
  final _bodyAr = TextEditingController();
  final _rides = TextEditingController(text: '10');
  final _amount = TextEditingController();
  var _audience = PromotionAudience.customer;
  var _kind = _QuickKind.freeRide;
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    _titleAr.dispose();
    _bodyAr.dispose();
    _rides.dispose();
    _amount.dispose();
    super.dispose();
  }

  PromotionType get _type {
    if (_kind == _QuickKind.cash) {
      return _audience == PromotionAudience.customer
          ? PromotionType.rideCountCash
          : PromotionType.rideBonus;
    }
    return PromotionType.freeRideEveryN;
  }

  Future<void> _save({required bool activate}) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final title = _titleAr.text.trim();
    final body = _bodyAr.text.trim();
    if (title.isEmpty) {
      setState(() => _error = isAr ? 'العنوان مطلوب' : 'Title is required');
      return;
    }
    final rides = int.tryParse(_rides.text.trim()) ?? 0;
    if (rides <= 0) {
      setState(() => _error = isAr ? 'عدد المشاوير يجب أن يكون أكبر من صفر' : 'Rides must be greater than zero');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final config = <String, dynamic>{};
      var type = _type;
      if (_kind == _QuickKind.freeRide) {
        config['ridesRequired'] = rides;
        config['freeRides'] = 1;
      } else {
        final amt = int.tryParse(_amount.text.trim()) ?? 0;
        if (amt <= 0) throw StateError(isAr ? 'المبلغ مطلوب' : 'Amount is required');
        config['ridesRequired'] = rides;
        config['amountIqd'] = amt;
        config['window'] = _audience == PromotionAudience.customer ? 'month' : 'promotion';
        type = _type;
      }

      await _service.savePromotion({
        'audience': _audience.name,
        'type': type.name,
        'titleAr': title,
        'titleEn': title,
        'descriptionAr': body,
        'status': activate ? 'active' : 'draft',
        'config': config,
        'homeAd': {
          'enabled': true,
          'titleAr': title,
          'bodyAr': body.isNotEmpty
              ? body
              : (_kind == _QuickKind.freeRide
                  ? 'أكمل $rides مشاوير واحصل على مشوار مجاني'
                  : body),
          'titleEn': title,
          'bodyEn': body,
        },
        'notify': true,
        'applyNow': activate,
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            activate
                ? (isAr
                    ? 'تم تفعيل العرض — يظهر الآن على الشاشة الرئيسية'
                    : 'Offer is live — it appears on the home screen now')
                : (isAr ? 'تم الحفظ كمسودة' : 'Saved as draft'),
          ),
        ),
      );
      _titleAr.clear();
      _bodyAr.clear();
      widget.onNavigate?.call(AdminHubId.finance, pageId: 'promotions');
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final canCustomer = widget.adminUser.hasAdminPermission(AdminPermissions.rewards) ||
        widget.adminUser.hasAdminPermission(AdminPermissions.promoCodes);
    final canDriver = widget.adminUser.hasAdminPermission(AdminPermissions.rewards);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          isAr
              ? 'اكتب العرض بالعربية — يظهر للزبائن أو السائقين على الشاشة الرئيسية، وتتابع من يستحق المكافأة من تبويب العروض.'
              : 'Write your offer — it shows on the home screen, and you can see who earns it under Rewards & promotions.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AdminChrome.sidebarMuted),
        ),
        const SizedBox(height: 16),
        AdminSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(isAr ? 'لمن؟' : 'Who is this for?', style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              SegmentedButton<PromotionAudience>(
                segments: [
                  if (canCustomer)
                    ButtonSegment(
                      value: PromotionAudience.customer,
                      label: Text(isAr ? 'زبائن' : 'Customers'),
                    ),
                  if (canDriver)
                    ButtonSegment(
                      value: PromotionAudience.driver,
                      label: Text(isAr ? 'سائقون' : 'Drivers'),
                    ),
                ],
                selected: {_audience},
                onSelectionChanged: (s) => setState(() => _audience = s.first),
              ),
              const SizedBox(height: 16),
              Text(isAr ? 'نوع المكافأة' : 'Reward type', style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(isAr ? 'مشوار مجاني كل N مشاوير' : 'Free ride every N rides'),
                    selected: _kind == _QuickKind.freeRide,
                    onSelected: (_) => setState(() => _kind = _QuickKind.freeRide),
                  ),
                  ChoiceChip(
                    label: Text(isAr ? 'مكافأة نقدية' : 'Cash reward'),
                    selected: _kind == _QuickKind.cash,
                    onSelected: (_) => setState(() => _kind = _QuickKind.cash),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _titleAr,
                textDirection: TextDirection.rtl,
                decoration: InputDecoration(
                  labelText: isAr ? 'عنوان العرض (يظهر في التطبيق)' : 'Offer title (shown in app)',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _bodyAr,
                minLines: 2,
                maxLines: 4,
                textDirection: TextDirection.rtl,
                decoration: InputDecoration(
                  labelText: isAr ? 'نص توضيحي (اختياري)' : 'Details (optional)',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _rides,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: isAr ? 'عدد المشاوير المطلوبة (مثال: 50)' : 'Rides required (e.g. 50)',
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_kind == _QuickKind.cash) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isAr ? 'المبلغ (د.ع)' : 'Amount (IQD)',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: AdminChrome.danger)),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  FilledButton(
                    onPressed: _saving ? null : () => _save(activate: true),
                    child: Text(_saving
                        ? (isAr ? 'جارٍ الحفظ…' : 'Saving…')
                        : (isAr ? 'نشر وتفعيل' : 'Publish & activate')),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    onPressed: _saving ? null : () => _save(activate: false),
                    child: Text(isAr ? 'حفظ مسودة' : 'Save draft'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _QuickKind { freeRide, cash }