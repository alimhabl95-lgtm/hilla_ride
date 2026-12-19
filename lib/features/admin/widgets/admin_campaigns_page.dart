import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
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
  final _functions = FirebaseFunctions.instance;
  final _name = TextEditingController();
  final _descriptionAr = TextEditingController();
  final _descriptionEn = TextEditingController();
  final _imageUrl = TextEditingController();
  final _maxDiscount = TextEditingController();
  final _minFare = TextEditingController();
  final _maxFare = TextEditingController();
  final _percent = TextEditingController();
  final _rideLimit = TextEditingController();
  final _perCustomer = TextEditingController();
  final _budget = TextEditingController();
  final _requiredPaid = TextEditingController();
  final _maxPaid = TextEditingController();
  final _qualificationDays = TextEditingController();
  final _search = TextEditingController();

  var _loading = true;
  var _saving = false;
  var _enabled = false;
  var _allAreas = false;
  var _allowStacking = false;
  var _discountType = 'fixed';
  var _scope = 'both';
  var _audience = 'all';
  var _status = 'draft';
  DateTime? _start;
  DateTime? _end;
  DateTime? _qualificationStart;
  DateTime? _qualificationEnd;
  List<_AreaOption> _areas = const [];
  final _selectedAreas = <String>{};
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _campaigns = const [];
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _rides = const [];
  Map<String, Map<String, dynamic>> _stats = {};
  String? _editingId;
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
    _minFare.dispose();
    _maxFare.dispose();
    _percent.dispose();
    _rideLimit.dispose();
    _perCustomer.dispose();
    _budget.dispose();
    _requiredPaid.dispose();
    _maxPaid.dispose();
    _qualificationDays.dispose();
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
        final text = '$error';
        if (!(text.contains('permission-denied') ||
            text.contains('PERMISSION_DENIED'))) {
          rethrow;
        }
      }
      Map<String, Map<String, dynamic>> stats = {};
      try {
        final result = await _functions.httpsCallable('getPromotionalCampaignStats').call();
        final rows = (result.data is Map ? result.data['campaigns'] : null);
        if (rows is List) {
          for (final row in rows) {
            if (row is Map && row['id'] != null) {
              stats['${row['id']}'] = Map<String, dynamic>.from(row);
            }
          }
        }
      } catch (_) {}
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
        _stats = stats;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final text = '$error';
      final denied = text.contains('permission-denied') ||
          text.contains('PERMISSION_DENIED');
      setState(() {
        _loading = false;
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

  DateTime _utcToIraq(DateTime value) {
    return value.toUtc().add(const Duration(hours: 3));
  }

  Future<void> _pickDate({
    required DateTime? current,
    required ValueChanged<DateTime> onPicked,
  }) async {
    final seed = current ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: seed,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(seed),
    );
    if (!mounted) return;
    onPicked(DateTime(
      date.year,
      date.month,
      date.day,
      time?.hour ?? seed.hour,
      time?.minute ?? seed.minute,
    ));
  }

  void _resetForm() {
    _editingId = null;
    _name.clear();
    _descriptionAr.clear();
    _descriptionEn.clear();
    _imageUrl.clear();
    _maxDiscount.clear();
    _minFare.clear();
    _maxFare.clear();
    _percent.clear();
    _rideLimit.clear();
    _perCustomer.clear();
    _budget.clear();
    _requiredPaid.clear();
    _maxPaid.clear();
    _qualificationDays.clear();
    _allAreas = false;
    _allowStacking = false;
    _discountType = 'fixed';
    _scope = 'both';
    _audience = 'all';
    _status = 'draft';
    _start = null;
    _end = null;
    _qualificationStart = null;
    _qualificationEnd = null;
    _selectedAreas.clear();
  }

  void _edit(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    setState(() {
      _editingId = doc.id;
      _name.text = '${data['name'] ?? ''}';
      _descriptionAr.text = '${data['descriptionAr'] ?? ''}';
      _descriptionEn.text = '${data['descriptionEn'] ?? ''}';
      _imageUrl.text = '${data['imageUrl'] ?? ''}';
      _maxDiscount.text = '${data['maxDiscountIqd'] ?? ''}';
      _minFare.text = '${data['minEligibleFareIqd'] ?? ''}';
      _maxFare.text = '${data['maxEligibleFareIqd'] ?? ''}';
      _percent.text = '${data['percent'] ?? ''}';
      _rideLimit.text = '${data['rideLimit'] ?? ''}';
      _perCustomer.text = '${data['maxRidesPerCustomer'] ?? ''}';
      _budget.text = '${data['budgetIqd'] ?? ''}';
      _requiredPaid.text = '${data['requiredCompletedPaidRides'] ?? ''}';
      _maxPaid.text = '${data['maxCompletedPaidRides'] ?? ''}';
      _qualificationDays.text = '${data['qualificationPeriodDays'] ?? ''}';
      _discountType = '${data['discountType'] ?? 'fixed'}';
      _scope = '${data['scope'] ?? 'both'}';
      _audience = '${data['audience'] ?? 'all'}';
      _status = '${data['status'] ?? 'draft'}';
      _allAreas = data['allAreas'] == true;
      _allowStacking = data['allowStacking'] == true;
      _selectedAreas
        ..clear()
        ..addAll([
          for (final id in (data['areaIds'] as List? ?? const [])) '$id',
        ]);
      _start = data['startAt'] is Timestamp
          ? _utcToIraq((data['startAt'] as Timestamp).toDate())
          : null;
      _end = data['endAt'] is Timestamp
          ? _utcToIraq((data['endAt'] as Timestamp).toDate())
          : null;
      _qualificationStart = data['qualificationStartAt'] is Timestamp
          ? _utcToIraq((data['qualificationStartAt'] as Timestamp).toDate())
          : null;
      _qualificationEnd = data['qualificationEndAt'] is Timestamp
          ? _utcToIraq((data['qualificationEndAt'] as Timestamp).toDate())
          : null;
    });
  }

  Future<void> _save() async {
    final discount = int.tryParse(_maxDiscount.text.trim()) ?? 0;
    final rides = int.tryParse(_rideLimit.text.trim()) ?? 0;
    final budget = int.tryParse(_budget.text.trim()) ?? 0;
    if (_name.text.trim().isEmpty || rides <= 0 || budget <= 0) {
      setState(() => _error = 'أكمل الاسم وعدد المشاوير والميزانية.');
      return;
    }
    if (_discountType != 'percent' && discount <= 0) {
      setState(() => _error = 'أدخل أقصى خصم للمشوار.');
      return;
    }
    if (_start == null || _end == null) {
      setState(() => _error = 'حدد تاريخ البداية والنهاية.');
      return;
    }
    if (!_allAreas && _selectedAreas.isEmpty) {
      setState(() => _error = 'اختر منطقة واحدة على الأقل أو كل المناطق.');
      return;
    }
    setState(() => _saving = true);
    try {
      await _functions.httpsCallable('savePromotionalCampaign').call({
        if (_editingId != null) 'id': _editingId,
        'name': _name.text.trim(),
        'descriptionAr': _descriptionAr.text.trim(),
        'descriptionEn': _descriptionEn.text.trim(),
        'imageUrl': _imageUrl.text.trim(),
        'discountType': _discountType,
        'percent': int.tryParse(_percent.text.trim()) ?? 0,
        'maxDiscountIqd': discount,
        'minEligibleFareIqd': int.tryParse(_minFare.text.trim()) ?? 0,
        'maxEligibleFareIqd': int.tryParse(_maxFare.text.trim()) ?? 0,
        'rideLimit': rides,
        'maxRidesPerCustomer': int.tryParse(_perCustomer.text.trim()) ?? 0,
        'budgetIqd': budget,
        'requiredCompletedPaidRides': int.tryParse(_requiredPaid.text.trim()) ?? 0,
        'maxCompletedPaidRides': int.tryParse(_maxPaid.text.trim()) ?? 0,
        'qualificationPeriodDays': int.tryParse(_qualificationDays.text.trim()) ?? 0,
        'allAreas': _allAreas,
        'areaIds': _selectedAreas.toList(),
        'scope': _scope,
        'audience': _audience,
        'status': _editingId == null ? _status : 'draft',
        'notifyCustomers': false,
        'allowStacking': _allowStacking,
        'startAtMs': _iraqToUtc(_start!).millisecondsSinceEpoch,
        'endAtMs': _iraqToUtc(_end!).millisecondsSinceEpoch,
        if (_qualificationStart != null)
          'qualificationStartAtMs':
              _iraqToUtc(_qualificationStart!).millisecondsSinceEpoch,
        if (_qualificationEnd != null)
          'qualificationEndAtMs':
              _iraqToUtc(_qualificationEnd!).millisecondsSinceEpoch,
      });
      _resetForm();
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
    await _functions.httpsCallable('setPromotionalCampaignsEnabled').call({
      'enabled': value,
    });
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
    await _functions.httpsCallable('setPromotionalCampaignStatus').call({
      'id': id,
      'status': status,
    });
    await _load();
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> get _visibleRides {
    final query = _search.text.trim();
    return [
      for (final ride in _rides)
        if ((_areaFilter.isEmpty || ride.data()['pickupAreaId'] == _areaFilter) &&
            (_campaignFilter.isEmpty || ride.data()['campaignId'] == _campaignFilter) &&
            (query.isEmpty ||
                ride.id.contains(query) ||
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

  int _num(Map<String, dynamic> data, String key) =>
      (data[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('promotionalCampaigns')
            .limit(40)
            .snapshots(),
        builder: (context, snapshot) {
          final live = snapshot.data?.docs ?? _campaigns;
          final reservedBudget = live.fold<int>(
            0,
            (total, doc) => total + _num(doc.data(), 'reservedBudgetIqd'),
          );
          final spent = live.fold<int>(
            0,
            (total, doc) => total + _num(doc.data(), 'spentBudgetIqd'),
          );
          final budget = live.fold<int>(
            0,
            (total, doc) => total + _num(doc.data(), 'budgetIqd'),
          );
          final remaining = (budget - reservedBudget - spent).clamp(0, budget);
          return ListView(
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
                    Text(
                      _editingId == null ? 'حملة جديدة' : 'تعديل الحملة',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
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
                      TextField(
                        controller: _minFare,
                        keyboardType: TextInputType.number,
                        decoration: AdminChrome.field('أدنى أجرة مؤهلة'),
                      ),
                      TextField(
                        controller: _maxFare,
                        keyboardType: TextInputType.number,
                        decoration: AdminChrome.field('أقصى أجرة مؤهلة'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _twoCol(
                      DropdownButtonFormField<String>(
                        key: ValueKey('discount-$_discountType-$_editingId'),
                        initialValue: _discountType,
                        decoration: AdminChrome.field('نوع الخصم'),
                        items: const [
                          DropdownMenuItem(value: 'fixed', child: Text('مبلغ ثابت')),
                          DropdownMenuItem(value: 'percent', child: Text('نسبة بحد أعلى')),
                          DropdownMenuItem(value: 'free', child: Text('مشوار مجاني حتى مبلغ')),
                        ],
                        onChanged: (value) =>
                            setState(() => _discountType = value ?? 'fixed'),
                      ),
                      TextField(
                        controller: _rideLimit,
                        keyboardType: TextInputType.number,
                        decoration: AdminChrome.field('عدد المشاوير المجانية أو المخفضة'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _twoCol(
                      TextField(
                        controller: _perCustomer,
                        keyboardType: TextInputType.number,
                        decoration: AdminChrome.field('الحد الأقصى لكل زبون'),
                      ),
                      TextField(
                        controller: _budget,
                        keyboardType: TextInputType.number,
                        decoration: AdminChrome.field('ميزانية الحملة'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _twoCol(
                      TextField(
                        controller: _requiredPaid,
                        keyboardType: TextInputType.number,
                        decoration: AdminChrome.field('المشاوير المدفوعة المكتملة المطلوبة'),
                      ),
                      TextField(
                        controller: _maxPaid,
                        keyboardType: TextInputType.number,
                        decoration: AdminChrome.field('أقصى مشاوير مدفوعة مكتملة'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _qualificationDays,
                      keyboardType: TextInputType.number,
                      decoration: AdminChrome.field('فترة التأهيل بالأيام'),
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
                          label: _start == null ? 'البداية' : 'البداية ${_fmt(_start!)}',
                          onTap: () => _pickDate(
                            current: _start,
                            onPicked: (value) => setState(() => _start = value),
                          ),
                        ),
                        AdminGuideChip(
                          label: _end == null ? 'النهاية' : 'النهاية ${_fmt(_end!)}',
                          onTap: () => _pickDate(
                            current: _end,
                            onPicked: (value) => setState(() => _end = value),
                          ),
                        ),
                        AdminGuideChip(
                          label: _qualificationStart == null
                              ? 'بداية التأهيل'
                              : 'بداية التأهيل ${_fmt(_qualificationStart!)}',
                          onTap: () => _pickDate(
                            current: _qualificationStart,
                            onPicked: (value) =>
                                setState(() => _qualificationStart = value),
                          ),
                        ),
                        AdminGuideChip(
                          label: _qualificationEnd == null
                              ? 'نهاية التأهيل'
                              : 'نهاية التأهيل ${_fmt(_qualificationEnd!)}',
                          onTap: () => _pickDate(
                            current: _qualificationEnd,
                            onPicked: (value) =>
                                setState(() => _qualificationEnd = value),
                          ),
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
                        final liveAreas = catalog.activeSubsForDistrict(null);
                        final areas = liveAreas.isNotEmpty
                            ? [
                                for (final area in liveAreas)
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
                        key: ValueKey('scope-$_scope-$_editingId'),
                        initialValue: _scope,
                        decoration: AdminChrome.field('نوع المشوار'),
                        items: const [
                          DropdownMenuItem(value: 'local', child: Text('داخل المنطقة')),
                          DropdownMenuItem(value: 'cross_area', child: Text('بين المناطق')),
                          DropdownMenuItem(value: 'both', child: Text('الاثنان')),
                        ],
                        onChanged: (value) => setState(() => _scope = value ?? 'both'),
                      ),
                      DropdownButtonFormField<String>(
                        key: ValueKey('audience-$_audience-$_editingId'),
                        initialValue: _audience,
                        decoration: AdminChrome.field('معايير أهلية الزبون'),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('كل الزبائن')),
                          DropdownMenuItem(value: 'new', child: Text('الزبائن الجدد')),
                          DropdownMenuItem(value: 'existing', child: Text('الزبائن الحاليون')),
                        ],
                        onChanged: (value) =>
                            setState(() => _audience = value ?? 'all'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey('status-$_status-$_editingId'),
                      initialValue: _status,
                      decoration: AdminChrome.field('الحالة عند الإنشاء'),
                      items: const [
                        DropdownMenuItem(value: 'draft', child: Text('مسودة')),
                        DropdownMenuItem(value: 'scheduled', child: Text('مجدولة')),
                      ],
                      onChanged: _editingId == null
                          ? (value) => setState(() => _status = value ?? 'draft')
                          : null,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('السماح بجمع الخصومات'),
                      subtitle: const Text(
                        'مغلق ما لم يفعّله المشرف. التطبيقات المنشورة لا تجمع العرض مع الإحالة أو المشوار المجاني.',
                      ),
                      value: _allowStacking,
                      onChanged: (value) => setState(() => _allowStacking = value),
                    ),
                    const Text(
                      'إشعار الزبائن يبقى مغلقاً حتى الموافقة.',
                      style: TextStyle(fontSize: 13, color: AdminChrome.muted),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          child: Text(_saving
                              ? '...'
                              : (_editingId == null ? 'حفظ الحملة' : 'حفظ التعديل')),
                        ),
                        if (_editingId != null)
                          OutlinedButton(
                            onPressed: () => setState(_resetForm),
                            child: const Text('إلغاء التعديل'),
                          ),
                      ],
                    ),
                    for (final doc in live)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Container(
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: AdminChrome.cardBorder),
                            ),
                          ),
                          padding: const EdgeInsets.only(top: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${doc.data()['name'] ?? doc.id} · ${doc.data()['status'] ?? ''}',
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  AdminGuideChip(
                                    label:
                                        'مؤهلون ${_stats[doc.id]?['eligibleCustomers'] ?? doc.data()['eligibleCustomers'] ?? 0}',
                                  ),
                                  AdminGuideChip(
                                    label:
                                        'محجوز ${_num(doc.data(), 'reservedRides')}',
                                  ),
                                  AdminGuideChip(
                                    label:
                                        'مكتمل ${_num(doc.data(), 'completedRides')}',
                                  ),
                                  AdminGuideChip(
                                    label:
                                        'متبقي ${(_num(doc.data(), 'rideLimit') - _num(doc.data(), 'reservedRides') - _num(doc.data(), 'completedRides')).clamp(0, _num(doc.data(), 'rideLimit'))}',
                                  ),
                                  AdminGuideChip(
                                    label:
                                        'مصروف ${_num(doc.data(), 'spentBudgetIqd')}',
                                  ),
                                  AdminGuideChip(
                                    label:
                                        'ميزانية متبقية ${(_num(doc.data(), 'budgetIqd') - _num(doc.data(), 'reservedBudgetIqd') - _num(doc.data(), 'spentBudgetIqd')).clamp(0, _num(doc.data(), 'budgetIqd'))}',
                                  ),
                                ],
                              ),
                              Wrap(
                                children: [
                                  TextButton(
                                    onPressed: () => _edit(doc),
                                    child: const Text(
                                      'تعديل',
                                      style: TextStyle(
                                        color: AdminChrome.teal,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => _setStatus(doc.id, 'scheduled'),
                                    child: const Text(
                                      'جدولة',
                                      style: TextStyle(
                                        color: AdminChrome.teal,
                                        fontWeight: FontWeight.w700,
                                      ),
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
                        for (final doc in live)
                          DropdownMenuItem(
                            value: doc.id,
                            child: Text('${doc.data()['name'] ?? doc.id}'),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _campaignFilter = value ?? ''),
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
          );
        },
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
