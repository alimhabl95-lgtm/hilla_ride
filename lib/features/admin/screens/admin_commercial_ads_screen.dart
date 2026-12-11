import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/commercial_ad.dart';
import 'package:hilla_ride/core/services/commercial_ad_policy.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ad_area_picker.dart';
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(
                  onPressed: () => _CommercialAdEditor.show(context, null),
                  icon: const Icon(Icons.add),
                  label: Text(isAr ? 'إنشاء إعلان تجاري' : 'Create commercial advertisement'),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                isAr
                    ? 'الصور والوصف والحجم والاستهداف وعدد مرات الظهور والمواعيد تُحدَّث في تطبيق الزبون بدون تحديث من المتجر.'
                    : 'Images, descriptions, size, targeting, frequency, and schedules reach the customer app without a store update.',
              ),
            ),
            if (snapshot.hasError)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  isAr
                      ? 'تعذر تحميل الإعلانات. حدّث الصفحة وحاول مرة أخرى.'
                      : 'Could not load advertisements. Refresh and try again.',
                  style: const TextStyle(color: Color(0xFFB91C1C)),
                ),
              ),
            if (snapshot.connectionState == ConnectionState.waiting && ads.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (ads.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(isAr ? 'لا توجد إعلانات بعد.' : 'No advertisements yet.'),
              ),
            Expanded(
              child: ListView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  for (final ad in ads) _AdCard(ad: ad, isAr: isAr),
                ],
              ),
            ),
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
                      if (ad.description(isAr: isAr).isNotEmpty)
                        Text(ad.description(isAr: isAr), maxLines: 2, overflow: TextOverflow.ellipsis),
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
  late final TextEditingController _descriptionAr;
  late final TextEditingController _descriptionEn;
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
  late String _bannerSize;
  late String _popupSize;
  late String _bannerFit;
  late String _popupFit;
  late bool _allActive;
  late final TextEditingController _bannerHeight;
  late final TextEditingController _popupHeight;
  Uint8List? _previewBytes;
  var _previewPlacement = 'banner';
  var _busy = false;

  @override
  void initState() {
    super.initState();
    final ad = widget.ad;
    _titleAr = TextEditingController(text: ad?.titleAr ?? '');
    _titleEn = TextEditingController(text: ad?.titleEn ?? '');
    _descriptionAr = TextEditingController(text: ad?.descriptionAr ?? '');
    _descriptionEn = TextEditingController(text: ad?.descriptionEn ?? '');
    _advertiser = TextEditingController(text: ad?.advertiserName ?? '');
    _link = TextEditingController(text: ad?.linkValue ?? '');
    _imageUrl = ad?.imageUrl ?? '';
    _imagePath = ad?.imagePath ?? '';
    _all = ad?.allCustomers ?? false;
    _allActive = ad?.allActiveAreas == true || ad?.allCustomers == true;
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
    _bannerSize = ad?.bannerSize ?? 'small';
    _popupSize = ad?.popupSize ?? 'small';
    _bannerFit = ad?.bannerFit ?? 'contain';
    _popupFit = ad?.popupFit ?? 'contain';
    _bannerHeight = TextEditingController(text: '${ad?.bannerCustomHeight ?? 75}');
    _popupHeight = TextEditingController(text: '${ad?.popupCustomHeight ?? 75}');
    _previewPlacement = _placement == 'popup' ? 'popup' : 'banner';
  }

  @override
  void dispose() {
    _titleAr.dispose();
    _titleEn.dispose();
    _descriptionAr.dispose();
    _descriptionEn.dispose();
    _advertiser.dispose();
    _link.dispose();
    _bannerHeight.dispose();
    _popupHeight.dispose();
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
      if (mounted) setState(() => _previewBytes = bytes);
      final result = await FirebaseFunctions.instance
          .httpsCallable('adminUploadCommercialAdImage')
          .call({'imageBase64': base64Encode(bytes)});
      final data = Map<String, dynamic>.from(result.data as Map);
      if (mounted) {
        setState(() {
          _imageUrl = '${data['imageUrl'] ?? ''}';
          _imagePath = '${data['imagePath'] ?? ''}';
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
        'descriptionAr': _descriptionAr.text.trim(),
        'descriptionEn': _descriptionEn.text.trim(),
        'advertiserName': _advertiser.text.trim(),
        'imageUrl': _imageUrl,
        'imagePath': _imagePath,
        'allCustomers': _all,
        'allActiveAreas': _allActive,
        'governorateIds': _allActive ? <String>[] : _provinces.toList(),
        'districtIds': _allActive ? <String>[] : _districts.toList(),
        'areaIds': _allActive ? <String>[] : _areas.toList(),
        'bannerSize': _bannerSize,
        'bannerCustomHeight': int.tryParse(_bannerHeight.text.trim()) ?? 75,
        'bannerFit': _bannerFit,
        'popupSize': _popupSize,
        'popupCustomHeight': int.tryParse(_popupHeight.text.trim()) ?? 75,
        'popupFit': _popupFit,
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

  Widget _previewImage(double height, BoxFit fit) {
    if (_previewBytes != null) {
      return Image.memory(
        _previewBytes!,
        height: height,
        width: double.infinity,
        fit: fit,
      );
    }
    if (_imageUrl.isNotEmpty) {
      return Image.network(
        _imageUrl,
        height: height,
        width: double.infinity,
        fit: fit,
        errorBuilder: (_, _, _) => _missingImage(height),
      );
    }
    return _missingImage(height);
  }

  Widget _missingImage(double height) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return SizedBox(
      height: height,
      child: ColoredBox(
        color: CustomerPalette.background,
        child: Center(child: Text(isAr ? 'لا توجد صورة' : 'No image selected')),
      ),
    );
  }

  void _preview() {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    var surface = _previewPlacement;
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          final popup = surface == 'popup';
          final size = popup ? _popupSize : _bannerSize;
          final fitName = popup ? _popupFit : _bannerFit;
          final custom = int.tryParse((popup ? _popupHeight : _bannerHeight).text.trim()) ?? 75;
          final height = commercialAdImageHeight(size, custom, popup: popup).toDouble();
          final fit = fitName == 'cover' ? BoxFit.cover : BoxFit.contain;
          final title = isAr
              ? (_titleAr.text.trim().isNotEmpty ? _titleAr.text.trim() : _titleEn.text.trim())
              : (_titleEn.text.trim().isNotEmpty ? _titleEn.text.trim() : _titleAr.text.trim());
          final description = (isAr ? _descriptionAr : _descriptionEn).text.trim();
          return Dialog(
            child: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(isAr ? 'معاينة الجوال' : 'Mobile preview', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: [
                        ButtonSegment(value: 'banner', label: Text(isAr ? 'الشريط' : 'Banner')),
                        ButtonSegment(value: 'popup', label: Text(isAr ? 'النافذة' : 'Popup')),
                      ],
                      selected: {surface},
                      onSelectionChanged: (value) => setLocal(() => surface = value.first),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isAr
                          ? 'الارتفاع $height · ${fitName == 'cover' ? 'ملء المساحة' : 'إظهار الصورة كاملة'}'
                          : 'Height $height · ${fitName == 'cover' ? 'Fill space' : 'Fit entire image'}',
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Container(
                        width: 360,
                        decoration: BoxDecoration(
                          color: CustomerPalette.background,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: CustomerPalette.navy),
                        ),
                        padding: const EdgeInsets.all(12),
                        child: Material(
                          color: CustomerPalette.card,
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Stack(
                                children: [
                                  ColoredBox(
                                    color: CustomerPalette.background,
                                    child: _previewImage(height, fit),
                                  ),
                                  const PositionedDirectional(
                                    top: 4,
                                    end: 4,
                                    child: SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(color: CustomerPalette.navy, shape: BoxShape.circle),
                                        child: Icon(Icons.close, color: Colors.white, size: 22),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(14, 10, 56, 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, color: CustomerPalette.text)),
                                    if (description.isNotEmpty)
                                      Text(description, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: CustomerPalette.textSecondary)),
                                    Text(_advertiser.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: CustomerPalette.textSecondary)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(onPressed: () => Navigator.pop(context), child: Text(isAr ? 'إغلاق' : 'Close')),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _sizeControls({
    required bool isAr,
    required String size,
    required String fit,
    required TextEditingController height,
    required ValueChanged<String> onSize,
    required ValueChanged<String> onFit,
  }) {
    return Column(
      children: [
        DropdownButtonFormField<String>(
          // ignore: deprecated_member_use
          value: size,
          decoration: InputDecoration(labelText: isAr ? 'الحجم' : 'Size'),
          items: [
            DropdownMenuItem(value: 'small', child: Text(isAr ? 'صغير (75)' : 'Small (75)')),
            DropdownMenuItem(value: 'medium', child: Text(isAr ? 'متوسط (110)' : 'Medium (110)')),
            DropdownMenuItem(value: 'large', child: Text(isAr ? 'كبير (160)' : 'Large (160)')),
            DropdownMenuItem(value: 'custom', child: Text(isAr ? 'مخصص' : 'Custom')),
          ],
          onChanged: (value) => onSize(value ?? 'small'),
        ),
        if (size == 'custom')
          TextField(
            controller: height,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: isAr ? 'ارتفاع الصورة' : 'Image height',
              helperText: isAr ? 'بين 48 و 180 للشريط، وحتى 240 للنافذة' : '48–180 for banners, up to 240 for popups',
            ),
          ),
        DropdownButtonFormField<String>(
          // ignore: deprecated_member_use
          value: fit,
          decoration: InputDecoration(labelText: isAr ? 'عرض الصورة' : 'Image display'),
          items: [
            DropdownMenuItem(value: 'contain', child: Text(isAr ? 'إظهار الصورة كاملة' : 'Fit entire image')),
            DropdownMenuItem(value: 'cover', child: Text(isAr ? 'ملء المساحة مع حفظ الأبعاد' : 'Fill space, keep aspect ratio')),
          ],
          onChanged: (value) => onFit(value ?? 'contain'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Dialog(
      child: SizedBox(
        width: 720,
        child: ListView(
          padding: const EdgeInsets.all(20),
          shrinkWrap: true,
          children: [
            Text(
              widget.ad == null
                  ? (isAr ? 'إنشاء إعلان تجاري' : 'Create commercial advertisement')
                  : (isAr ? 'تعديل الإعلان' : 'Edit advertisement'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            TextField(controller: _titleAr, decoration: InputDecoration(labelText: isAr ? 'العنوان بالعربية' : 'Arabic title')),
            TextField(controller: _titleEn, decoration: InputDecoration(labelText: isAr ? 'العنوان بالإنجليزية' : 'English title')),
            TextField(
              controller: _descriptionAr,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(labelText: isAr ? 'وصف الإعلان' : 'Advertisement description'),
            ),
            TextField(
              controller: _descriptionEn,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(labelText: isAr ? 'الوصف بالإنجليزية' : 'English description'),
            ),
            TextField(controller: _advertiser, decoration: InputDecoration(labelText: isAr ? 'اسم المعلن' : 'Advertiser name')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _upload,
              icon: const Icon(Icons.image_outlined),
              label: Text(isAr ? 'رفع صورة الإعلان' : 'Upload advertisement image'),
            ),
            if (_previewBytes != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Image.memory(_previewBytes!, height: 120, fit: BoxFit.contain),
              )
            else if (_imageUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Image.network(
                  _imageUrl,
                  height: 120,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Text(isAr ? 'تعذر عرض الصورة المحفوظة' : 'The saved image could not be shown'),
                ),
              ),
            const SizedBox(height: 8),
            Text(isAr ? 'مناطق الخدمة النشطة' : 'Active service areas', style: const TextStyle(fontWeight: FontWeight.w800)),
            AdminAdAreaPicker(
              selection: AdminAdAreaSelection(
                allActiveAreas: _allActive,
                provinces: _provinces,
                districts: _districts,
                areas: _areas,
              ),
              onChanged: (selection) => setState(() {
                _allActive = selection.allActiveAreas;
                if (!_allActive) _all = false;
                _provinces
                  ..clear()
                  ..addAll(selection.provinces);
                _districts
                  ..clear()
                  ..addAll(selection.districts);
                _areas
                  ..clear()
                  ..addAll(selection.areas);
              }),
            ),
            const SizedBox(height: 8),
            Text(isAr ? 'حجم شريط الصفحة الرئيسية' : 'Home banner size', style: const TextStyle(fontWeight: FontWeight.w800)),
            _sizeControls(
              isAr: isAr,
              size: _bannerSize,
              fit: _bannerFit,
              height: _bannerHeight,
              onSize: (value) => setState(() => _bannerSize = value),
              onFit: (value) => setState(() => _bannerFit = value),
            ),
            Text(isAr ? 'حجم النافذة المنبثقة' : 'Popup size', style: const TextStyle(fontWeight: FontWeight.w800)),
            _sizeControls(
              isAr: isAr,
              size: _popupSize,
              fit: _popupFit,
              height: _popupHeight,
              onSize: (value) => setState(() => _popupSize = value),
              onFit: (value) => setState(() => _popupFit = value),
            ),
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
              decoration: InputDecoration(labelText: isAr ? 'عدد مرات الظهور يومياً لكل زبون' : 'Displays per customer each day'),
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
