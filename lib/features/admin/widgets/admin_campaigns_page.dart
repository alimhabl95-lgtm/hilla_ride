import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/utils/web_download.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ui_kit.dart';

/// Independent promotional campaigns. Nothing here changes a fare until the
/// master switch is on and the backend that reads it has been deployed.
class AdminCampaignsPage extends StatefulWidget {
  const AdminCampaignsPage({super.key});

  @override
  State<AdminCampaignsPage> createState() => _AdminCampaignsPageState();
}

class _AdminCampaignsPageState extends State<AdminCampaignsPage> {
  final _name = TextEditingController(text: 'مشوارك علينا');
  final _descriptionAr = TextEditingController();
  final _descriptionEn = TextEditingController();
  final _imageUrl = TextEditingController();
  final _maxDiscount = TextEditingController(text: '2000');
  final _percent = TextEditingController(text: '0');
  final _rideLimit = TextEditingController(text: '100');
  final _perCustomer = TextEditingController(text: '1');
  final _budget = TextEditingController(text: '200000');
  final _search = TextEditingController();

  var _loading = true;
  var _saving = false;
  var _enabled = false;
  var _allAreas = false;
  var _notify = false;
  var _allowStacking = false;
  var _discountType = 'fixed';
  var _scope = 'local';
  var _audience = 'all';
  var _status = 'draft';
  DateTime _start = DateTime.now();
  DateTime _end = DateTime.now().add(const Duration(days: 2));
  List<_AreaOption> _areas = const [];
  final _selectedAreas = <String>{};
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _campaigns = const [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _rides = const [];
  String? _error;
  String _areaFilter = '';
  String _campaignFilter = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _descriptionAr.dispose();
    _descriptionEn.dispose();
    _imageUrl.dispose();
    _maxDiscount.dispose();
    _percent.dispose();
    _rideLimit.dispose();
    _perCustomer.dispose();
    _budget.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final db = FirebaseFirestore.instance;
      final master = await db.collection('config').doc('promotionalCampaigns').get();
      final areas = await db.collection('serviceSubDistricts').limit(50).get();
      final campaigns = await db.collection('promotionalCampaigns').limit(40).get();
      final rides = await db.collection('promotionalReservations').limit(40).get();
      if (!mounted) return;
      setState(() {
        _enabled = master.data()?['enabled'] == true;
        _areas = [
          for (final doc in areas.docs)
            _AreaOption(
              doc.id,
              (doc.data()['nameAr'] ?? doc.data()['name'] ?? doc.id).toString(),
            ),
        ];
        _campaigns = campaigns.docs;
        _rides = rides.docs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  DateTime _iraqToUtc(DateTime wall) {
    return DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute)
        .subtract(const Duration(hours: 3));
  }

  Future<void> _pickDate({required bool start}) async {
    final current = start ? _start : _end;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (!mounted) return;
    final next = DateTime(
      date.year,
      date.month,
      date.day,
      time?.hour ?? current.hour,
      time?.minute ?? current.minute,
    );
    setState(() {
      if (start) {
        _start = next;
      } else {
        _end = next;
      }
    });
  }

  Future<void> _save({String? id}) async {
    final discount = int.tryParse(_maxDiscount.text.trim()) ?? 0;
    final rides = int.tryParse(_rideLimit.text.trim()) ?? 0;
    final budget = int.tryParse(_budget.text.trim()) ?? 0;
    final perCustomer = int.tryParse(_perCustomer.text.trim()) ?? 0;
    if (_name.text.trim().isEmpty || discount <= 0 || rides <= 0 || budget <= 0) {
      setState(() => _error = 'أكمل الاسم والخصم وعدد المشاوير والميزانية.');
      return;
    }
    if (!_allAreas && _selectedAreas.isEmpty) {
      setState(() => _error = 'اختر منطقة واحدة على الأقل أو كل المناطق.');
      return;
    }
    setState(() => _saving = true);
    try {
      final db = FirebaseFirestore.instance;
      final ref = id == null
          ? db.collection('promotionalCampaigns').doc()
          : db.collection('promotionalCampaigns').doc(id);
      final data = {
        'name': _name.text.trim(),
        'descriptionAr': _descriptionAr.text.trim(),
        'descriptionEn': _descriptionEn.text.trim(),
        'imageUrl': _imageUrl.text.trim(),
        'discountType': _discountType,
        'percent': int.tryParse(_percent.text.trim()) ?? 0,
        'maxDiscountIqd': discount,
        'rideLimit': rides,
        'maxRidesPerCustomer': perCustomer,
        'budgetIqd': budget,
        'allAreas': _allAreas,
        'areaIds': _selectedAreas.toList(),
        'scope': _scope,
        'audience': _audience,
        'status': _status,
        'notifyCustomers': _notify,
        'allowStacking': _allowStacking,
        'startAt': Timestamp.fromDate(_iraqToUtc(_start)),
        'endAt': Timestamp.fromDate(_iraqToUtc(_end)),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      await ref.set(data, SetOptions(merge: true));
      await db.collection('promotionalCampaignAudits').add({
        'campaignId': ref.id,
        'action': id == null ? 'create' : 'edit',
        'name': _name.text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setEnabled(bool value) async {
    await FirebaseFirestore.instance.collection('config').doc('promotionalCampaigns').set({
      'enabled': value,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    setState(() => _enabled = value);
  }

  Future<void> _setStatus(String id, String status) async {
    await FirebaseFirestore.instance.collection('promotionalCampaigns').doc(id).set({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await FirebaseFirestore.instance.collection('promotionalCampaignAudits').add({
      'campaignId': id,
      'action': status,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await _load();
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> get _visibleRides {
    final query = _search.text.trim();
    return [
      for (final ride in _rides)
        if ((_areaFilter.isEmpty || ride.data()['pickupAreaId'] == _areaFilter) &&
            (_campaignFilter.isEmpty || ride.data()['campaignId'] == _campaignFilter) &&
            (query.isEmpty || ride.id.contains(query) ||
                '${ride.data()['customerId'] ?? ''}'.contains(query)))
          ride,
    ];
  }

  Future<void> _export(bool excel) async {
    final rows = _visibleRides;
    final headers = [
      'rideId',
      'customerId',
      'driverId',
      'area',
      'campaign',
      'original',
      'discount',
      'customerPays',
      'compensation',
      'commission',
      'status',
    ];
    if (excel) {
      final book = Excel.createExcel();
      final sheet = book['Campaigns'];
      sheet.appendRow(headers.map(TextCellValue.new).toList());
      for (final ride in rows) {
        final data = ride.data();
        sheet.appendRow([
          TextCellValue(ride.id),
          TextCellValue('${data['customerId'] ?? ''}'),
          TextCellValue('${data['driverId'] ?? ''}'),
          TextCellValue('${data['pickupAreaId'] ?? ''}'),
          TextCellValue('${data['campaignName'] ?? ''}'),
          IntCellValue((data['originalFareIqd'] as num?)?.toInt() ?? 0),
          IntCellValue((data['discountIqd'] as num?)?.toInt() ?? 0),
          IntCellValue((data['customerPaysIqd'] as num?)?.toInt() ?? 0),
          IntCellValue((data['discountIqd'] as num?)?.toInt() ?? 0),
          IntCellValue((data['commissionIqd'] as num?)?.toInt() ?? 0),
          TextCellValue('${data['status'] ?? ''}'),
        ]);
      }
      final bytes = book.encode();
      if (bytes == null) return;
      await downloadBinaryFile(
        filename: 'promotional-campaigns.xlsx',
        bytes: bytes,
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      return;
    }
    final lines = [
      headers.join(','),
      for (final ride in rows)
        [
          ride.id,
          ride.data()['customerId'],
          ride.data()['driverId'],
          ride.data()['pickupAreaId'],
          ride.data()['campaignName'],
          ride.data()['originalFareIqd'],
          ride.data()['discountIqd'],
          ride.data()['customerPaysIqd'],
          ride.data()['discountIqd'],
          ride.data()['commissionIqd'],
          ride.data()['status'],
        ].map((value) => '"${value ?? ''}"').join(','),
    ];
    await downloadBinaryFile(
      filename: 'promotional-campaigns.csv',
      bytes: utf8.encode('\uFEFF${lines.join('\r\n')}'),
      mimeType: 'text/csv;charset=utf-8',
    );
  }

  @override
  Widget build(BuildContext context) {
    final reservedBudget = _campaigns.fold<int>(
      0,
      (total, doc) => total + ((doc.data()['reservedBudgetIqd'] as num?)?.toInt() ?? 0),
    );
    final spent = _campaigns.fold<int>(
      0,
      (total, doc) => total + ((doc.data()['spentBudgetIqd'] as num?)?.toInt() ?? 0),
    );
    final budget = _campaigns.fold<int>(
      0,
      (total, doc) => total + ((doc.data()['budgetIqd'] as num?)?.toInt() ?? 0),
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          AdminToolbar(
            title: 'إدارة الخصومات والعروض',
            subtitle:
                'خصم الشركة لا يقلل أجرة الكابتن. التفعيل مغلق حتى الموافقة الصريحة.',
            count: _campaigns.length,
            actions: [
              AdminStatusChip(
                label: _enabled ? 'المفتاح العام: مفعّل' : 'المفتاح العام: مغلق',
                tone: _enabled
                    ? AdminStatusTone.warning
                    : AdminStatusTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 8),
          AdminSurfaceCard(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('تفعيل العروض على مستوى النظام'),
              subtitle: const Text(
                'مغلق افتراضياً. لا يغيّر أجرة منشورة قبل نشر الدوال والموافقة.',
              ),
              value: _enabled,
              activeThumbColor: AdminChrome.brandOrange,
              onChanged: _setEnabled,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: const TextStyle(color: AdminChrome.danger),
              ),
            ),
          if (_loading) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in [
                ('الميزانية', budget, Icons.account_balance_wallet_outlined, AdminChrome.brandOrange),
                ('المحجوز', reservedBudget, Icons.lock_clock_outlined, AdminChrome.warning),
                ('المصروف', spent, Icons.payments_outlined, AdminChrome.info),
                (
                  'المتبقي',
                  (budget - reservedBudget - spent).clamp(0, budget),
                  Icons.savings_outlined,
                  AdminChrome.success,
                ),
              ])
                SizedBox(
                  width: 180,
                  child: AdminKpiTile(
                    label: item.$1,
                    value: '${item.$2}',
                    icon: item.$3,
                    accent: item.$4,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم الحملة')),
          TextField(controller: _descriptionAr, decoration: const InputDecoration(labelText: 'الوصف بالعربية')),
          TextField(controller: _descriptionEn, decoration: const InputDecoration(labelText: 'English description')),
          TextField(controller: _imageUrl, decoration: const InputDecoration(labelText: 'رابط الصورة')),
          if (_imageUrl.text.startsWith('https://'))
            Image.network(_imageUrl.text, height: 80, errorBuilder: (_, _, _) => const SizedBox.shrink()),
          TextField(controller: _maxDiscount, decoration: const InputDecoration(labelText: 'أقصى خصم للمشوار'), keyboardType: TextInputType.number),
          DropdownButtonFormField<String>(
            initialValue: _discountType,
            decoration: const InputDecoration(labelText: 'نوع الخصم'),
            items: const [
              DropdownMenuItem(value: 'fixed', child: Text('مبلغ ثابت')),
              DropdownMenuItem(value: 'percent', child: Text('نسبة بحد أعلى')),
              DropdownMenuItem(value: 'free', child: Text('مشوار مجاني حتى مبلغ')),
            ],
            onChanged: (value) => setState(() => _discountType = value ?? 'fixed'),
          ),
          if (_discountType == 'percent')
            TextField(controller: _percent, decoration: const InputDecoration(labelText: 'النسبة'), keyboardType: TextInputType.number),
          TextField(controller: _rideLimit, decoration: const InputDecoration(labelText: 'عدد المشاوير'), keyboardType: TextInputType.number),
          TextField(controller: _perCustomer, decoration: const InputDecoration(labelText: 'الحد لكل زبون'), keyboardType: TextInputType.number),
          TextField(controller: _budget, decoration: const InputDecoration(labelText: 'ميزانية الحملة'), keyboardType: TextInputType.number),
          const Text('التوقيت بتوقيت العراق'),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(onPressed: () => _pickDate(start: true), child: Text('البداية ${_start.toString().substring(0, 16)}')),
              OutlinedButton(onPressed: () => _pickDate(start: false), child: Text('النهاية ${_end.toString().substring(0, 16)}')),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('كل مناطق الخدمة'),
            value: _allAreas,
            onChanged: (value) => setState(() => _allAreas = value),
          ),
          if (!_allAreas)
            Wrap(
              spacing: 8,
              children: [
                for (final area in _areas)
                  FilterChip(
                    label: Text(area.name),
                    selected: _selectedAreas.contains(area.id),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _selectedAreas.add(area.id);
                      } else {
                        _selectedAreas.remove(area.id);
                      }
                    }),
                  ),
              ],
            ),
          DropdownButtonFormField<String>(
            initialValue: _scope,
            decoration: const InputDecoration(labelText: 'نوع المشوار'),
            items: const [
              DropdownMenuItem(value: 'local', child: Text('داخل المنطقة')),
              DropdownMenuItem(value: 'cross_area', child: Text('بين المناطق')),
              DropdownMenuItem(value: 'both', child: Text('الاثنان')),
            ],
            onChanged: (value) => setState(() => _scope = value ?? 'local'),
          ),
          DropdownButtonFormField<String>(
            initialValue: _audience,
            decoration: const InputDecoration(labelText: 'الزبائن'),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('كل الزبائن')),
              DropdownMenuItem(value: 'new', child: Text('الزبائن الجدد')),
              DropdownMenuItem(value: 'existing', child: Text('الزبائن الحاليون')),
            ],
            onChanged: (value) => setState(() => _audience = value ?? 'all'),
          ),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'الحالة'),
            items: const [
              DropdownMenuItem(value: 'draft', child: Text('مسودة')),
              DropdownMenuItem(value: 'scheduled', child: Text('مجدولة')),
              DropdownMenuItem(value: 'active', child: Text('نشطة')),
              DropdownMenuItem(value: 'paused', child: Text('متوقفة مؤقتاً')),
              DropdownMenuItem(value: 'stopped', child: Text('متوقفة')),
            ],
            onChanged: (value) => setState(() => _status = value ?? 'draft'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('إشعار الزبائن'),
            value: _notify,
            onChanged: (value) => setState(() => _notify = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('السماح بجمع الخصومات'),
            subtitle: const Text('مغلق. لا يجمع العرض مع الإحالة أو المشوار المجاني.'),
            value: _allowStacking,
            onChanged: (value) => setState(() => _allowStacking = value),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _saving ? null : () => _save(),
            child: Text(_saving ? '...' : 'حفظ الحملة'),
          ),
          const Divider(height: 28),
          for (final doc in _campaigns)
            ListTile(
              title: Text('${doc.data()['name'] ?? doc.id} · ${doc.data()['status'] ?? ''}'),
              subtitle: Text(
                'متبقي ${(doc.data()['rideLimit'] as num? ?? 0) - (doc.data()['reservedRides'] as num? ?? 0) - (doc.data()['completedRides'] as num? ?? 0)} مشوار',
              ),
              trailing: Wrap(
                spacing: 4,
                children: [
                  TextButton(onPressed: () => _setStatus(doc.id, 'paused'), child: const Text('إيقاف')),
                  TextButton(onPressed: () => _setStatus(doc.id, 'active'), child: const Text('استئناف')),
                  TextButton(onPressed: () => _setStatus(doc.id, 'stopped'), child: const Text('إنهاء')),
                ],
              ),
            ),
          const Divider(),
          TextField(
            controller: _search,
            decoration: const InputDecoration(labelText: 'بحث برقم المشوار أو الزبون'),
            onChanged: (_) => setState(() {}),
          ),
          DropdownButtonFormField<String>(
            initialValue: _campaignFilter,
            decoration: const InputDecoration(labelText: 'الحملة'),
            items: [
              const DropdownMenuItem(value: '', child: Text('كل الحملات')),
              for (final doc in _campaigns)
                DropdownMenuItem(value: doc.id, child: Text('${doc.data()['name'] ?? doc.id}')),
            ],
            onChanged: (value) => setState(() => _campaignFilter = value ?? ''),
          ),
          DropdownButtonFormField<String>(
            initialValue: _areaFilter,
            decoration: const InputDecoration(labelText: 'المنطقة'),
            items: [
              const DropdownMenuItem(value: '', child: Text('كل المناطق')),
              for (final area in _areas)
                DropdownMenuItem(value: area.id, child: Text(area.name)),
            ],
            onChanged: (value) => setState(() => _areaFilter = value ?? ''),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(onPressed: () => _export(false), child: const Text('CSV')),
              OutlinedButton(onPressed: () => _export(true), child: const Text('Excel')),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 36,
              dataRowMinHeight: 32,
              dataRowMaxHeight: 40,
              columns: const [
                DataColumn(label: Text('المشوار')),
                DataColumn(label: Text('الزبون')),
                DataColumn(label: Text('الكابتن')),
                DataColumn(label: Text('المنطقة')),
                DataColumn(label: Text('الحملة')),
                DataColumn(label: Text('الأجرة')),
                DataColumn(label: Text('الخصم')),
                DataColumn(label: Text('الدفع')),
                DataColumn(label: Text('التعويض')),
                DataColumn(label: Text('العمولة')),
                DataColumn(label: Text('الحالة')),
              ],
              rows: [
                for (final ride in _visibleRides)
                  DataRow(cells: [
                    DataCell(Text(ride.id)),
                    DataCell(Text('${ride.data()['customerId'] ?? ''}')),
                    DataCell(Text('${ride.data()['driverId'] ?? ''}')),
                    DataCell(Text('${ride.data()['pickupAreaId'] ?? ''}')),
                    DataCell(Text('${ride.data()['campaignName'] ?? ''}')),
                    DataCell(Text('${ride.data()['originalFareIqd'] ?? ''}')),
                    DataCell(Text('${ride.data()['discountIqd'] ?? ''}')),
                    DataCell(Text('${ride.data()['customerPaysIqd'] ?? ''}')),
                    DataCell(Text('${ride.data()['discountIqd'] ?? ''}')),
                    DataCell(Text('${ride.data()['commissionIqd'] ?? ''}')),
                    DataCell(Text('${ride.data()['status'] ?? ''}')),
                  ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AreaOption {
  const _AreaOption(this.id, this.name);
  final String id;
  final String name;
}

