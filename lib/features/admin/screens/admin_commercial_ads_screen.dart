import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/commercial_ad.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:image_picker/image_picker.dart';

class AdminCommercialAdsScreen extends StatelessWidget {
  const AdminCommercialAdsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('commercial_ads')
          .orderBy('updatedAt', descending: true)
          .limit(50)
          .snapshots(),
      builder: (context, snapshot) {
        final ads = [
          for (final doc in snapshot.data?.docs ?? const [])
            CommercialAd.fromMap(doc.id, doc.data()),
        ];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isAr ? 'إدارة الإعلانات التجارية' : 'Commercial advertisements',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _CommercialAdEditor.show(context, null),
                  icon: const Icon(Icons.add),
                  label: Text(isAr ? 'إعلان جديد' : 'New advertisement'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              isAr
                  ? 'الصور والاستهداف والمواعيد تُحدَّث في تطبيق الزبون بدون تحديث من المتجر.'
                  : 'Images, targeting, and schedules reach the customer app without a store update.',
            ),
            const SizedBox(height: 16),
            if (snapshot.connectionState == ConnectionState.waiting && ads.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (ads.isEmpty)
              Text(isAr ? 'لا توجد إعلانات بعد.' : 'No advertisements yet.')
            else
              for (final ad in ads) _AdCard(ad: ad, isAr: isAr),
          ],
        );
      },
    );
  }
}

class _AdCard extends StatelessWidget {
  const _AdCard({required this.ad, required this.isAr});

  final CommercialAd ad;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final active = ad.isActive;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    ad.imageUrl,
                    width: 72,
                    height: 72,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(width: 72, height: 72),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ad.title(isAr: isAr), style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(ad.advertiserName),
                      Text(active ? (isAr ? 'نشط' : 'Active') : (isAr ? 'متوقف' : 'Paused')),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              isAr
                  ? 'المشاهدات ${ad.impressions} · الزوار ${ad.uniqueViewers} · النقرات ${ad.clicks} · الإغلاق ${ad.dismissals}'
                  : 'Impressions ${ad.impressions} · Viewers ${ad.uniqueViewers} · Clicks ${ad.clicks} · Dismissals ${ad.dismissals}',
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => _CommercialAdEditor.show(context, ad),
                  child: Text(isAr ? 'تعديل' : 'Edit'),
                ),
                TextButton(
                  onPressed: () => _setStatus(context, ad, active ? 'paused' : 'active'),
                  child: Text(active ? (isAr ? 'إيقاف' : 'Pause') : (isAr ? 'تفعيل' : 'Activate')),
                ),
                TextButton(
                  onPressed: () => _delete(context, ad),
                  child: Text(isAr ? 'حذف' : 'Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setStatus(BuildContext context, CommercialAd ad, String status) async {
    try {
      await FirebaseFunctions.instance.httpsCallable('adminSetCommercialAdStatus').call({
        'id': ad.id,
        'status': status,
      });
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _delete(BuildContext context, CommercialAd ad) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAr ? 'حذف الإعلان' : 'Delete advertisement'),
        content: Text(ad.title(isAr: isAr)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(isAr ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(isAr ? 'حذف' : 'Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await FirebaseFunctions.instance.httpsCallable('adminDeleteCommercialAd').call({'id': ad.id});
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }
}

class _CommercialAdEditor extends StatefulWidget {
  const _CommercialAdEditor({this.ad});

  final CommercialAd? ad;

  static Future<void> show(BuildContext context, CommercialAd? ad) {
    return showDialog<void>(
      context: context,
      builder: (_) => _CommercialAdEditor(ad: ad),
    );
  }

  @override
  State<_CommercialAdEditor> createState() => _CommercialAdEditorState();
}

class _CommercialAdEditorState extends State<_CommercialAdEditor> {
  late final TextEditingController _titleAr;
  late final TextEditingController _titleEn;
  late final TextEditingController _advertiser;
  late final TextEditingController _link;
  late String _imageUrl;
  late String _imagePath;
  late bool _all;
  late Set<String> _provinces;
  late Set<String> _districts;
  late Set<String> _areas;
  DateTime? _startDate;
  DateTime? _endDate;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  late int _max;
  late String _placement;
  late String _linkType;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    final ad = widget.ad;
    _titleAr = TextEditingController(text: ad?.titleAr ?? '');
    _titleEn = TextEditingController(text: ad?.titleEn ?? '');
    _advertiser = TextEditingController(text: ad?.advertiserName ?? '');
    _link = TextEditingController(text: ad?.linkValue ?? '');
    _imageUrl = ad?.imageUrl ?? '';
    _imagePath = ad?.imagePath ?? '';
    _all = ad?.allCustomers ?? true;
    _provinces = {...?ad?.governorateIds};
    _districts = {...?ad?.districtIds};
    _areas = {...?ad?.areaIds};
    _startDate = ad?.startsAt?.toUtc().add(const Duration(hours: 3));
    _endDate = ad?.endsAt?.toUtc().add(const Duration(hours: 3));
    _startTime = TimeOfDay(hour: (ad?.dailyStartMinute ?? 0) ~/ 60, minute: (ad?.dailyStartMinute ?? 0) % 60);
    final endMinute = ad?.dailyEndMinute ?? 1440;
    final endClock = endMinute >= 1440 ? 0 : endMinute;
    _endTime = TimeOfDay(hour: endClock ~/ 60, minute: endClock % 60);
    _max = ad?.maxImpressionsPerDay ?? 1;
    _placement = ad?.placement ?? 'both';
    _linkType = ad?.linkType ?? 'none';
  }

  @override
  void dispose() {
    _titleAr.dispose();
    _titleEn.dispose();
    _advertiser.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _upload() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 70,
    );
    if (file == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await file.readAsBytes();
      final path = 'commercial_ads/${DateTime.now().millisecondsSinceEpoch}.jpg';
      final ref = FirebaseStorage.instance.ref(path);
      await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
      final url = await ref.getDownloadURL();
      if (mounted) {
        setState(() {
          _imageUrl = url;
          _imagePath = path;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({required bool activate}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    try {
      final endMinute = (_endTime.hour == 0 && _endTime.minute == 0 && (widget.ad?.dailyEndMinute ?? 1440) >= 1440)
          ? 1440
          : _endTime.hour * 60 + _endTime.minute;
      await FirebaseFunctions.instance.httpsCallable('adminSaveCommercialAd').call({
        if (widget.ad != null) 'id': widget.ad!.id,
        'titleAr': _titleAr.text.trim(),
        'titleEn': _titleEn.text.trim(),
        'advertiserName': _advertiser.text.trim(),
        'imageUrl': _imageUrl,
        'imagePath': _imagePath,
        'allCustomers': _all,
        'governorateIds': _provinces.toList(),
        'districtIds': _districts.toList(),
        'areaIds': _areas.toList(),
        'startsAt': _startDate == null ? null : _iraqStart(_startDate!).toIso8601String(),
        'endsAt': _endDate == null ? null : _iraqEnd(_endDate!).toIso8601String(),
        'dailyStartMinute': _startTime.hour * 60 + _startTime.minute,
        'dailyEndMinute': endMinute == 0 ? 1440 : endMinute,
        'maxImpressionsPerDay': _max,
        'placement': _placement,
        'linkType': _linkType,
        'linkValue': _link.text.trim(),
        'status': activate ? 'active' : (widget.ad?.status ?? 'paused'),
      });
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(isAr ? 'تعذر حفظ الإعلان. حاول مرة أخرى.' : 'Could not save the advertisement.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  DateTime _iraqStart(DateTime date) {
    return DateTime.utc(date.year, date.month, date.day).subtract(const Duration(hours: 3));
  }

  DateTime _iraqEnd(DateTime date) {
    return DateTime.utc(date.year, date.month, date.day, 23, 59, 59).subtract(const Duration(hours: 3));
  }

  Future<void> _pickDate(bool start) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (start ? _startDate : _endDate) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? _startTime : _endTime,
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _startTime = picked;
      } else {
        _endTime = picked;
      }
    });
  }

  void _preview() {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final title = isAr
        ? (_titleAr.text.trim().isNotEmpty ? _titleAr.text.trim() : _titleEn.text.trim())
        : (_titleEn.text.trim().isNotEmpty ? _titleEn.text.trim() : _titleAr.text.trim());
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                if (_imageUrl.isNotEmpty)
                  Image.network(_imageUrl, height: 220, width: double.infinity, fit: BoxFit.cover)
                else
                  const SizedBox(height: 160),
                PositionedDirectional(
                  top: 8,
                  end: 8,
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                    style: IconButton.styleFrom(backgroundColor: Colors.black87, foregroundColor: Colors.white),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  Text(_advertiser.text.trim()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final catalog = ServiceAreaCatalog.instance;
    final provinces = catalog.provincesForAdminFilters;
    final districts = catalog.districtsForAdminFilters;
    return Dialog(
      child: SizedBox(
        width: 720,
        child: ListView(
          padding: const EdgeInsets.all(20),
          shrinkWrap: true,
          children: [
            Text(
              widget.ad == null
                  ? (isAr ? 'إعلان جديد' : 'New advertisement')
                  : (isAr ? 'تعديل الإعلان' : 'Edit advertisement'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            TextField(controller: _titleAr, decoration: InputDecoration(labelText: isAr ? 'العنوان بالعربية' : 'Arabic title')),
            TextField(controller: _titleEn, decoration: InputDecoration(labelText: isAr ? 'العنوان بالإنجليزية' : 'English title')),
            TextField(controller: _advertiser, decoration: InputDecoration(labelText: isAr ? 'اسم المعلن' : 'Advertiser name')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _upload,
              icon: const Icon(Icons.image_outlined),
              label: Text(isAr ? 'رفع صورة الإعلان' : 'Upload advertisement image'),
            ),
            if (_imageUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Image.network(_imageUrl, height: 120, fit: BoxFit.cover),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _all,
              onChanged: (value) => setState(() => _all = value),
              title: Text(isAr ? 'كل الزبائن' : 'All customers'),
            ),
            if (!_all) ...[
              Text(isAr ? 'المحافظات' : 'Governorates'),
              Wrap(
                spacing: 6,
                children: [
                  for (final province in provinces)
                    FilterChip(
                      label: Text(isAr ? province.nameAr : province.nameEn),
                      selected: _provinces.contains(province.id),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          _provinces.add(province.id);
                        } else {
                          _provinces.remove(province.id);
                        }
                      }),
                    ),
                ],
              ),
              Text(isAr ? 'الأقضية' : 'Districts'),
              Wrap(
                spacing: 6,
                children: [
                  for (final district in districts)
                    FilterChip(
                      label: Text(isAr ? district.nameAr : district.nameEn),
                      selected: _districts.contains(district.id),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          _districts.add(district.id);
                        } else {
                          _districts.remove(district.id);
                        }
                      }),
                    ),
                ],
              ),
              Text(isAr ? 'مناطق الخدمة' : 'Service areas'),
              Wrap(
                spacing: 6,
                children: [
                  for (final district in districts)
                    for (final area in district.subDistricts)
                      FilterChip(
                        label: Text(isAr ? area.nameAr : area.nameEn),
                        selected: _areas.contains(area.id),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _areas.add(area.id);
                          } else {
                            _areas.remove(area.id);
                          }
                        }),
                      ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => _pickDate(true),
                  child: Text(_startDate == null
                      ? (isAr ? 'تاريخ البداية' : 'Start date')
                      : '${_startDate!.year}-${_startDate!.month}-${_startDate!.day}'),
                ),
                OutlinedButton(
                  onPressed: () => _pickDate(false),
                  child: Text(_endDate == null
                      ? (isAr ? 'تاريخ النهاية' : 'End date')
                      : '${_endDate!.year}-${_endDate!.month}-${_endDate!.day}'),
                ),
                OutlinedButton(
                  onPressed: () => _pickTime(true),
                  child: Text('${isAr ? 'من' : 'From'} ${_startTime.format(context)}'),
                ),
                OutlinedButton(
                  onPressed: () => _pickTime(false),
                  child: Text('${isAr ? 'إلى' : 'Until'} ${_endTime.format(context)}'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              // ignore: deprecated_member_use
              value: _max.clamp(1, 10),
              decoration: InputDecoration(labelText: isAr ? 'الحد اليومي لكل زبون' : 'Daily limit per customer'),
              items: [
                for (var count = 1; count <= 10; count++)
                  DropdownMenuItem(value: count, child: Text('$count')),
              ],
              onChanged: (value) => setState(() => _max = value ?? 1),
            ),
            DropdownButtonFormField<String>(
              // ignore: deprecated_member_use
              value: _placement,
              decoration: InputDecoration(labelText: isAr ? 'مكان العرض' : 'Placement'),
              items: [
                DropdownMenuItem(value: 'popup', child: Text(isAr ? 'نافذة منبثقة' : 'Popup')),
                DropdownMenuItem(value: 'banner', child: Text(isAr ? 'شريط الصفحة الرئيسية' : 'Home banner')),
                DropdownMenuItem(value: 'both', child: Text(isAr ? 'الاثنان' : 'Both')),
              ],
              onChanged: (value) => setState(() => _placement = value ?? 'both'),
            ),
            DropdownButtonFormField<String>(
              // ignore: deprecated_member_use
              value: _linkType,
              decoration: InputDecoration(labelText: isAr ? 'الرابط' : 'Link'),
              items: [
                DropdownMenuItem(value: 'none', child: Text(isAr ? 'بدون' : 'None')),
                DropdownMenuItem(value: 'whatsapp', child: Text(isAr ? 'واتساب' : 'WhatsApp')),
                DropdownMenuItem(value: 'phone', child: Text(isAr ? 'هاتف' : 'Phone')),
                DropdownMenuItem(value: 'website', child: Text(isAr ? 'موقع' : 'Website')),
              ],
              onChanged: (value) => setState(() => _linkType = value ?? 'none'),
            ),
            if (_linkType != 'none')
              TextField(
                controller: _link,
                decoration: InputDecoration(
                  labelText: _linkType == 'website'
                      ? (isAr ? 'عنوان الموقع' : 'Website')
                      : (isAr ? 'الرقم' : 'Number'),
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(onPressed: _preview, child: Text(isAr ? 'معاينة' : 'Preview')),
                FilledButton(
                  onPressed: _busy ? null : () => _save(activate: false),
                  child: Text(isAr ? 'حفظ' : 'Save'),
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _save(activate: true),
                  child: _busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(isAr ? 'نشر الآن' : 'Publish now'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
