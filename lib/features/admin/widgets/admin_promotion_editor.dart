import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/promotion_models.dart';
import 'package:hilla_ride/core/services/promotion_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:intl/intl.dart' show DateFormat;

/// Create / edit one promotion. Returns true when saved.
Future<bool?> showPromotionEditor(
  BuildContext context, {
  required bool isAr,
  required PromotionType type,
  Promotion? existing,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PromotionEditor(isAr: isAr, type: type, existing: existing),
  );
}

class _PromotionEditor extends StatefulWidget {
  const _PromotionEditor({required this.isAr, required this.type, this.existing});

  final bool isAr;
  final PromotionType type;
  final Promotion? existing;

  @override
  State<_PromotionEditor> createState() => _PromotionEditorState();
}

class _PromotionEditorState extends State<_PromotionEditor> {
  final _form = GlobalKey<FormState>();
  final _service = PromotionService();
  final _c = <String, TextEditingController>{};

  late String _window;
  late String _discountKind;
  late String _fundedBy;
  late bool _replaceActive;
  late String _commissionMode;
  late String _targetMode;
  late String _audienceSegment;
  late bool _autoApplyNew;
  late bool _notify;
  late bool _homeAdEnabled;
  late Set<String> _districts;
  DateTime? _startAt;
  DateTime? _endAt;
  DateTime? _joinedAfter;
  bool _activate = false;
  bool _saving = false;
  String? _error;

  bool get isAr => widget.isAr;
  PromotionType get type => widget.type;
  bool get isDriver => type.audience == PromotionAudience.driver;

  TextEditingController _ctl(String key, [Object? initial]) =>
      _c.putIfAbsent(key, () => TextEditingController(text: initial == null ? '' : '$initial'));

  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    final c = p?.config ?? const <String, dynamic>{};
    _ctl('titleEn', p?.titleEn);
    _ctl('titleAr', p?.titleAr);
    _ctl('ridesRequired', c['ridesRequired']);
    _ctl('freeRides', c['freeRides'] ?? 1);
    _ctl('amountIqd', type == PromotionType.discount ? c['maxDiscountIqd'] : c['amountIqd']);
    _ctl('discountPercent', c['discountPercent']);
    _ctl('maxDiscountIqd', c['maxDiscountIqd']);
    _ctl('ridesPerCustomer', c['ridesPerCustomer'] ?? 1);
    _ctl('code', c['code']);
    _ctl('trips', c['trips']);
    _ctl('durationDays', c['durationDays']);
    _ctl('minRides', p?.eligibility.minCompletedRides ?? 0);
    _ctl('maxRides', p?.eligibility.maxCompletedRides);
    _ctl('minRating', p?.eligibility.minRating);
    _ctl('budget', p?.budgetIqd);
    _ctl('maxBeneficiaries', p?.maxBeneficiaries);
    _ctl('firstRegistered', p?.firstRegisteredCount);
    _ctl('maxRewardsPerUser', p?.maxRewardsPerUser ?? 1);
    _ctl('targets', p?.targetEntries.join('\n'));
    final ad = p?.homeAd;
    _ctl('adTitleAr', ad?.titleAr);
    _ctl('adTitleEn', ad?.titleEn);
    _ctl('adBodyAr', ad?.bodyAr);
    _ctl('adBodyEn', ad?.bodyEn);
    _window = '${c['window'] ?? (type == PromotionType.rideCountCash ? 'month' : 'promotion')}';
    _discountKind = '${c['discountKind'] ?? 'percent'}';
    _fundedBy = '${c['fundedBy'] ?? 'driver'}';
    _replaceActive = c['replaceActivePromo'] == true;
    _commissionMode = '${c['mode'] ?? 'trips'}';
    _targetMode = p?.targetMode ?? 'all_eligible';
    _audienceSegment = p?.audienceSegment ?? 'all';
    _autoApplyNew = p?.autoApplyNew ?? false;
    _notify = p?.notify ?? true;
    _homeAdEnabled = ad?.enabled ?? true;
    _districts = {...?p?.eligibility.districtIds};
    _startAt = p?.startAt;
    _endAt = p?.endAt;
    _joinedAfter = p?.eligibility.joinedAfter;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _t(String key) => _c[key]?.text.trim() ?? '';
  int? _intOf(String key) => int.tryParse(_t(key).replaceAll(',', ''));

  String? _requiredPositive(String? v) {
    final n = int.tryParse((v ?? '').trim().replaceAll(',', ''));
    if (n == null || n <= 0) return isAr ? 'أدخل رقماً أكبر من صفر' : 'Enter a number above 0';
    return null;
  }

  String? _optionalNonNegative(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return null;
    final n = int.tryParse(s.replaceAll(',', ''));
    if (n == null || n < 0) return isAr ? 'رقم غير صالح' : 'Invalid number';
    return null;
  }

  String? _percent(String? v) {
    final n = int.tryParse((v ?? '').trim());
    if (n == null || n < 1 || n > 100) return isAr ? 'من 1 إلى 100' : '1 to 100';
    return null;
  }

  Map<String, dynamic> _config() {
    switch (type) {
      case PromotionType.freeRideEveryN:
        return {'ridesRequired': _intOf('ridesRequired'), 'freeRides': _intOf('freeRides') ?? 1};
      case PromotionType.rideCountCash:
      case PromotionType.rideBonus:
        return {
          'ridesRequired': _intOf('ridesRequired'),
          'amountIqd': _intOf('amountIqd'),
          'window': _window,
        };
      case PromotionType.discount:
        return {
          'discountKind': _discountKind,
          'discountPercent': _intOf('discountPercent'),
          'maxDiscountIqd': _intOf('maxDiscountIqd'),
          'amountIqd': _intOf('amountIqd'),
          'ridesPerCustomer': _intOf('ridesPerCustomer'),
          'code': _t('code'),
          'fundedBy': _fundedBy,
          'replaceActivePromo': _replaceActive,
        };
      case PromotionType.promoCredit:
        return {'amountIqd': _intOf('amountIqd')};
      case PromotionType.commissionDiscount:
        return {
          'mode': _commissionMode,
          'trips': _intOf('trips'),
          'discountPercent': _commissionMode == 'trips' ? 100 : _intOf('discountPercent'),
          'durationDays': _intOf('durationDays') ?? 0,
        };
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_startAt != null && _endAt != null && !_endAt!.isAfter(_startAt!)) {
      setState(() => _error = isAr ? 'تاريخ الانتهاء يجب أن يكون بعد البداية' : 'End date must be after the start date');
      return;
    }
    final existingStatus = widget.existing?.status;
    final status = _activate
        ? 'active'
        : (existingStatus == null || existingStatus == PromotionStatus.deleted
            ? 'draft'
            : existingStatus.name);
    final payload = <String, dynamic>{
      if (widget.existing != null) 'id': widget.existing!.id,
      'audience': type.audience.name,
      'type': type.value,
      'titleEn': _t('titleEn'),
      'titleAr': _t('titleAr'),
      'status': status,
      'startAt': _startAt?.toIso8601String(),
      'endAt': _endAt?.toIso8601String(),
      'config': _config(),
      'eligibility': PromotionEligibility(
        districtIds: _districts.toList(),
        minCompletedRides: _intOf('minRides') ?? 0,
        maxCompletedRides: _t('maxRides').isEmpty ? null : _intOf('maxRides'),
        joinedAfter: _joinedAfter,
        minRating: isDriver ? double.tryParse(_t('minRating')) : null,
      ).toPayload(),
      'targetMode': _targetMode,
      'targetEntries': _t('targets')
          .split(RegExp(r'[\n,;]'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      'autoApplyNew': _autoApplyNew,
      'budgetIqd': _t('budget').isEmpty ? null : _intOf('budget'),
      'maxBeneficiaries': _t('maxBeneficiaries').isEmpty ? null : _intOf('maxBeneficiaries'),
      'audienceSegment': isDriver ? 'all' : _audienceSegment,
      'firstRegisteredCount': !isDriver && _audienceSegment == 'first_registered'
          ? _intOf('firstRegistered')
          : null,
      'maxRewardsPerUser': _intOf('maxRewardsPerUser') ?? 1,
      'notify': _notify,
      'homeAd': {
        'enabled': _homeAdEnabled,
        'titleAr': _t('adTitleAr'),
        'titleEn': _t('adTitleEn'),
        'bodyAr': _t('adBodyAr'),
        'bodyEn': _t('adBodyEn'),
      },
      'applyNow': status == 'active',
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await _service.savePromotion(payload);
      if (!mounted) return;
      final unresolved = (result['unresolved'] as List?)?.cast<Object>() ?? const [];
      final apply = result['applyResult'];
      final messages = <String>[
        isAr ? 'تم الحفظ' : 'Saved',
        if (apply is Map && apply['granted'] != null)
          isAr ? 'طُبّق على ${apply['granted']}' : 'Applied to ${apply['granted']}',
        if (unresolved.isNotEmpty)
          isAr
              ? 'غير موجود: ${unresolved.join(', ')}'
              : 'Not found: ${unresolved.join(', ')}',
      ];
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messages.join(' • '))));
      Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = _friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _friendlyError(Object e) {
    final text = '$e';
    final match = RegExp(r'\] (.*)$').firstMatch(text);
    return match?.group(1) ?? text;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width < 760 ? width : 720, maxHeight: 860),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                widget.existing == null
                    ? (isAr ? 'عرض جديد: ${type.label(true)}' : 'New: ${type.label(false)}')
                    : (isAr ? 'تعديل العرض' : 'Edit promotion'),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(type.help(isAr)),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                onPressed: _saving ? null : () => Navigator.pop(context, false),
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  shrinkWrap: true,
                  children: [
                    _section(isAr ? 'الاسم' : 'Name'),
                    _row([
                      _text('titleAr', isAr ? 'الاسم بالعربي' : 'Name (Arabic)', textDirection: TextDirection.rtl),
                      _text('titleEn', isAr ? 'الاسم بالإنجليزي' : 'Name (English)'),
                    ]),
                    _section(isAr ? 'المكافأة' : 'Reward'),
                    ..._rewardFields(),
                    _section(isAr ? 'المدة' : 'Duration'),
                    _row([
                      _datePicker(isAr ? 'تاريخ البداية (اختياري)' : 'Start date (optional)', _startAt,
                          (d) => setState(() => _startAt = d)),
                      _datePicker(isAr ? 'تاريخ الانتهاء (اختياري)' : 'End date (optional)', _endAt,
                          (d) => setState(() => _endAt = d), endOfDay: true),
                    ]),
                    if (!type.isRideBased) ..._targetFields(),
                    _section(isAr ? 'الأهلية' : 'Eligibility'),
                    ..._eligibilityFields(),
                    _section(isAr ? 'الحدود' : 'Limits'),
                    _row([
                      _number('budget', isAr ? 'الميزانية (د.ع) — فارغ = بلا حد' : 'Budget (IQD) — empty = no limit',
                          validator: _optionalNonNegative),
                      _number('maxBeneficiaries',
                          isAr ? 'لأول كم زبون/سائق؟ (100 أو 200) — فارغ = بلا حد' : 'First N customers/drivers (100 or 200) — empty = no limit',
                          validator: _optionalNonNegative),
                    ]),
                    if (type.isRideBased)
                      _number('maxRewardsPerUser',
                          isAr ? 'أقصى عدد مكافآت لكل شخص' : 'Max rewards per person',
                          validator: _requiredPositive),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _notify,
                      onChanged: (v) => setState(() => _notify = v),
                      title: Text(isAr ? 'إرسال إشعار عند منح المكافأة' : 'Send a notification when rewarded'),
                    ),
                    ..._homeAdFields(),
                    const Divider(),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _activate,
                      onChanged: (v) => setState(() => _activate = v ?? false),
                      title: Text(isAr ? 'تفعيل الآن' : 'Activate now'),
                      subtitle: Text(
                        type.isRideBased
                            ? (isAr
                                ? 'تُحتسب المشاوير المكتملة من لحظة التفعيل.'
                                : 'Completed rides count from the moment it is active.')
                            : (isAr
                                ? 'يُطبَّق فوراً على المؤهلين. اتركه غير محدد للحفظ كمسودة.'
                                : 'Applies to eligible users right away. Leave unchecked to save as draft.'),
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context, false),
                    child: Text(isAr ? 'إلغاء' : 'Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.save_outlined),
                    label: Text(isAr ? 'حفظ' : 'Save'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _rewardFields() {
    switch (type) {
      case PromotionType.freeRideEveryN:
        return [
          _row([
            _number('ridesRequired', isAr ? 'عدد المشاوير المدفوعة المطلوبة' : 'Paid rides required',
                validator: _requiredPositive),
            _number('freeRides', isAr ? 'عدد المشاوير المجانية' : 'Free rides given', validator: _requiredPositive),
          ]),
          _hint(isAr
              ? 'يتكرر: كل مرة يكمل فيها الزبون العدد يحصل على مشوار مجاني (حتى الحد الأقصى لكل شخص).'
              : 'Repeats: each time the customer completes the count they get a free ride (up to the per-person limit).'),
        ];
      case PromotionType.rideCountCash:
      case PromotionType.rideBonus:
        return [
          _row([
            _number('ridesRequired', isAr ? 'عدد المشاوير المطلوبة' : 'Rides required', validator: _requiredPositive),
            _number('amountIqd', isAr ? 'مبلغ المكافأة (د.ع)' : 'Reward amount (IQD)', validator: _requiredPositive),
          ]),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'month', label: Text(isAr ? 'خلال الشهر' : 'Within a calendar month')),
              ButtonSegment(value: 'promotion', label: Text(isAr ? 'طوال مدة العرض' : 'During the whole promotion')),
            ],
            selected: {_window},
            onSelectionChanged: (s) => setState(() => _window = s.first),
          ),
          _hint(_window == 'month'
              ? (isAr
                  ? 'مكافأة واحدة كحد أقصى لكل شهر. العدّاد يبدأ من جديد كل شهر.'
                  : 'At most one reward per month. The count restarts every month.')
              : (isAr
                  ? 'تتكرر المكافأة كل مرة يكتمل فيها العدد (حتى الحد الأقصى لكل شخص).'
                  : 'Rewarded every time the count is completed (up to the per-person limit).')),
          if (type == PromotionType.rideCountCash)
            _hint(isAr
                ? 'الزبائن ليس لديهم محفظة في التطبيق، لذلك تظهر المكافأة في تبويب الدفعات ليسلّمها فريقك.'
                : 'Customers have no in-app wallet, so the reward appears under Payouts for your team to hand over.'),
        ];
      case PromotionType.discount:
        return [
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'percent', label: Text(isAr ? 'نسبة مئوية' : 'Percentage')),
              ButtonSegment(value: 'fixed', label: Text(isAr ? 'مبلغ ثابت' : 'Fixed amount')),
            ],
            selected: {_discountKind},
            onSelectionChanged: (s) => setState(() => _discountKind = s.first),
          ),
          const SizedBox(height: 8),
          if (_discountKind == 'percent')
            _row([
              _number('discountPercent', isAr ? 'نسبة الخصم %' : 'Discount %', validator: _percent),
              _number('maxDiscountIqd', isAr ? 'أقصى خصم للمشوار (د.ع)' : 'Max discount per ride (IQD)',
                  validator: _requiredPositive),
            ])
          else
            _number('amountIqd', isAr ? 'مبلغ الخصم للمشوار (د.ع)' : 'Discount per ride (IQD)',
                validator: _requiredPositive),
          _row([
            _number('ridesPerCustomer', isAr ? 'عدد المشاوير المخفضة لكل زبون' : 'Discounted rides per customer',
                validator: _requiredPositive),
            _text('code', isAr ? 'كود الخصم (اختياري، يُنشأ تلقائياً)' : 'Promo code (optional, auto-generated)',
                required: false, enabled: widget.existing == null),
          ]),
          Text(isAr ? 'من يتحمل الخصم؟' : 'Who pays for the discount?',
              style: Theme.of(context).textTheme.labelLarge),
          RadioGroup<String>(
            groupValue: _fundedBy,
            onChanged: (v) => setState(() => _fundedBy = v ?? 'driver'),
            child: Column(
              children: [
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: 'driver',
                  title: Text(isAr ? 'السائق (كما هو الحال الآن)' : 'The driver (current behaviour)'),
                  subtitle: Text(isAr
                      ? 'يستلم السائق الأجرة بعد الخصم، والعمولة على المبلغ بعد الخصم.'
                      : 'The driver collects the discounted fare; commission is on the discounted fare.'),
                ),
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: 'hellox',
                  title: Text(isAr ? 'HELLOX تعوّض السائق' : 'HELLOX compensates the driver'),
                  subtitle: Text(isAr
                      ? 'يُضاف مبلغ الخصم إلى محفظة السائق بعد كل مشوار.'
                      : 'The discount amount is added to the driver wallet after each ride.'),
                ),
              ],
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _replaceActive,
            onChanged: (v) => setState(() => _replaceActive = v),
            title: Text(isAr ? 'استبدال الكود الحالي غير المستخدم' : 'Replace an unused existing code'),
            subtitle: Text(isAr
                ? 'التطبيق الحالي يدعم كوداً واحداً لكل زبون. إذا أُطفئ، يُتجاوز من لديه كود فعال.'
                : 'The current app supports one code per customer. When off, customers with an active code are skipped.'),
          ),
        ];
      case PromotionType.promoCredit:
        return [
          _number('amountIqd', isAr ? 'مبلغ الرصيد لكل سائق (د.ع)' : 'Credit per driver (IQD)',
              validator: _requiredPositive),
        ];
      case PromotionType.commissionDiscount:
        return [
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'trips', label: Text(isAr ? 'إعفاء لعدد مشاوير' : 'Exemption for N trips')),
              ButtonSegment(value: 'days', label: Text(isAr ? 'خصم لعدد أيام' : 'Discount for N days')),
            ],
            selected: {_commissionMode},
            onSelectionChanged: (s) => setState(() => _commissionMode = s.first),
          ),
          const SizedBox(height: 8),
          if (_commissionMode == 'trips')
            _row([
              _number('trips', isAr ? 'عدد المشاوير بدون عمولة' : 'Trips with no commission',
                  validator: _requiredPositive),
              _number('durationDays', isAr ? 'صالح لمدة (أيام، 0 = بلا انتهاء)' : 'Valid for days (0 = no expiry)',
                  validator: _optionalNonNegative),
            ])
          else
            _row([
              _number('discountPercent', isAr ? 'خصم العمولة % (100 = إعفاء)' : 'Commission discount % (100 = exempt)',
                  validator: _percent),
              _number('durationDays', isAr ? 'المدة (أيام)' : 'Duration (days)', validator: _requiredPositive),
            ]),
        ];
    }
  }

  List<Widget> _homeAdFields() {
    return [
      _section(isAr ? 'إعلان الشاشة الرئيسية' : 'Home-screen ad'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _homeAdEnabled,
        onChanged: (v) => setState(() => _homeAdEnabled = v),
        title: Text(isDriver
            ? (isAr
                ? 'إظهار العرض على الشاشة الرئيسية للسائق'
                : 'Show on the driver home screen')
            : (isAr
                ? 'إظهار العرض في "تنبيهات الإدارة" للزبون'
                : 'Show in customer "Management updates"')),
        subtitle: Text(isAr
            ? 'يظهر فوراً في التطبيق الحالي — بدون تحديث.'
            : 'Appears immediately in the current app — no update needed.'),
      ),
      if (_homeAdEnabled) ...[
        _hint(isAr
            ? 'اترك الحقول فارغة لاستخدام نص تلقائي من إعدادات العرض (مثل: أكمل 10 مشاوير واحصل على مشوار مجاني).'
            : 'Leave blank to use automatic text from the promotion (e.g. Complete 10 rides and get 1 free).'),
        _row([
          _text('adTitleAr', isAr ? 'عنوان الإعلان (عربي)' : 'Ad title (Arabic)',
              required: false, textDirection: TextDirection.rtl),
          _text('adTitleEn', isAr ? 'عنوان الإعلان (إنجليزي)' : 'Ad title (English)', required: false),
        ]),
        TextFormField(
          controller: _ctl('adBodyAr'),
          minLines: 2,
          maxLines: 3,
          textDirection: TextDirection.rtl,
          decoration: InputDecoration(
            labelText: isAr ? 'نص الإعلان (عربي)' : 'Ad text (Arabic)',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _ctl('adBodyEn'),
          minLines: 2,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: isAr ? 'نص الإعلان (إنجليزي)' : 'Ad text (English)',
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    ];
  }

  List<Widget> _targetFields() {
    return [
      _section(isAr ? 'المستهدفون' : 'Who gets it'),
      RadioGroup<String>(
        groupValue: _targetMode,
        onChanged: (v) => setState(() => _targetMode = v ?? 'all_eligible'),
        child: Column(
          children: [
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'all_eligible',
              title: Text(isDriver
                  ? (isAr ? 'كل السائقين المؤهلين' : 'All eligible drivers')
                  : (isAr ? 'كل الزبائن المؤهلين' : 'All eligible customers')),
            ),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: 'selected',
              title: Text(isDriver
                  ? (isAr ? 'سائقون محددون' : 'Selected drivers')
                  : (isAr ? 'زبائن محددون' : 'Selected customers')),
            ),
          ],
        ),
      ),
      if (_targetMode == 'selected')
        TextFormField(
          controller: _ctl('targets'),
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            labelText: isAr ? 'أرقام الهواتف (سطر لكل رقم)' : 'Phone numbers (one per line)',
            hintText: '07XXXXXXXXX',
            border: const OutlineInputBorder(),
          ),
          validator: (v) => (v ?? '').trim().isEmpty
              ? (isAr ? 'أدخل رقماً واحداً على الأقل' : 'Enter at least one phone number')
              : null,
        )
      else
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _autoApplyNew,
          onChanged: (v) => setState(() => _autoApplyNew = v),
          title: Text(isAr ? 'تطبيق تلقائي على المؤهلين الجدد' : 'Also apply to newly eligible users'),
          subtitle: Text(isAr
              ? 'يُفحص كل 30 دقيقة أثناء نشاط العرض.'
              : 'Checked every 30 minutes while the promotion is active.'),
        ),
    ];
  }

  List<Widget> _eligibilityFields() {
    return [
      if (!isDriver) ...[
        DropdownButtonFormField<String>(
          initialValue: _audienceSegment,
          decoration: InputDecoration(
            labelText: isAr ? 'من يمكنه الحصول على العرض' : 'Who can earn this',
          ),
          items: [
            DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل الزبائن' : 'All customers')),
            DropdownMenuItem(value: 'existing', child: Text(isAr ? 'الزبائن الحاليون' : 'Existing customers')),
            DropdownMenuItem(value: 'new', child: Text(isAr ? 'الزبائن الجدد' : 'New customers')),
            DropdownMenuItem(
              value: 'first_registered',
              child: Text(isAr ? 'أول عدد من المسجّلين' : 'First registered customers'),
            ),
          ],
          onChanged: (v) => setState(() => _audienceSegment = v ?? 'all'),
        ),
        if (_audienceSegment == 'first_registered')
          _number(
            'firstRegistered',
            isAr ? 'أول كم زبون مسجّل؟ مثال 200' : 'First how many registered customers? e.g. 200',
            validator: _requiredPositive,
          ),
        const SizedBox(height: 8),
      ],
      _row([
        _number('minRides', isAr ? 'أقل عدد مشاوير مكتملة سابقة' : 'Min. completed rides before',
            validator: _optionalNonNegative),
        _number('maxRides', isAr ? 'أكثر عدد مشاوير سابقة (فارغ = بلا حد)' : 'Max. completed rides before (empty = any)',
            validator: _optionalNonNegative),
      ]),
      _hint(isAr
          ? 'مثال: للزبائن الجدد فقط ضع الحد الأعلى 0.'
          : 'Example: for new customers only, set the maximum to 0.'),
      _row([
        _datePicker(isAr ? 'سجّل بعد تاريخ (اختياري)' : 'Joined after (optional)', _joinedAfter,
            (d) => setState(() => _joinedAfter = d)),
        if (isDriver)
          _number('minRating', isAr ? 'أقل تقييم (اختياري)' : 'Min. rating (optional)', decimal: true,
              validator: (v) {
            final s = (v ?? '').trim();
            if (s.isEmpty) return null;
            final n = double.tryParse(s);
            return n == null || n < 0 || n > 5 ? (isAr ? 'من 0 إلى 5' : '0 to 5') : null;
          })
        else
          const SizedBox.shrink(),
      ]),
      ListenableBuilder(
        listenable: ServiceAreaCatalog.instance,
        builder: (context, _) {
          final districts =
              ServiceAreaCatalog.instance.activeDistrictsForProvince(null);
          if (districts.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              Text(
                isAr
                    ? 'المناطق (بدون تحديد = كل المناطق النشطة)'
                    : 'Districts (none selected = all active areas)',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final d in districts)
                    FilterChip(
                      label: Text(isAr ? d.nameAr : d.nameEn),
                      selected: _districts.contains(d.id),
                      onSelected: (on) => setState(
                        () => on ? _districts.add(d.id) : _districts.remove(d.id),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    ];
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
      );

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.bodySmall),
      );

  Widget _row(List<Widget> children) {
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < 520) {
        return Column(children: [for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 10), child: c)]);
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: children[i]),
            ],
          ],
        ),
      );
    });
  }

  Widget _text(String key, String label,
      {bool required = true, bool enabled = true, TextDirection? textDirection}) {
    return TextFormField(
      controller: _ctl(key),
      enabled: enabled,
      textDirection: textDirection,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: (v) {
        if (!required) return null;
        if (_t('titleEn').isEmpty && _t('titleAr').isEmpty) {
          return isAr ? 'أدخل الاسم بلغة واحدة على الأقل' : 'Enter a name in at least one language';
        }
        return null;
      },
    );
  }

  Widget _number(String key, String label, {String? Function(String?)? validator, bool decimal = false}) {
    return TextFormField(
      controller: _ctl(key),
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: validator,
    );
  }

  DateTime _baghdadWallToUtc(DateTime wall) {
    return DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute)
        .subtract(const Duration(hours: 3));
  }

  DateTime _utcToBaghdadWall(DateTime utc) {
    final b = utc.toUtc().add(const Duration(hours: 3));
    return DateTime(b.year, b.month, b.day, b.hour, b.minute);
  }

  Widget _datePicker(String label, DateTime? value, ValueChanged<DateTime?> onChanged, {bool endOfDay = false}) {
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    final shown = value == null ? null : _utcToBaghdadWall(value.toUtc());
    return InputDecorator(
      decoration: InputDecoration(
        labelText: '$label (${isAr ? 'توقيت بغداد' : 'Baghdad time'})',
        border: const OutlineInputBorder(),
        suffixIcon: value == null
            ? null
            : IconButton(icon: const Icon(Icons.clear), onPressed: () => onChanged(null)),
      ),
      child: InkWell(
        onTap: () async {
          final now = DateTime.now();
          final pickedDate = await showDatePicker(
            context: context,
            initialDate: shown ?? now,
            firstDate: DateTime(now.year - 3),
            lastDate: DateTime(now.year + 3),
          );
          if (pickedDate == null || !mounted) return;
          final pickedTime = await showTimePicker(
            context: context,
            initialTime: TimeOfDay.fromDateTime(
              shown ?? (endOfDay ? DateTime(now.year, now.month, now.day, 23, 59) : now),
            ),
          );
          if (pickedTime == null) return;
          onChanged(_baghdadWallToUtc(DateTime(
            pickedDate.year,
            pickedDate.month,
            pickedDate.day,
            pickedTime.hour,
            pickedTime.minute,
          )));
        },
        child: Text(shown == null ? (isAr ? 'غير محدد' : 'Not set') : fmt.format(shown)),
      ),
    );
  }
}
