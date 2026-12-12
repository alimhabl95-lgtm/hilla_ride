import 'package:flutter/material.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';

import 'admin_referral_programme.dart';

class AdminReferralProgrammeEditor extends StatefulWidget {
  const AdminReferralProgrammeEditor({
    super.key,
    required this.config,
    required this.isAr,
    required this.busy,
    required this.onChanged,
    required this.onSubmit,
    required this.preview,
  });

  final ReferralProgrammeConfig config;
  final bool isAr;
  final bool busy;
  final VoidCallback onChanged;
  final void Function(ReferralProgrammeConfig, {required bool previewOnly})
  onSubmit;
  final Widget? preview;

  @override
  State<AdminReferralProgrammeEditor> createState() =>
      _AdminReferralProgrammeEditorState();
}

class _AdminReferralProgrammeEditorState
    extends State<AdminReferralProgrammeEditor> {
  static const _maxIqd = 1000000000;
  final _form = GlobalKey<FormState>();
  late bool _enabled = widget.config.enabled;
  late List<String> _districts = widget.config.eligibleDistrictIds;
  late List<String> _subDistricts = widget.config.eligibleSubDistrictIds;
  late ReferralRewardType _referrerType = widget.config.referrerReward.type;
  late ReferralRewardType _referredType = widget.config.referredReward.type;
  final _fields = <String, TextEditingController>{};

  String _t(String en, String ar) => widget.isAr ? ar : en;

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _normalize(String raw) {
    const digits = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';
    return raw.trim().split('').map((character) {
      final index = digits.indexOf(character);
      if (index >= 0) return '${index % 10}';
      return character;
    }).join();
  }

  int? _parse(String raw) {
    final text = _normalize(raw);
    return RegExp(r'^\d+$').hasMatch(text) ? int.tryParse(text) : null;
  }

  Widget _number(
    String id,
    String label,
    int? initial, {
    String? unit,
    required int max,
    int min = 1,
    bool unlimited = false,
  }) {
    final controller = _fields.putIfAbsent(
      id,
      () => TextEditingController(text: initial?.toString() ?? ''),
    );
    return TextFormField(
      key: ValueKey(id),
      controller: controller,
      keyboardType: TextInputType.number,
      textDirection: TextDirection.ltr,
      decoration: InputDecoration(
        labelText: label,
        suffixText: unit,
        helperText: unlimited
            ? _t('Leave blank for no limit', 'اترك الحقل فارغاً بلا حد')
            : null,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) => widget.onChanged(),
      validator: (raw) {
        final text = raw ?? '';
        if (unlimited && text.trim().isEmpty) return null;
        final number = _parse(text);
        if (number != null && number >= min && number <= max) return null;
        return _t(
          'Enter a whole number from $min to $max',
          'أدخل عدداً صحيحاً من $min إلى $max',
        );
      },
    );
  }

  void _submit({required bool previewOnly}) {
    if (!_form.currentState!.validate()) return;
    int? value(String id) => _parse(_fields[id]!.text);
    int whole(String id) => value(id)!;
    ReferralRewardConfig reward(String prefix, ReferralRewardType type) =>
        ReferralRewardConfig(
          type: type,
          value: whole('$prefix.value'),
          discountedRides: whole('$prefix.discountedRides'),
          maxDiscountIqd: value('$prefix.maxDiscountIqd'),
          validDays: whole('$prefix.validDays'),
        );
    widget.onSubmit(
      ReferralProgrammeConfig(
        enabled: _enabled,
        requiredCompletedRides: whole('requiredCompletedRides'),
        referrerReward: reward('referrerReward', _referrerType),
        referredReward: reward('referredReward', _referredType),
        eligibleDistrictIds: List.of(_districts),
        eligibleSubDistrictIds: List.of(_subDistricts),
        maxRewardedReferrals: whole('maxRewardedReferrals'),
        dailyBudgetIqd: value('dailyBudgetIqd'),
        weeklyBudgetIqd: value('weeklyBudgetIqd'),
        monthlyBudgetIqd: value('monthlyBudgetIqd'),
      ),
      previewOnly: previewOnly,
    );
  }

  String get _iqd => _t('IQD', 'د.ع');

  Widget _reward(
    ReferralRewardConfig initial,
    ReferralRewardType type, {
    required bool referrer,
  }) {
    final prefix = referrer ? 'referrerReward' : 'referredReward';
    final isPercent = type == ReferralRewardType.percent;
    return _card(
      referrer
          ? _t('Referrer reward', 'مكافأة صاحب الإحالة')
          : _t('Referred customer reward', 'مكافأة الزبون المُحال'),
      _fieldsLayout([
        DropdownButtonFormField<ReferralRewardType>(
          key: ValueKey('$prefix.type'),
          initialValue: type,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: _t('Reward type', 'نوع المكافأة'),
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(
              value: ReferralRewardType.percent,
              child: Text(
                _t('Percentage discount', 'خصم بالنسبة المئوية'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DropdownMenuItem(
              value: ReferralRewardType.fixed,
              child: Text(
                _t('Fixed discount', 'خصم بمبلغ ثابت'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          onChanged: (next) {
            if (next == null) return;
            setState(() {
              if (referrer) {
                _referrerType = next;
              } else {
                _referredType = next;
              }
            });
            widget.onChanged();
          },
        ),
        _number(
          '$prefix.value',
          _t('Discount value per ride', 'قيمة الخصم لكل مشوار'),
          initial.value,
          unit: isPercent ? '%' : _iqd,
          max: isPercent ? 100 : _maxIqd,
        ),
        _number(
          '$prefix.discountedRides',
          _t('Discounted rides', 'المشاوير المشمولة بالخصم'),
          initial.discountedRides,
          max: 100,
        ),
        _number(
          '$prefix.maxDiscountIqd',
          _t('Maximum discount per ride', 'الحد الأقصى للخصم لكل مشوار'),
          initial.maxDiscountIqd,
          unit: _iqd,
          max: _maxIqd,
          unlimited: true,
        ),
        _number(
          '$prefix.validDays',
          _t('Valid days', 'مدة الصلاحية بالأيام'),
          initial.validDays,
          max: 365,
        ),
      ]),
    );
  }

  Widget _card(String title, Widget child) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );

  Widget _fieldsLayout(List<Widget> children) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = width >= 825
          ? 3
          : width >= 550
          ? 2
          : 1;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final child in children)
            SizedBox(
              width: (width - 12 * (columns - 1)) / columns,
              child: child,
            ),
        ],
      );
    },
  );

  Widget _areaControls() => ListenableBuilder(
    listenable: ServiceAreaCatalog.instance,
    builder: (context, _) {
      final catalog = ServiceAreaCatalog.instance;
      final districts = catalog.districtsForAdminFilters;
      String name(String ar, String en, String id) {
        final label = widget.isAr ? ar : en;
        return label.trim().isEmpty ? id : label;
      }

      final districtNames = {
        for (final d in districts) d.id: name(d.nameAr, d.nameEn, d.id),
      };
      final subDistrictNames = {
        for (final d in districts)
          for (final s in d.subDistricts)
            s.id: '${districtNames[d.id]} / ${name(s.nameAr, s.nameEn, s.id)}',
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t(
              'An empty list does not restrict that area level. If both lists are set, a ride must match both.',
              'القائمة الفارغة لا تقيّد مستوى المنطقة. عند تحديد القائمتين، يجب أن يطابق المشوار كلتيهما.',
            ),
          ),
          if (!catalog.hasSynced)
            Text(
              _t(
                'Service-area catalog not loaded. You can still enter exact area IDs.',
                'لم يتم تحميل دليل مناطق الخدمة. يمكنك إدخال معرّفات المناطق بدقة.',
              ),
            ),
          _areaPicker(
            _t('Eligible districts', 'الأقضية المؤهلة'),
            districtNames,
            _districts,
            (ids) => _districts = ids,
          ),
          _areaPicker(
            _t('Eligible sub-districts', 'النواحي المؤهلة'),
            subDistrictNames,
            _subDistricts,
            (ids) => _subDistricts = ids,
          ),
        ],
      );
    },
  );

  Widget _areaPicker(
    String title,
    Map<String, String> labels,
    List<String> selected,
    ValueChanged<List<String>> apply,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton.icon(
        onPressed: () async {
          final ids = await showDialog<List<String>>(
            context: context,
            builder: (context) => _AreaDialog(
              title: title,
              labels: labels,
              selected: selected,
              isAr: widget.isAr,
            ),
          );
          if (!mounted || ids == null) return;
          setState(() => apply(ids));
          widget.onChanged();
        },
        icon: const Icon(Icons.edit_location_alt_outlined),
        label: Text('$title (${selected.length})'),
      ),
      if (selected.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final id in selected) Chip(label: Text(labels[id] ?? id)),
          ],
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListView(
    primary: false,
    padding: const EdgeInsets.all(16),
    children: [
      AbsorbPointer(
        absorbing: widget.busy,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _card(
                _t('Configuration', 'الإعدادات'),
                Column(
                  children: [
                    SwitchListTile(
                      key: const ValueKey('referralEnabled'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(_t('Enable programme', 'تفعيل البرنامج')),
                      value: _enabled,
                      onChanged: widget.busy
                          ? null
                          : (next) {
                              setState(() => _enabled = next);
                              widget.onChanged();
                            },
                    ),
                    _fieldsLayout([
                      _number(
                        'requiredCompletedRides',
                        _t(
                          'Required completed rides',
                          'المشاوير المكتملة المطلوبة',
                        ),
                        widget.config.requiredCompletedRides,
                        max: 100,
                      ),
                      _number(
                        'maxRewardedReferrals',
                        _t(
                          'Maximum rewarded referrals',
                          'الحد الأقصى للإحالات المكافأة',
                        ),
                        widget.config.maxRewardedReferrals,
                        max: 100,
                      ),
                    ]),
                  ],
                ),
              ),
              _reward(
                widget.config.referrerReward,
                _referrerType,
                referrer: true,
              ),
              _reward(
                widget.config.referredReward,
                _referredType,
                referrer: false,
              ),
              _card(
                _t('Eligible service areas', 'مناطق الخدمة المؤهلة'),
                _areaControls(),
              ),
              _card(
                _t('Budget caps', 'حدود الميزانية'),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _t(
                        'A zero budget blocks spending for that period.',
                        'الميزانية الصفرية تمنع الإنفاق في تلك الفترة.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    _fieldsLayout([
                      for (final (key, title, cap) in [
                        (
                          'dailyBudgetIqd',
                          _t('Daily budget', 'الميزانية اليومية'),
                          widget.config.dailyBudgetIqd,
                        ),
                        (
                          'weeklyBudgetIqd',
                          _t('Weekly budget', 'الميزانية الأسبوعية'),
                          widget.config.weeklyBudgetIqd,
                        ),
                        (
                          'monthlyBudgetIqd',
                          _t('Monthly budget', 'الميزانية الشهرية'),
                          widget.config.monthlyBudgetIqd,
                        ),
                      ])
                        _number(
                          key,
                          title,
                          cap,
                          unit: _iqd,
                          min: 0,
                          max: _maxIqd,
                          unlimited: true,
                        ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: widget.busy ? null : () => _submit(previewOnly: true),
              icon: const Icon(Icons.preview_outlined),
              label: Text(_t('Preview changes', 'معاينة التغييرات')),
            ),
            FilledButton.icon(
              onPressed: widget.busy ? null : () => _submit(previewOnly: false),
              icon: const Icon(Icons.save_outlined),
              label: Text(_t('Save programme', 'حفظ البرنامج')),
            ),
          ],
        ),
      ),
      ?widget.preview,
    ],
  );
}

class _AreaDialog extends StatefulWidget {
  const _AreaDialog({
    required this.title,
    required this.labels,
    required this.selected,
    required this.isAr,
  });

  final String title;
  final Map<String, String> labels;
  final List<String> selected;
  final bool isAr;

  @override
  State<_AreaDialog> createState() => _AreaDialogState();
}

class _AreaDialogState extends State<_AreaDialog> {
  static const _maxAreas = 200;
  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  late final _selected = widget.selected.toSet();
  final _search = TextEditingController();

  String _t(String en, String ar) => widget.isAr ? ar : en;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    final lower = query.toLowerCase();
    final all = {
      ...widget.labels,
      for (final id in _selected) id: widget.labels[id] ?? id,
    };
    final matches =
        all.entries
            .where(
              (area) =>
                  area.key.toLowerCase().contains(lower) ||
                  area.value.toLowerCase().contains(lower),
            )
            .toList()
          ..sort((a, b) => a.value.compareTo(b.value));
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        height: 330,
        child: Column(
          children: [
            TextField(
              controller: _search,
              decoration: InputDecoration(
                labelText: _t(
                  'Search or enter an exact ID',
                  'ابحث أو أدخل المعرّف بدقة',
                ),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_selected.length >= _maxAreas)
              Text(
                _t(
                  'Selection limit: $_maxAreas areas',
                  'الحد الأقصى للاختيار: $_maxAreas منطقة',
                ),
              ),
            if (_selected.length < _maxAreas &&
                !all.containsKey(query) &&
                _idPattern.hasMatch(query))
              TextButton(
                onPressed: () => setState(() {
                  _selected.add(query);
                  _search.clear();
                }),
                child: Text(_t('Add ID: $query', 'إضافة المعرّف: $query')),
              ),
            Expanded(
              child: ListView.builder(
                primary: false,
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final area = matches[index];
                  final selected = _selected.contains(area.key);
                  return CheckboxListTile(
                    title: Text(area.value),
                    subtitle: area.key == area.value ? null : Text(area.key),
                    value: selected,
                    onChanged: !selected && _selected.length >= _maxAreas
                        ? null
                        : (checked) => setState(() {
                            if (checked == true) {
                              _selected.add(area.key);
                            } else {
                              _selected.remove(area.key);
                            }
                          }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_t('Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _selected.toList()),
          child: Text(_t('Apply selection', 'تطبيق الاختيار')),
        ),
      ],
    );
  }
}
