import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/web_download.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';

/// Independent promotional campaigns. Nothing here changes a fare until the
/// master switch is on and the backend that reads it has been deployed.
class AdminCampaignsPage extends StatefulWidget {
  const AdminCampaignsPage({super.key});

  @override
  State<AdminCampaignsPage> createState() => _AdminCampaignsPageState();
}

class _AdminCampaignsPageState extends State<AdminCampaignsPage> {
  final _name = TextEditingController(text: 'مشوارك علينا');
  final _descriptionAr = TextEditingController(
    text: 'مشوار مجاني داخل المناطق المختارة حتى 2000 دينار',
  );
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
  var _discountType = 'free';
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
      final areas = await db.collection('serviceSubDistricts').get();
      final campaigns = await db.collection('promotionalCampaigns').limit(40).get();
      var rides = const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
      try {
        rides = (await db.collection('promotionalReservations').limit(40).get()).docs;
      } catch (error) {
        // Reservations are admin-only. Keep the editor usable if this read is denied.
        final text = '$error';
        if (!(text.contains('permission-denied') ||
            text.contains('PERMISSION_DENIED'))) {
          rethrow;
        }
      }
      if (!mounted) return;
      setState(() {
        _enabled = master.data()?['enabled'] == true;
        _areas = [
          for (final doc in areas.docs)
            if (doc.data()['status'] == 'active')
              _AreaOption(
                doc.id,
                (doc.data()['nameAr'] ?? doc.data()['name'] ?? doc.id).toString(),
              ),
        ];
        _campaigns = campaigns.docs;
        _rides = rides;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final text = '$error';
      final denied = text.contains('permission-denied') ||
          text.contains('PERMISSION_DENIED');
      setState(() {
        _loading = false;
        // Do not weaken rules: a manager/pricing|appSettings|overview role is required.
        _error = denied
            ? 'رفض الوصول إلى الحملات. يلزم حساب مشرف بصلاحية التسعير أو الإعدادات أو النظرة العامة، وأن تكون قواعد Firestore للحملات منشورة. لم يتم تخفيف القواعد.'
            : text;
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
        'status': id == null && _status == 'active' ? 'draft' : _status,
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
    if (value) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تفعيل الحملات؟'),
          content: const Text(
            'يبقى هذا المفتاح مغلقاً حتى الموافقة. التفعيل يغيّر أجور المشاوير الجديدة فقط بعد نشر الدوال، ولا يُفعّل تلقائياً.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تفعيل بعد الموافقة'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await FirebaseFirestore.instance.collection('config').doc('promotionalCampaigns').set({
      'enabled': value,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    setState(() => _enabled = value);
  }

  Future<void> _setStatus(String id, String status) async {
    if (status == 'active') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تشغيل الحملة؟'),
          content: const Text(
            'لا تشغّل الحملة قبل الموافقة. الزبون يدفع المتبقي، والشركة تغطي الخصم حتى الحد، والسائق يستلم الأجرة كاملة.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تشغيل بعد الموافقة'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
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
    final remaining = (budget - reservedBudget - spent).clamp(0, budget);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
        children: [
          const Text(
            'العروض والحملات الترويجية',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Color(0xFF101828),
            ),
          ),
          const SizedBox(height: 12),
          AdminSurfaceCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'تفعيل العروض',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'مغلق افتراضياً. لا يغيّر أجرة منشورة قبل النشر والموافقة.',
                    style: TextStyle(fontSize: 13, color: AdminChrome.muted),
                  ),
                  value: _enabled,
                  activeThumbColor: AdminChrome.success,
                  onChanged: _setEnabled,
                ),
                const SizedBox(height: 8),
                const AdminGuideNote(
                  tone: AdminGuideNoteTone.warn,
                  text:
                      'لا تشغّل الحملة ولا المفتاح الرئيسي قبل الموافقة. الزبون يدفع المتبقي، والشركة تغطي الخصم حتى الحد، والسائق يستلم الأجرة كاملة.',
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                ],
                if (_loading) const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AdminGuideChip(label: 'الميزانية: $budget'),
                    AdminGuideChip(label: 'المحجوز: $reservedBudget'),
                    AdminGuideChip(label: 'المصروف: $spent'),
                    AdminGuideChip(label: 'المتبقي: $remaining'),
                  ],
                ),
                const SizedBox(height: 12),
                _twoCol(
                  TextField(
                    controller: _name,
                    decoration: AdminChrome.field('اسم الحملة'),
                  ),
                  TextField(
                    controller: _maxDiscount,
                    keyboardType: TextInputType.number,
                    decoration: AdminChrome.field('أقصى خصم للمشوار'),
                  ),
                ),
                const SizedBox(height: 10),
                _twoCol(
                  DropdownButtonFormField<String>(
                    initialValue: _discountType,
                    decoration: AdminChrome.field('نوع الخصم'),
                    items: const [
                      DropdownMenuItem(value: 'fixed', child: Text('مبلغ ثابت')),
                      DropdownMenuItem(value: 'percent', child: Text('نسبة بحد أعلى')),
                      DropdownMenuItem(value: 'free', child: Text('مشوار مجاني حتى مبلغ')),
                    ],
                    onChanged: (value) => setState(() => _discountType = value ?? 'fixed'),
                  ),
                  TextField(
                    controller: _rideLimit,
                    keyboardType: TextInputType.number,
                    decoration: AdminChrome.field('عدد المشاوير'),
                  ),
                ),
                const SizedBox(height: 10),
                _twoCol(
                  TextField(
                    controller: _perCustomer,
                    keyboardType: TextInputType.number,
                    decoration: AdminChrome.field('الحد لكل زبون'),
                  ),
                  TextField(
                    controller: _budget,
                    keyboardType: TextInputType.number,
                    decoration: AdminChrome.field('ميزانية الحملة'),
                  ),
                ),
                if (_discountType == 'percent') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _percent,
                    keyboardType: TextInputType.number,
                    decoration: AdminChrome.field('النسبة'),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _descriptionAr,
                  decoration: AdminChrome.field('الوصف بالعربية'),
                ),
                const SizedBox(height: 8),
                const Text(
                  'التوقيت بتوقيت العراق',
                  style: TextStyle(fontSize: 14, color: Color(0xFF344054)),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AdminGuideChip(
                      label: 'البداية ${_fmt(_start)}',
                      onTap: () => _pickDate(start: true),
                    ),
                    AdminGuideChip(
                      label: 'النهاية ${_fmt(_end)}',
                      onTap: () => _pickDate(start: false),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'كل مناطق الخدمة النشطة',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  value: _allAreas,
                  activeThumbColor: AdminChrome.success,
                  onChanged: (value) => setState(() => _allAreas = value),
                ),
                ListenableBuilder(
                  listenable: ServiceAreaCatalog.instance,
                  builder: (context, _) {
                    final catalog = ServiceAreaCatalog.instance;
                    final live = catalog.activeSubsForDistrict(null);
                    final areas = live.isNotEmpty
                        ? [
                            for (final area in live)
                              _AreaOption(area.id, area.nameAr),
                          ]
                        : _areas;
                    if (areas.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'لا توجد مناطق خدمة نشطة في إعدادات مناطق الخدمة.',
                          style: TextStyle(color: AdminChrome.muted, fontSize: 13),
                        ),
                      );
                    }
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final area in areas)
                          AdminGuideChip(
                            label: area.name,
                            selected:
                                _allAreas || _selectedAreas.contains(area.id),
                            onTap: _allAreas
                                ? null
                                : () => setState(() {
                                      if (_selectedAreas.contains(area.id)) {
                                        _selectedAreas.remove(area.id);
                                      } else {
                                        _selectedAreas.add(area.id);
                                      }
                                    }),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                _twoCol(
                  DropdownButtonFormField<String>(
                    initialValue: _scope,
                    decoration: AdminChrome.field('نوع المشوار'),
                    items: const [
                      DropdownMenuItem(value: 'local', child: Text('داخل المنطقة')),
                      DropdownMenuItem(value: 'cross_area', child: Text('بين المناطق')),
                      DropdownMenuItem(value: 'both', child: Text('الاثنان')),
                    ],
                    onChanged: (value) => setState(() => _scope = value ?? 'local'),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: _audience,
                    decoration: AdminChrome.field('الزبائن'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('كل الزبائن')),
                      DropdownMenuItem(value: 'new', child: Text('الزبائن الجدد')),
                      DropdownMenuItem(value: 'existing', child: Text('الزبائن الحاليون')),
                    ],
                    onChanged: (value) => setState(() => _audience = value ?? 'all'),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _status,
                  decoration: AdminChrome.field('الحالة'),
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
                  title: const Text(
                    'إشعار الزبائن',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  value: _notify,
                  activeThumbColor: AdminChrome.success,
                  onChanged: (value) => setState(() => _notify = value),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _saving ? null : () => _save(),
                    child: Text(_saving ? '...' : 'حفظ الحملة'),
                  ),
                ),
                for (final doc in _campaigns)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      decoration: const BoxDecoration(
                        border: Border(top: BorderSide(color: AdminChrome.cardBorder)),
                      ),
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${doc.data()['name'] ?? doc.id} · ${doc.data()['status'] ?? ''}',
                                ),
                                Text(
                                  'متبقي ${(doc.data()['rideLimit'] as num? ?? 0) - (doc.data()['reservedRides'] as num? ?? 0) - (doc.data()['completedRides'] as num? ?? 0)} مشوار',
                                  style: const TextStyle(
                                    color: AdminChrome.muted,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _setStatus(doc.id, 'paused'),
                            child: const Text(
                              'إيقاف',
                              style: TextStyle(
                                color: AdminChrome.teal,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _setStatus(doc.id, 'active'),
                            child: const Text(
                              'استئناف',
                              style: TextStyle(
                                color: AdminChrome.teal,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _setStatus(doc.id, 'stopped'),
                            child: const Text(
                              'إنهاء',
                              style: TextStyle(
                                color: AdminChrome.teal,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AdminSurfaceCard(
            title: 'سجلات المشاوير والحقول الإضافية',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _descriptionEn,
                  decoration: AdminChrome.field('English description'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _imageUrl,
                  decoration: AdminChrome.field('رابط الصورة'),
                  onChanged: (_) => setState(() {}),
                ),
                if (_imageUrl.text.startsWith('https://'))
                  Image.network(
                    _imageUrl.text,
                    height: 80,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('السماح بجمع الخصومات'),
                  subtitle: const Text(
                    'مغلق. لا يجمع العرض مع الإحالة أو المشوار المجاني.',
                  ),
                  value: _allowStacking,
                  onChanged: (value) => setState(() => _allowStacking = value),
                ),
                TextField(
                  controller: _search,
                  decoration: AdminChrome.field('بحث برقم المشوار أو الزبون'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _campaignFilter,
                  decoration: AdminChrome.field('الحملة'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('كل الحملات')),
                    for (final doc in _campaigns)
                      DropdownMenuItem(
                        value: doc.id,
                        child: Text('${doc.data()['name'] ?? doc.id}'),
                      ),
                  ],
                  onChanged: (value) => setState(() => _campaignFilter = value ?? ''),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _areaFilter,
                  decoration: AdminChrome.field('المنطقة'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('كل المناطق')),
                    for (final area in _areas)
                      DropdownMenuItem(value: area.id, child: Text(area.name)),
                  ],
                  onChanged: (value) => setState(() => _areaFilter = value ?? ''),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => _export(false),
                      child: const Text('CSV'),
                    ),
                    OutlinedButton(
                      onPressed: () => _export(true),
                      child: const Text('Excel'),
                    ),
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

String _fmt(DateTime value) {
  final y = value.year.toString().padLeft(4, '0');
  final m = value.month.toString().padLeft(2, '0');
  final d = value.day.toString().padLeft(2, '0');
  final h = value.hour.toString().padLeft(2, '0');
  final min = value.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $h:$min';
}

Widget _twoCol(Widget a, Widget b) {
  return LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 640) {
        return Column(
          children: [a, const SizedBox(height: 10), b],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: a),
          const SizedBox(width: 16),
          Expanded(child: b),
        ],
      );
    },
  );
}
