import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

/// Admin competitions. Rankings, approval, and receipts stay in Firebase.
/// Prize payment is recorded here and is not written into driver wallets.
class AdminCompetitionsPage extends StatefulWidget {
  const AdminCompetitionsPage({super.key});

  @override
  State<AdminCompetitionsPage> createState() => _AdminCompetitionsPageState();
}

class _AdminCompetitionsPageState extends State<AdminCompetitionsPage> {
  final _titleAr = TextEditingController();
  final _titleEn = TextEditingController();
  final _bodyAr = TextEditingController();
  final _bodyEn = TextEditingController();
  final _rulesAr = TextEditingController();
  final _rulesEn = TextEditingController();
  final _minRides = TextEditingController(text: '5');
  final _budget = TextEditingController();
  final _customWinners = TextEditingController(text: '3');
  final _prizes = <TextEditingController>[];

  String _audience = 'customer';
  String _period = 'weekly';
  int _winnerPreset = 3;
  String _provinceId = '';
  String _districtId = '';
  String _subId = '';
  DateTime _start = DateTime.now();
  DateTime _end = DateTime.now().add(const Duration(days: 7));
  String? _editingId;
  String? _selectedId;
  var _busy = false;
  String? _error;

  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  @override
  void initState() {
    super.initState();
    _resizePrizes(3);
  }

  @override
  void dispose() {
    _titleAr.dispose();
    _titleEn.dispose();
    _bodyAr.dispose();
    _bodyEn.dispose();
    _rulesAr.dispose();
    _rulesEn.dispose();
    _minRides.dispose();
    _budget.dispose();
    _customWinners.dispose();
    for (final prize in _prizes) {
      prize.dispose();
    }
    super.dispose();
  }

  int get _winnerCount {
    if (_winnerPreset == 0) {
      return int.tryParse(_customWinners.text.trim()) ?? 0;
    }
    return _winnerPreset;
  }

  void _resizePrizes(int count) {
    while (_prizes.length < count) {
      _prizes.add(TextEditingController());
    }
    while (_prizes.length > count) {
      _prizes.removeLast().dispose();
    }
  }

  void _applyPeriod(String period) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = switch (period) {
      'weekly' => start.add(const Duration(days: 7)),
      'monthly' => DateTime(start.year, start.month + 1, start.day),
      'bimonthly' => DateTime(start.year, start.month + 2, start.day),
      'quarterly' => DateTime(start.year, start.month + 3, start.day),
      _ => _end,
    };
    setState(() {
      _period = period;
      if (period != 'custom') {
        _start = start;
        _end = end;
      }
    });
  }

  Future<void> _pickDate({required bool isStart}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _start : _end,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _start = picked;
      } else {
        _end = DateTime(picked.year, picked.month, picked.day, 23, 59);
      }
      _period = 'custom';
    });
  }

  Future<void> _save({required bool publish}) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final count = _winnerCount;
    _resizePrizes(count);
    final prizes = _prizes.map((c) => int.tryParse(c.text.trim()) ?? -1).toList();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _functions.httpsCallable('saveCompetition').call({
        if (_editingId != null) 'id': _editingId,
        'audience': _audience,
        'period': _period,
        'titleAr': _titleAr.text.trim(),
        'titleEn': _titleEn.text.trim(),
        'bodyAr': _bodyAr.text.trim(),
        'bodyEn': _bodyEn.text.trim(),
        'rulesAr': _rulesAr.text.trim(),
        'rulesEn': _rulesEn.text.trim(),
        'winnerCount': count,
        'prizeAmountsIqd': prizes,
        'minCompletedPaidRides': int.tryParse(_minRides.text.trim()) ?? 0,
        'maxBudgetIqd': int.tryParse(_budget.text.trim()) ?? 0,
        'provinceId': _provinceId,
        'districtId': _districtId,
        'subDistrictId': _subId,
        'startsAt': _start.millisecondsSinceEpoch,
        'endsAt': _end.millisecondsSinceEpoch,
        'publish': publish,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            publish
                ? (isAr ? 'تم نشر المسابقة' : 'Competition published')
                : (isAr ? 'تم حفظ المسودة' : 'Draft saved'),
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      setState(() => _error = error.message ?? error.code);
    } catch (error) {
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _load(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final prizes = (data['prizeAmountsIqd'] as List?) ?? const [];
    setState(() {
      _editingId = doc.id;
      _selectedId = doc.id;
      _audience = '${data['audience'] ?? 'customer'}';
      _period = '${data['period'] ?? 'custom'}';
      _titleAr.text = '${data['titleAr'] ?? ''}';
      _titleEn.text = '${data['titleEn'] ?? ''}';
      _bodyAr.text = '${data['bodyAr'] ?? ''}';
      _bodyEn.text = '${data['bodyEn'] ?? ''}';
      _rulesAr.text = '${data['rulesAr'] ?? ''}';
      _rulesEn.text = '${data['rulesEn'] ?? ''}';
      _minRides.text = '${data['minCompletedPaidRides'] ?? 1}';
      _budget.text = '${data['maxBudgetIqd'] ?? ''}';
      _provinceId = '${data['provinceId'] ?? ''}';
      _districtId = '${data['districtId'] ?? ''}';
      _subId = '${data['subDistrictId'] ?? ''}';
      final count = (data['winnerCount'] as num?)?.toInt() ?? prizes.length;
      _winnerPreset = (count == 3 || count == 5 || count == 10) ? count : 0;
      _customWinners.text = '$count';
      _resizePrizes(count);
      for (var i = 0; i < _prizes.length; i++) {
        _prizes[i].text = i < prizes.length ? '${prizes[i]}' : '';
      }
      final start = data['startsAt'];
      final end = data['endsAt'];
      if (start is Timestamp) _start = start.toDate();
      if (end is Timestamp) _end = end.toDate();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final dateFormat = DateFormat.yMMMd(isAr ? 'ar' : 'en');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          isAr ? 'مسابقات الزبائن والسائقين' : 'Customer and driver competitions',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          isAr
              ? 'الجوائز تُعتمد من الإدارة بعد انتهاء المسابقة. لا تُضاف إلى المحفظة أو العمولة أو الرصيد الترحيبي.'
              : 'Rewards stay pending until an admin approves them. They are not added to wallets, commission, or welcome credit.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(
              value: 'customer',
              label: Text(isAr ? 'زبائن' : 'Customers'),
            ),
            ButtonSegment(
              value: 'driver',
              label: Text(isAr ? 'سائقون' : 'Drivers'),
            ),
          ],
          selected: {_audience},
          onSelectionChanged: (value) => setState(() => _audience = value.first),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final period in const ['weekly', 'monthly', 'bimonthly', 'quarterly', 'custom'])
              ChoiceChip(
                label: Text(_periodLabel(period, isAr)),
                selected: _period == period,
                onSelected: (_) => _applyPeriod(period),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _titleAr,
          decoration: InputDecoration(labelText: isAr ? 'العنوان بالعربية' : 'Arabic title'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _titleEn,
          decoration: InputDecoration(labelText: isAr ? 'العنوان بالإنجليزية' : 'English title'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _bodyAr,
          decoration: InputDecoration(labelText: isAr ? 'النص بالعربية' : 'Arabic message'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _bodyEn,
          decoration: InputDecoration(labelText: isAr ? 'النص بالإنجليزية' : 'English message'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _rulesAr,
          decoration: InputDecoration(labelText: isAr ? 'الشروط بالعربية' : 'Arabic rules'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _rulesEn,
          decoration: InputDecoration(labelText: isAr ? 'الشروط بالإنجليزية' : 'English rules'),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final count in const [3, 5, 10])
              ChoiceChip(
                label: Text(isAr ? 'أفضل $count' : 'Top $count'),
                selected: _winnerPreset == count,
                onSelected: (_) => setState(() {
                  _winnerPreset = count;
                  _resizePrizes(count);
                }),
              ),
            ChoiceChip(
              label: Text(isAr ? 'عدد مخصص' : 'Custom'),
              selected: _winnerPreset == 0,
              onSelected: (_) => setState(() => _winnerPreset = 0),
            ),
            if (_winnerPreset == 0)
              SizedBox(
                width: 80,
                child: TextField(
                  controller: _customWinners,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: isAr ? 'العدد' : 'Count'),
                  onChanged: (value) {
                    final count = (int.tryParse(value.trim()) ?? 1).clamp(1, 20);
                    setState(() => _resizePrizes(count));
                  },
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _prizes.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: _prizes[i],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: isAr
                    ? 'جائزة المركز ${i + 1} (د.ع)'
                    : 'Prize for rank ${i + 1} (IQD)',
              ),
            ),
          ),
        TextField(
          controller: _minRides,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: isAr
                ? 'الحد الأدنى للمشاوير المدفوعة المكتملة'
                : 'Minimum completed paid rides',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _budget,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: isAr ? 'الحد الأعلى للميزانية (د.ع)' : 'Maximum budget (IQD)',
          ),
        ),
        const SizedBox(height: 8),
        ListenableBuilder(
          listenable: ServiceAreaCatalog.instance,
          builder: (context, _) {
            final catalog = ServiceAreaCatalog.instance;
            final provinces = catalog.activeProvinces;
            final districts = catalog.activeDistrictsForProvince(
              _provinceId.isEmpty ? null : _provinceId,
            );
            final subs = _districtId.isNotEmpty
                ? catalog.activeSubsForDistrict(_districtId)
                : catalog.activeSubsForProvince(
                    _provinceId.isEmpty ? null : _provinceId,
                  );
            return Column(
              children: [
                _areaDropdown(
                  label: isAr ? 'المحافظة (اختياري)' : 'Governorate (optional)',
                  value: _provinceId,
                  items: [
                    for (final province in provinces)
                      DropdownMenuItem(
                        value: province.id,
                        child: Text(isAr ? province.nameAr : province.nameEn),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _provinceId = value ?? '';
                    _districtId = '';
                    _subId = '';
                  }),
                ),
                _areaDropdown(
                  label: isAr ? 'القضاء (اختياري)' : 'District (optional)',
                  value: _districtId,
                  items: [
                    for (final district in districts)
                      DropdownMenuItem(
                        value: district.id,
                        child: Text(isAr ? district.nameAr : district.nameEn),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _districtId = value ?? '';
                    _subId = '';
                  }),
                ),
                _areaDropdown(
                  label: isAr ? 'الناحية (اختياري)' : 'Subdistrict (optional)',
                  value: _subId,
                  items: [
                    for (final sub in subs)
                      DropdownMenuItem(
                        value: sub.id,
                        child: Text(isAr ? sub.nameAr : sub.nameEn),
                      ),
                  ],
                  onChanged: (value) => setState(() => _subId = value ?? ''),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: () => _pickDate(isStart: true),
              child: Text('${isAr ? 'من' : 'From'} ${dateFormat.format(_start)}'),
            ),
            OutlinedButton(
              onPressed: () => _pickDate(isStart: false),
              child: Text('${isAr ? 'إلى' : 'To'} ${dateFormat.format(_end)}'),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: _busy ? null : () => _save(publish: true),
              child: Text(isAr ? 'نشر وإشعار' : 'Publish and notify'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _save(publish: false),
              child: Text(isAr ? 'حفظ مسودة' : 'Save draft'),
            ),
            TextButton(
              onPressed: () => setState(() => _editingId = null),
              child: Text(isAr ? 'مسابقة جديدة' : 'New competition'),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          isAr ? 'المسابقات والترتيب المباشر' : 'Competitions and live rankings',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('competitions').limit(40).snapshots(),
          builder: (context, snapshot) {
            final docs = snapshot.data?.docs.toList() ?? [];
            docs.sort((a, b) {
              final aTime = a.data()['createdAt'];
              final bTime = b.data()['createdAt'];
              final aMs = aTime is Timestamp ? aTime.millisecondsSinceEpoch : 0;
              final bMs = bTime is Timestamp ? bTime.millisecondsSinceEpoch : 0;
              return bMs.compareTo(aMs);
            });
            if (docs.isEmpty) {
              return Text(isAr ? 'لا توجد مسابقات بعد' : 'No competitions yet');
            }
            return Column(
              children: [
                for (final doc in docs)
                  Card(
                    child: ListTile(
                      selected: doc.id == _selectedId,
                      title: Text(
                        isAr
                            ? '${doc.data()['titleAr'] ?? ''}'
                            : '${doc.data()['titleEn'] ?? ''}',
                      ),
                      subtitle: Text(_budgetLine(doc.data(), isAr)),
                      onTap: () => _load(doc),
                      trailing: _CompetitionActions(
                        id: doc.id,
                        status: '${doc.data()['status'] ?? ''}',
                        functions: _functions,
                      ),
                    ),
                  ),
                if (_selectedId != null) ...[
                  const SizedBox(height: 12),
                  _Standings(
                    competitionId: _selectedId!,
                    status: '${docs.where((doc) => doc.id == _selectedId).map((doc) => doc.data()['status']).firstOrNull ?? ''}',
                    audience: '${docs.where((doc) => doc.id == _selectedId).map((doc) => doc.data()['audience']).firstOrNull ?? ''}',
                    functions: _functions,
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  String _periodLabel(String period, bool isAr) {
    return switch (period) {
      'weekly' => isAr ? 'أسبوعي' : 'Weekly',
      'monthly' => isAr ? 'شهري' : 'Monthly',
      'bimonthly' => isAr ? 'كل شهرين' : 'Every two months',
      'quarterly' => isAr ? 'ربع سنوي' : 'Quarterly',
      _ => isAr ? 'مخصص' : 'Custom',
    };
  }

  String _budgetLine(Map<String, dynamic> data, bool isAr) {
    final total = (data['totalBudgetIqd'] as num?)?.toInt() ??
        (data['maxBudgetIqd'] as num?)?.toInt() ??
        0;
    final reserved = (data['reservedBudgetIqd'] as num?)?.toInt() ?? 0;
    final approved = (data['approvedRewardsIqd'] as num?)?.toInt() ?? 0;
    final paid = (data['paidRewardsIqd'] as num?)?.toInt() ?? 0;
    final remaining = (data['remainingBudgetIqd'] as num?)?.toInt() ??
        (total - reserved);
    final money = isAr ? 'د.ع' : 'IQD';
    return '${data['audience']} • ${data['status']} • ${data['period']}\n'
        '${isAr ? 'الميزانية' : 'Budget'} $total $money • '
        '${isAr ? 'المحجوز' : 'Reserved'} $reserved • '
        '${isAr ? 'المعتمد' : 'Approved'} $approved • '
        '${isAr ? 'المدفوع' : 'Paid'} $paid • '
        '${isAr ? 'المتبقي' : 'Remaining'} $remaining';
  }

  Widget _areaDropdown({
    required String label,
    required String value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    final known = items.map((item) => item.value).toSet();
    final selected = known.contains(value) ? value : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DropdownButtonFormField<String>(
        value: selected,
        decoration: InputDecoration(labelText: label),
        items: [
          DropdownMenuItem(value: '', child: Text(label)),
          ...items,
        ],
        onChanged: onChanged,
      ),
    );
  }
}

class _CompetitionActions extends StatelessWidget {
  const _CompetitionActions({
    required this.id,
    required this.status,
    required this.functions,
  });

  final String id;
  final String status;
  final FirebaseFunctions functions;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Wrap(
      spacing: 4,
      children: [
        if (status == 'active')
          TextButton(
            onPressed: () => functions.httpsCallable('closeCompetitionNow').call({'id': id}),
            child: Text(isAr ? 'إنهاء وترتيب' : 'End and rank'),
          ),
        if (status == 'pending_approval')
          TextButton(
            onPressed: () =>
                functions.httpsCallable('approveCompetitionWinners').call({'id': id}),
            child: Text(isAr ? 'اعتماد كل الفائزين' : 'Approve all winners'),
          ),
      ],
    );
  }
}

class _Standings extends StatelessWidget {
  const _Standings({
    required this.competitionId,
    required this.status,
    required this.audience,
    required this.functions,
  });

  final String competitionId;
  final String status;
  final String audience;
  final FirebaseFunctions functions;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final catalog = ServiceAreaCatalog.instance;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('competitions')
          .doc(competitionId)
          .collection('entries')
          .snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs.toList() ?? [];
        docs.sort((a, b) {
          final count =
              ((b.data()['paidRideCount'] as num?) ?? 0).compareTo(
            (a.data()['paidRideCount'] as num?) ?? 0,
          );
          if (count != 0) return count;
          final rankA = (a.data()['rank'] as num?)?.toInt() ?? 999;
          final rankB = (b.data()['rank'] as num?)?.toInt() ?? 999;
          return rankA.compareTo(rankB);
        });
        if (docs.isEmpty) {
          return Text(isAr ? 'لا يوجد ترتيب بعد' : 'No rankings yet');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isAr ? 'الترتيب المباشر' : 'Live ranking',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final doc in docs)
              _EntryTile(
                competitionId: competitionId,
                entryId: doc.id,
                data: doc.data(),
                areaLabel: _areaLabel(catalog, doc.data(), isAr),
                canRecordPayment: audience == 'customer' &&
                    (status == 'approved' || status == 'pending_approval'),
                audience: audience,
                functions: functions,
              ),
          ],
        );
      },
    );
  }

  String _areaLabel(
    ServiceAreaCatalog catalog,
    Map<String, dynamic> data,
    bool isAr,
  ) {
    final sub = '${data['subDistrictId'] ?? ''}';
    final district = '${data['districtId'] ?? ''}';
    final province = '${data['provinceId'] ?? ''}';
    final stored = [
      '${data[isAr ? 'provinceNameAr' : 'provinceNameEn'] ?? ''}',
      '${data[isAr ? 'districtNameAr' : 'districtNameEn'] ?? ''}',
      '${data[isAr ? 'subNameAr' : 'subNameEn'] ?? ''}',
    ].where((part) => part.trim().isNotEmpty).join(' • ');
    if (stored.isNotEmpty) return stored;
    final parts = <String>[
      if (province.isNotEmpty) catalog.localizedProvinceName(province, isAr: isAr),
      if (district.isNotEmpty) catalog.localizedDistrictName(district, isAr: isAr),
      if (sub.isNotEmpty) catalog.localizedSubName(sub, isAr: isAr),
    ];
    return parts.where((part) => part.trim().isNotEmpty).join(' • ');
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.competitionId,
    required this.entryId,
    required this.data,
    required this.areaLabel,
    required this.canRecordPayment,
    required this.audience,
    required this.functions,
  });

  final String competitionId;
  final String entryId;
  final Map<String, dynamic> data;
  final String areaLabel;
  final bool canRecordPayment;
  final String audience;
  final FirebaseFunctions functions;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final name = '${data['name'] ?? ''}'.trim();
    final phone = '${data['phone'] ?? ''}'.trim();
    final rides = (data['paidRideCount'] as num?)?.toInt() ?? 0;
    final rank = (data['rank'] as num?)?.toInt();
    final prize = (data['prizeIqd'] as num?)?.toInt() ?? 0;
    final provisional = data['provisional'] == true;
    final rewardStatus = '${data['rewardStatus'] ?? data['paymentStatus'] ?? 'none'}';
    final receipt = '${data['receiptStoragePath'] ?? ''}';
    final statusLabel = switch (rewardStatus) {
      'pending_approval' || 'pending' => isAr ? 'بانتظار الموافقة' : 'Pending approval',
      'approved' => isAr ? 'تمت الموافقة' : 'Approved',
      'paid' => isAr ? 'مدفوعة' : 'Paid',
      'rejected' => isAr ? 'مرفوضة' : 'Rejected',
      'crediting' => isAr ? 'قيد الإضافة' : 'Crediting',
      _ => isAr ? 'غير فائز' : 'Not a winner',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${rank ?? '–'}. ${name.isEmpty ? entryId : name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(phone.isEmpty ? '—' : phone),
            Text('${isAr ? 'رقم الحساب' : 'Account ID'}: $entryId'),
            Text('${isAr ? 'المحافظة / القضاء / الناحية' : 'Governorate / district / subdistrict'}: ${areaLabel.isEmpty ? '—' : areaLabel}'),
            Text('${isAr ? 'المشاوير المؤهلة' : 'Eligible completed rides'}: $rides'),
            Text('${isAr ? 'الترتيب' : 'Ranking'}: ${rank ?? '—'}'),
            Text('${isAr ? 'الجائزة' : 'Prize'}: $prize'),
            Text('${isAr ? 'الحالة' : 'Status'}: $statusLabel'),
            Wrap(
              spacing: 8,
              children: [
                if (phone.isNotEmpty) ...[
                  TextButton(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                    child: Text(isAr ? 'اتصال' : 'Call'),
                  ),
                  TextButton(
                    onPressed: () {
                      final digits = phone.replaceAll(RegExp(r'\D'), '');
                      launchUrl(Uri.parse('https://wa.me/$digits'));
                    },
                    child: Text(isAr ? 'واتساب' : 'WhatsApp'),
                  ),
                ],
                TextButton(
                  onPressed: () => _showRides(context),
                  child: Text(isAr ? 'سجل المشاوير' : 'Ride history'),
                ),
                if (provisional &&
                    rewardStatus != 'paid' &&
                    rewardStatus != 'rejected' &&
                    rewardStatus != 'approved')
                  TextButton(
                    onPressed: () => functions.httpsCallable('approveCompetitionWinners').call({
                      'id': competitionId,
                      'userId': entryId,
                    }),
                    child: Text(
                      audience == 'driver'
                          ? (isAr ? 'موافقة وإضافة للمحفظة' : 'Approve and credit wallet')
                          : (isAr ? 'موافقة' : 'Approve'),
                    ),
                  ),
                if (rewardStatus != 'paid' && rewardStatus != 'rejected' && provisional)
                  TextButton(
                    onPressed: () => functions.httpsCallable('rejectCompetitionWinner').call({
                      'id': competitionId,
                      'userId': entryId,
                    }),
                    child: Text(isAr ? 'رفض' : 'Reject'),
                  ),
                if (canRecordPayment && rewardStatus == 'approved')
                  TextButton(
                    onPressed: () => _uploadReceipt(context),
                    child: Text(isAr ? 'تسجيل الدفع ورفع الإيصال' : 'Record payment and upload receipt'),
                  ),
                if (receipt.isNotEmpty)
                  TextButton(
                    onPressed: () => _viewReceipt(context, receipt),
                    child: Text(isAr ? 'عرض الإيصال' : 'View receipt'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRides(BuildContext context) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final rides = await FirebaseFirestore.instance
        .collection('competitions')
        .doc(competitionId)
        .collection('entries')
        .doc(entryId)
        .collection('rides')
        .get();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAr ? 'مشاوير محتسبة' : 'Counted rides'),
        content: SizedBox(
          width: 420,
          child: rides.docs.isEmpty
              ? Text(isAr ? 'لا توجد مشاوير' : 'No rides')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final ride in rides.docs)
                      ListTile(
                        title: Text(
                          '${ride.data()['pickupLabel'] ?? ''} → ${ride.data()['destinationLabel'] ?? ''}',
                        ),
                        subtitle: Text(
                          '${ride.id} • ${ride.data()['fareAmountIqd'] ?? 0} IQD',
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(isAr ? 'إغلاق' : 'Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _uploadReceipt(BuildContext context) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (image == null || !context.mounted) return;
    try {
      final bytes = await image.readAsBytes();
      final path = 'competition_receipts/$competitionId/$entryId.jpg';
      await FirebaseStorage.instance.ref(path).putData(
            bytes,
            SettableMetadata(contentType: 'image/jpeg'),
          );
      await functions.httpsCallable('recordCompetitionPayment').call({
        'competitionId': competitionId,
        'userId': entryId,
        'receiptStoragePath': path,
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'تم تسجيل الدفع' : 'Payment recorded')),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message ?? error.code)),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  Future<void> _viewReceipt(BuildContext context, String path) async {
    final url = await FirebaseStorage.instance.ref(path).getDownloadURL();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: Image.network(url),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}
