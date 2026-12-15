import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/home_banner_config.dart';
import 'package:hilla_ride/core/models/promo_models.dart';
import 'package:hilla_ride/core/models/promotion_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/promotion_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

/// One page for customer and driver home messages and automatic rewards.
class AdminSimpleRewardsPage extends StatefulWidget {
  const AdminSimpleRewardsPage({super.key});

  @override
  State<AdminSimpleRewardsPage> createState() => _AdminSimpleRewardsPageState();
}

class _AdminSimpleRewardsPageState extends State<AdminSimpleRewardsPage> {
  final _service = PromotionService();
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _image = TextEditingController();
  final _rides = TextEditingController();
  final _freeRides = TextEditingController(text: '1');
  final _cash = TextEditingController();
  final _budget = TextEditingController();
  final _eligibleDrivers = TextEditingController();

  PromotionAudience _audience = PromotionAudience.customer;
  String _provinceId = '';
  String _districtId = '';
  DateTime? _start;
  DateTime? _end;
  Promotion? _editing;
  Announcement? _editingAd;
  var _busy = false;
  var _repeats = true;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _image.dispose();
    _rides.dispose();
    _freeRides.dispose();
    _cash.dispose();
    _budget.dispose();
    _eligibleDrivers.dispose();
    super.dispose();
  }

  void _clearForm() {
    _title.clear();
    _body.clear();
    _image.clear();
    _rides.clear();
    _freeRides.text = '1';
    _cash.clear();
    _budget.clear();
    _eligibleDrivers.clear();
    _provinceId = '';
    _districtId = '';
    _start = null;
    _end = null;
    _editing = null;
    _editingAd = null;
    _repeats = true;
    _error = null;
  }

  void _editPromotion(Promotion promo) {
    setState(() {
      _editing = promo;
      _editingAd = null;
      _audience = promo.type.audience;
      _title.text = promo.titleAr.isNotEmpty ? promo.titleAr : promo.titleEn;
      _body.text = promo.homeAd.bodyAr.isNotEmpty ? promo.homeAd.bodyAr : promo.homeAd.bodyEn;
      _image.text = promo.homeAd.imageUrl;
      _rides.text = '${promo.config['ridesRequired'] ?? ''}';
      _freeRides.text = '${promo.config['freeRides'] ?? 1}';
      _cash.text = '${promo.config['amountIqd'] ?? ''}';
      _budget.text = promo.budgetIqd == null ? '' : '${promo.budgetIqd}';
      _eligibleDrivers.text = promo.eligibility.eligibleUserIds.join(', ');
      _repeats = promo.config['repeats'] != false;
      _districtId = promo.eligibility.districtIds.isEmpty ? '' : promo.eligibility.districtIds.first;
      _start = promo.startAt;
      _end = promo.endAt;
      _error = null;
    });
  }

  void _editAnnouncement(Announcement ad, PromotionAudience audience) {
    setState(() {
      _editingAd = ad;
      _editing = null;
      _audience = audience;
      _title.text = ad.localizedTitle(true);
      _body.text = ad.localizedBody(true);
      _image.text = ad.imageUrl ?? '';
      _rides.clear();
      _cash.clear();
      _budget.clear();
      _error = null;
    });
  }

  Future<void> _pickImage() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 80,
    );
    if (file == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await file.readAsBytes();
      final ref = FirebaseStorage.instance.ref(
        'home_banners/${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
      final url = await ref.getDownloadURL();
      if (!mounted) return;
      setState(() => _image.text = url);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyBannerImage(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    final ref = FirebaseFirestore.instance.doc('config/homeBanners');
    final snap = await ref.get();
    final config = HomeBannerConfig.fromMap(snap.data());
    final side = _audience == PromotionAudience.customer ? config.customer : config.driver;
    final next = HomeBannerSide(
      brandAr: side.brandAr,
      brandEn: side.brandEn,
      titleAr: side.titleAr,
      titleEn: side.titleEn,
      bodyAr: side.bodyAr,
      bodyEn: side.bodyEn,
      background: side.background,
      backgroundEnd: side.backgroundEnd,
      accent: side.accent,
      text: side.text,
      imageUrl: trimmed,
    );
    final saved = _audience == PromotionAudience.customer
        ? HomeBannerConfig(customer: next, driver: config.driver)
        : HomeBannerConfig(customer: config.customer, driver: next);
    await ref.set({
      ...saved.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _publish() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      setState(() => _error = isAr ? 'اكتب العنوان والوصف' : 'Enter a title and description');
      return;
    }
    final rides = int.tryParse(_rides.text.trim()) ?? 0;
    final freeRides = int.tryParse(_freeRides.text.trim()) ?? 1;
    final cash = int.tryParse(_cash.text.trim()) ?? 0;
    final budget = int.tryParse(_budget.text.trim());
    final isDriver = _audience == PromotionAudience.driver;
    final automatic = rides > 0 && (isDriver ? cash > 0 : true);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_editingAd != null && !automatic) {
        final admin = context.read<AppState>().adminService;
        if (isDriver) {
          await admin.updateDriverDashboardAnnouncement(
            id: _editingAd!.id,
            title: title,
            body: body,
            isActive: true,
            imageUrl: _image.text.trim(),
            startsAt: _start,
            expiresAt: _end,
            clearStartsAt: _start == null,
            clearExpiresAt: _end == null,
          );
        } else {
          await admin.updateCustomerHomeAnnouncement(
            id: _editingAd!.id,
            title: title,
            body: body,
            isActive: true,
            imageUrl: _image.text.trim(),
            startsAt: _start,
            expiresAt: _end,
            clearStartsAt: _start == null,
            clearExpiresAt: _end == null,
          );
        }
      } else if (!automatic) {
        final admin = context.read<AppState>().adminService;
        if (isDriver) {
          await admin.createDriverDashboardAnnouncement(
            title: title,
            body: body,
            isActive: true,
            imageUrl: _image.text.trim(),
            startsAt: _start,
            expiresAt: _end,
          );
        } else {
          await admin.createCustomerHomeAnnouncement(
            title: title,
            body: body,
            isActive: true,
            imageUrl: _image.text.trim(),
            startsAt: _start,
            expiresAt: _end,
          );
        }
      } else {
        final type = isDriver
            ? PromotionType.rideBonus
            : (cash > 0 ? PromotionType.rideCountCash : PromotionType.freeRideEveryN);
        if (_editing != null && _editing!.type != type) {
          throw StateError(
            isAr
                ? 'لا يمكن تغيير نوع المكافأة. أوقفها وأنشئ واحدة جديدة.'
                : 'Reward type cannot change. Pause it and create a new one.',
          );
        }
        await _service.savePromotion({
          if (_editing != null) 'id': _editing!.id,
          'audience': _audience.name,
          'type': type.value,
          'titleAr': title,
          'titleEn': title,
          'descriptionAr': body,
          'descriptionEn': body,
          'status': 'active',
          if (_start != null) 'startAt': _start!.toIso8601String(),
          if (_end != null) 'endAt': _end!.toIso8601String(),
          'config': {
            'ridesRequired': rides,
            if (!isDriver && cash <= 0) 'freeRides': freeRides < 1 ? 1 : freeRides,
            if (!isDriver && cash <= 0) 'repeats': _repeats,
            if (cash > 0) 'amountIqd': cash,
            if (cash > 0) 'window': 'promotion',
          },
          'eligibility': {
            'districtIds': _districtId.isEmpty ? <String>[] : [_districtId],
            'eligibleUserIds': _audience == PromotionAudience.driver
                ? _eligibleDrivers.text
                    .split(RegExp(r'[\s,]+'))
                    .map((id) => id.trim())
                    .where((id) => id.isNotEmpty)
                    .toList()
                : <String>[],
          },
          'budgetIqd': budget,
          'maxRewardsPerUser': (!isDriver && cash <= 0 && _repeats) ? 100 : 1,
          'notify': true,
          'homeAd': {
            'enabled': true,
            'titleAr': title,
            'titleEn': title,
            'bodyAr': body,
            'bodyEn': body,
            'imageUrl': _image.text.trim(),
          },
        });
      }
      await _applyBannerImage(_image.text);
      if (!mounted) return;
      setState(_clearForm);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'تم النشر' : 'Published')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reviewGrant(String grantId, String action) async {
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('reviewDriverRewardGrant')
          .call({'grantId': grantId, 'action': action});
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setPromoStatus(Promotion promo, PromotionStatus status) async {
    setState(() => _busy = true);
    try {
      await _service.setStatus(promo.id, status);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return ListenableBuilder(
      listenable: ServiceAreaCatalog.instance,
      builder: (context, _) {
        final catalog = ServiceAreaCatalog.instance;
        final provinces = catalog.activeProvinces;
        final districts = catalog.activeDistrictsForProvince(
          _provinceId.isEmpty ? null : _provinceId,
        );

        return ColoredBox(
      color: const Color(0xFFF2F4F7),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            isAr ? 'المكافآت والإعلانات' : 'Rewards and announcements',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            isAr
                ? '١) اختر الجمهور (زبون أو سائق). ٢) اكتب العنوان والنص. ٣) حدّد عدد المشاوير أو مبلغ المكافأة. ٤) ميزانية اختيارية وقائمة أهلية للسائقين إن لزم. ٥) انشر بعد المراجعة. الإحالات والحملات الترويجية من القوائم الجانبية. إيقاف الحملة لا يحذف مكافآت سبق منحها.'
                : '1) Choose audience (customer or driver). 2) Enter title and body. 3) Set rides required or cash reward. 4) Optional budget and eligible driver IDs. 5) Publish after review. Referrals and promotional campaigns are separate sidebar items. Pausing keeps rewards already earned.',
            style: const TextStyle(color: Color(0xFF667085)),
          ),
          const SizedBox(height: 16),
          const _FreeRideCompensationCard(),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<PromotionAudience>(
                    segments: [
                      ButtonSegment(
                        value: PromotionAudience.customer,
                        label: Text(isAr ? 'الزبائن' : 'Customers'),
                      ),
                      ButtonSegment(
                        value: PromotionAudience.driver,
                        label: Text(isAr ? 'السائقون' : 'Drivers'),
                      ),
                    ],
                    selected: {_audience},
                    onSelectionChanged: _editing == null
                        ? (value) => setState(() => _audience = value.first)
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _title,
                    decoration: InputDecoration(labelText: isAr ? 'العنوان' : 'Title'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _body,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(labelText: isAr ? 'الوصف' : 'Description'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _image,
                    decoration: InputDecoration(
                      labelText: isAr ? 'رابط الصورة (اختياري)' : 'Image link (optional)',
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: _busy ? null : _pickImage,
                      child: Text(isAr ? 'رفع صورة' : 'Upload image'),
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: provinces.any((p) => p.id == _provinceId)
                        ? _provinceId
                        : '',
                    decoration: InputDecoration(labelText: isAr ? 'المحافظة' : 'Governorate'),
                    items: [
                      DropdownMenuItem(value: '', child: Text(isAr ? 'كل المحافظات' : 'All governorates')),
                      for (final p in provinces)
                        DropdownMenuItem(
                          value: p.id,
                          child: Text(catalog.localizedProvinceName(p.id, isAr: isAr)),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _provinceId = v ?? '';
                      _districtId = '';
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: districts.any((d) => d.id == _districtId) ? _districtId : '',
                    decoration: InputDecoration(labelText: isAr ? 'المنطقة' : 'Area'),
                    items: [
                      DropdownMenuItem(value: '', child: Text(isAr ? 'كل المناطق' : 'All areas')),
                      for (final d in districts)
                        DropdownMenuItem(
                          value: d.id,
                          child: Text(catalog.localizedDistrictName(d.id, isAr: isAr)),
                        ),
                    ],
                    onChanged: (v) => setState(() => _districtId = v ?? ''),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isAr ? 'مكافأة تلقائية (اختياري)' : 'Automatic reward (optional)',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _rides,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isAr ? 'عدد المشاوير المدفوعة المطلوبة' : 'Paid rides required',
                    ),
                  ),
                  if (_audience == PromotionAudience.customer) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(isAr ? 'تتكرر المكافأة' : 'Repeat the reward'),
                      subtitle: Text(
                        isAr
                            ? 'بعد المشوار المجاني يبدأ العد من جديد'
                            : 'The counter restarts after the free ride',
                      ),
                      value: _repeats,
                      onChanged: (value) => setState(() => _repeats = value),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _freeRides,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: isAr ? 'عدد المشاوير المجانية' : 'Free rides',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _cash,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isAr ? 'مكافأة نقدية (د.ع)' : 'Cash reward (IQD)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _budget,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isAr ? 'ميزانية الحملة (د.ع)' : 'Campaign budget (IQD)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            firstDate: DateTime.now().subtract(const Duration(days: 1)),
                            lastDate: DateTime.now().add(const Duration(days: 3650)),
                            initialDate: _start ?? DateTime.now(),
                          );
                          if (picked != null) setState(() => _start = picked);
                        },
                        child: Text(
                          _start == null
                              ? (isAr ? 'تاريخ البداية' : 'Start date')
                              : '${_start!.year}-${_start!.month}-${_start!.day}',
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 3650)),
                            initialDate: _end ?? DateTime.now().add(const Duration(days: 30)),
                          );
                          if (picked != null) setState(() => _end = picked);
                        },
                        child: Text(
                          _end == null
                              ? (isAr ? 'تاريخ النهاية' : 'End date')
                              : '${_end!.year}-${_end!.month}-${_end!.day}',
                        ),
                      ),
                    ],
                  ),
                  if (_audience == PromotionAudience.driver) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _eligibleDrivers,
                      decoration: InputDecoration(
                        labelText: isAr ? 'السائقون المؤهلون' : 'Eligible drivers',
                        helperText: isAr
                            ? 'فارغ = كل السائقين. المعرّفات مفصولة بفاصلة.'
                            : 'Empty = every driver. Separate ids with commas.',
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _busy ? null : _publish,
                    child: Text(
                      _busy
                          ? (isAr ? 'جارٍ النشر' : 'Publishing')
                          : (isAr ? 'نشر' : 'Publish'),
                    ),
                  ),
                  if (_editing != null || _editingAd != null)
                    TextButton(
                      onPressed: () => setState(_clearForm),
                      child: Text(isAr ? 'إلغاء التعديل' : 'Cancel edit'),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isAr ? 'مكافآت بانتظار الموافقة' : 'Rewards waiting for approval',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('promotionGrants')
                .where('status', isEqualTo: 'pending')
                .limit(40)
                .snapshots(),
            builder: (context, snap) {
              final docs = (snap.data?.docs ?? const [])
                  .where((doc) {
                    final data = doc.data();
                    return data['rewardKind'] == 'wallet_credit' &&
                        data['audience'] == 'driver';
                  })
                  .toList();
              if (docs.isEmpty) {
                return Text(isAr ? 'لا توجد مكافآت معلّقة' : 'No pending rewards');
              }
              return Column(
                children: [
                  for (final doc in docs)
                    Card(
                      child: ListTile(
                        title: Text('${doc.data()['promotionTitleAr'] ?? doc.data()['promotionTitleEn'] ?? ''}'),
                        subtitle: Text(
                          '${doc.data()['userName'] ?? doc.data()['userId'] ?? ''} • ${doc.data()['amountIqd'] ?? 0} ${isAr ? 'د.ع' : 'IQD'}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _reviewGrant(doc.id, 'approve'),
                              child: Text(isAr ? 'موافقة' : 'Approve'),
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _reviewGrant(doc.id, 'reject'),
                              child: Text(isAr ? 'رفض' : 'Reject'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            isAr ? 'المنشور' : 'Published',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          StreamBuilder<List<Promotion>>(
            stream: _service.watchPromotions(PromotionAudience.customer),
            builder: (context, customerSnap) {
              return StreamBuilder<List<Promotion>>(
                stream: _service.watchPromotions(PromotionAudience.driver),
                builder: (context, driverSnap) {
                  final promos = [
                    ...?customerSnap.data,
                    ...?driverSnap.data,
                  ];
                  return Column(
                    children: [
                      for (final promo in promos)
                        Card(
                          child: ListTile(
                            title: Text(promo.titleAr.isNotEmpty ? promo.titleAr : promo.titleEn),
                            subtitle: Text(
                              '${promo.type.audience == PromotionAudience.customer ? (isAr ? 'زبائن' : 'Customers') : (isAr ? 'سائقون' : 'Drivers')} · ${promotionStatusLabel(promo.status, isAr)}',
                            ),
                            trailing: Wrap(
                              spacing: 4,
                              children: [
                                TextButton(
                                  onPressed: _busy ? null : () => _editPromotion(promo),
                                  child: Text(isAr ? 'تعديل' : 'Edit'),
                                ),
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _setPromoStatus(
                                            promo,
                                            promo.status == PromotionStatus.active
                                                ? PromotionStatus.paused
                                                : PromotionStatus.active,
                                          ),
                                  child: Text(
                                    promo.status == PromotionStatus.active
                                        ? (isAr ? 'إيقاف' : 'Pause')
                                        : (isAr ? 'تشغيل' : 'Resume'),
                                  ),
                                ),
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _setPromoStatus(promo, PromotionStatus.deleted),
                                  child: Text(isAr ? 'حذف' : 'Delete'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      _PlainAnnouncements(
                        isAr: isAr,
                        busy: _busy,
                        onEdit: _editAnnouncement,
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
      },
    );
  }
}

class _PlainAnnouncements extends StatelessWidget {
  const _PlainAnnouncements({
    required this.isAr,
    required this.busy,
    required this.onEdit,
  });

  final bool isAr;
  final bool busy;
  final void Function(Announcement ad, PromotionAudience audience) onEdit;

  @override
  Widget build(BuildContext context) {
    final admin = context.read<AppState>().adminService;
    return StreamBuilder<List<Announcement>>(
      stream: admin.watchCustomerHomeAnnouncementsAdmin(),
      builder: (context, customers) {
        return StreamBuilder<List<Announcement>>(
          stream: admin.watchDriverDashboardAnnouncementsAdmin(),
          builder: (context, drivers) {
            final rows = <(Announcement, PromotionAudience)>[
              for (final ad in customers.data ?? const <Announcement>[])
                if ((ad.promotionId ?? '').isEmpty) (ad, PromotionAudience.customer),
              for (final ad in drivers.data ?? const <Announcement>[])
                if ((ad.promotionId ?? '').isEmpty) (ad, PromotionAudience.driver),
            ];
            return Column(
              children: [
                for (final row in rows)
                  Card(
                    child: ListTile(
                      title: Text(row.$1.localizedTitle(isAr)),
                      subtitle: Text(
                        row.$2 == PromotionAudience.customer
                            ? (isAr ? 'إعلان للزبائن' : 'Customer announcement')
                            : (isAr ? 'إعلان للسائقين' : 'Driver announcement'),
                      ),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          TextButton(
                            onPressed: busy ? null : () => onEdit(row.$1, row.$2),
                            child: Text(isAr ? 'تعديل' : 'Edit'),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () async {
                                    if (row.$2 == PromotionAudience.driver) {
                                      await admin.updateDriverDashboardAnnouncement(
                                        id: row.$1.id,
                                        title: row.$1.title,
                                        body: row.$1.body,
                                        isActive: !row.$1.isActive,
                                        imageUrl: row.$1.imageUrl,
                                      );
                                    } else {
                                      await admin.updateCustomerHomeAnnouncement(
                                        id: row.$1.id,
                                        title: row.$1.title,
                                        body: row.$1.body,
                                        isActive: !row.$1.isActive,
                                      );
                                    }
                                  },
                            child: Text(
                              row.$1.isActive
                                  ? (isAr ? 'إيقاف' : 'Pause')
                                  : (isAr ? 'تشغيل' : 'Resume'),
                            ),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () async {
                                    if (row.$2 == PromotionAudience.driver) {
                                      await admin.deleteDriverDashboardAnnouncement(row.$1.id);
                                    } else {
                                      await admin.deleteCustomerHomeAnnouncement(row.$1.id);
                                    }
                                  },
                            child: Text(isAr ? 'حذف' : 'Delete'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _FreeRideCompensationCard extends StatefulWidget {
  const _FreeRideCompensationCard();

  @override
  State<_FreeRideCompensationCard> createState() => _FreeRideCompensationCardState();
}

class _FreeRideCompensationCardState extends State<_FreeRideCompensationCard> {
  final _amount = TextEditingController(text: '0');
  var _loaded = false;
  var _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(LoyaltyConfig current) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final amount = int.tryParse(_amount.text.trim()) ?? 0;
    setState(() => _busy = true);
    try {
      await context.read<AppState>().promoService.saveLoyaltyConfig(
            LoyaltyConfig(
              enabled: current.enabled,
              ridesRequired: current.ridesRequired,
              repeats: current.repeats,
              compensationIqd: amount < 0 ? 0 : amount,
            ),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isAr ? 'تم حفظ تعويض المشوار المجاني' : 'Free-ride compensation saved'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<LoyaltyConfig>(
      stream: context.read<AppState>().promoService.watchLoyaltyConfig(),
      builder: (context, snap) {
        final loyalty = snap.data ?? const LoyaltyConfig();
        if (!_loaded && snap.hasData) {
          _loaded = true;
          _amount.text = '${loyalty.compensationIqd}';
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isAr ? 'تعويض السائق عن المشوار المجاني' : 'Driver compensation for a free ride',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isAr ? 'المبلغ (د.ع)' : 'Amount (IQD)',
                    helperText: isAr
                        ? 'يُضاف إلى الرصيد القابل للسحب بعد إكمال المشوار. 0 = أجر المشوار.'
                        : 'Added to the withdrawable balance after completion. 0 = the quoted fare.',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _busy ? null : () => _save(loyalty),
                  child: Text(isAr ? 'حفظ التعويض' : 'Save compensation'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
