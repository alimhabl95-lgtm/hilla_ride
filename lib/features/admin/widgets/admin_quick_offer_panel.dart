import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/core/models/promotion_models.dart';
import 'package:hilla_ride/core/services/promotion_service.dart';
import 'package:hilla_ride/features/admin/admin_main_nav.dart';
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
  final _maxCustomers = TextEditingController(text: '200');
  var _audience = PromotionAudience.customer;
  var _segment = 'all';
  var _kind = _QuickKind.freeRide;
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    _titleAr.dispose();
    _bodyAr.dispose();
    _rides.dispose();
    _amount.dispose();
    _maxCustomers.dispose();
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
      final maxCustomers = int.tryParse(_maxCustomers.text.trim());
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
        'type': type.value,
        'titleAr': title,
        'titleEn': title,
        'descriptionAr': body,
        'status': activate ? 'active' : 'draft',
        'config': config,
        'maxBeneficiaries':
            (maxCustomers != null && maxCustomers > 0) ? maxCustomers : null,
        'audienceSegment': _audience == PromotionAudience.customer ? _segment : 'all',
        'firstRegisteredCount': _audience == PromotionAudience.customer &&
                _segment == 'first_registered' &&
                maxCustomers != null &&
                maxCustomers > 0
            ? maxCustomers
            : null,
        'maxRewardsPerUser': 1,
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
      widget.onNavigate?.call(
        _audience == PromotionAudience.driver
            ? AdminMainNav.driverRewards
            : AdminMainNav.customerRewards,
      );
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
              ? 'يظهر في شريط Hello Rewards على الشاشة الرئيسية ويتحدّث فور تغييره. الخصم بالنسبة أو المبلغ، وتواريخ الحملة، والميزانية، والإيقاف المؤقت من تبويب قواعد المكافآت.'
              : 'Shows on the Hello Rewards banner and updates as soon as you change it. Percent or fixed discounts, campaign dates, budget, and pause live under Reward rules.',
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
              if (_audience == PromotionAudience.customer) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _segment,
                  decoration: InputDecoration(
                    labelText: isAr ? 'من يمكنه الحصول على العرض' : 'Who can earn this',
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل الزبائن' : 'All customers')),
                    DropdownMenuItem(value: 'existing', child: Text(isAr ? 'الزبائن الحاليون' : 'Existing customers')),
                    DropdownMenuItem(value: 'new', child: Text(isAr ? 'الزبائن الجدد' : 'New customers')),
                    DropdownMenuItem(
                      value: 'first_registered',
                      child: Text(isAr ? 'أول المسجّلين' : 'First registered customers'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _segment = v ?? 'all'),
                ),
              ],
              const SizedBox(height: 16),
              Text(isAr ? 'نوع المكافأة' : 'Reward type', style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(isAr ? 'مشوار مجاني بعد عدد المشاوير' : 'Free ride after N rides'),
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
              const SizedBox(height: 10),
              TextField(
                controller: _maxCustomers,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: isAr
                      ? (_segment == 'first_registered' && _audience == PromotionAudience.customer
                          ? 'أول كم زبون مسجّل؟ (مثال: 200)'
                          : 'حد الفائزين (مثال: 100 أو 200)')
                      : (_segment == 'first_registered' && _audience == PromotionAudience.customer
                          ? 'First how many registered customers? (e.g. 200)'
                          : 'Winner limit (e.g. 100 or 200)'),
                  helperText: isAr
                      ? (_segment == 'first_registered'
                          ? 'فقط أول هذا العدد من الحسابات المسجّلة يرى العرض.'
                          : 'العرض يتوقف بعد هذا العدد من الفائزين. اتركه فارغاً بلا حد.')
                      : (_segment == 'first_registered'
                          ? 'Only the first this many registered accounts can see the offer.'
                          : 'The offer stops after this many winners. Leave empty for no limit.'),
                  border: const OutlineInputBorder(),
                ),
              ),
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