import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/services/place_import_review.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/place_text_match.dart';
import 'package:hilla_ride/core/widgets/app_map.dart';
import 'package:hilla_ride/features/admin/screens/admin_place_import_review.dart';
import 'package:hilla_ride/features/admin/screens/import_file_bytes.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Production places manager. The list is paged in the browser, and Firestore
/// is read once into a local cache, then only for later changes.
class AdminPlacesScreen extends StatefulWidget {
  const AdminPlacesScreen({super.key});

  @override
  State<AdminPlacesScreen> createState() => _AdminPlacesScreenState();
}

class _AdminPlacesScreenState extends State<AdminPlacesScreen> {
  static const _pageSize = 40;

  final _search = TextEditingController();
  var _area = 'all';
  var _province = 'all';
  var _category = 'all';
  var _status = 'all';
  var _batch = 'all';
  var _page = 0;
  var _loading = true;
  var _syncing = false;
  var _busy = false;
  var _error = '';
  var _places = <_PlaceRow>[];
  final _selected = <String>{};

  @override
  void initState() {
    super.initState();
    ServiceAreaCatalog.instance.addListener(_onAreas);
    _open();
  }

  @override
  void dispose() {
    ServiceAreaCatalog.instance.removeListener(_onAreas);
    _search.dispose();
    super.dispose();
  }

  void _onAreas() {
    if (mounted) setState(() {});
  }

  Future<void> _open() async {
    final cached = await _PlaceCache.read();
    if (!mounted) return;
    if (cached.isNotEmpty) {
      setState(() {
        _places = cached;
        _loading = false;
      });
      await _sync(full: false);
      return;
    }
    await _sync(full: true);
  }

  Future<void> _sync({required bool full}) async {
    setState(() => _syncing = true);
    final started = DateTime.now().toUtc().subtract(const Duration(minutes: 2));
    try {
      final merged = {for (final place in _places) place.id: place};
      if (full) merged.clear();
      if (!full) {
        final catalog = await FirebaseFirestore.instance.doc('config/placesCatalog').get();
        final removed = catalog.data()?['removedIds'];
        if (removed is List) {
          for (final id in removed) {
            merged.remove('$id');
          }
        }
        final since = await _PlaceCache.syncedAt();
        if (since != null) {
          QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
          while (mounted) {
            var query = FirebaseFirestore.instance
                .collection('places')
                .where('updatedAt', isGreaterThan: Timestamp.fromDate(since))
                .orderBy('updatedAt')
                .limit(200);
            if (cursor != null) query = query.startAfterDocument(cursor);
            final snap = await query.get();
            for (final doc in snap.docs) {
              merged[doc.id] = _PlaceRow.fromDoc(doc);
            }
            if (snap.docs.length < 200) break;
            cursor = snap.docs.last;
          }
        }
      } else {
        QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
        while (mounted) {
          var query = FirebaseFirestore.instance
              .collection('places')
              .orderBy(FieldPath.documentId)
              .limit(200);
          if (cursor != null) query = query.startAfterDocument(cursor);
          final snap = await query.get();
          for (final doc in snap.docs) {
            merged[doc.id] = _PlaceRow.fromDoc(doc);
          }
          if (!mounted) return;
          setState(() {
            _places = merged.values.toList();
            _loading = false;
            _error = '';
          });
          if (snap.docs.length < 200) break;
          cursor = snap.docs.last;
        }
      }
      if (!mounted) return;
      final rows = merged.values.toList();
      setState(() {
        _places = rows;
        _loading = false;
        _error = '';
      });
      await _PlaceCache.write(rows, at: started);
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  List<_AreaChoice> get _areas {
    final byId = <String, _AreaChoice>{};
    for (final sub in ServiceAreaCatalog.instance.activeSubs) {
      byId[sub.id] = _AreaChoice(
        sub.id,
        sub.nameAr,
        sub.center,
        provinceId: sub.provinceId,
        radiusKm: sub.searchRadiusKm,
        boundary: sub.boundary ?? const [],
      );
    }
    for (final place in _places) {
      byId.putIfAbsent(
        place.areaId,
        () => _AreaChoice(place.areaId, place.areaId, const LatLng(32.37, 44.66)),
      );
    }
    final list = byId.values.where((area) => area.id.isNotEmpty).toList();
    list.sort((a, b) => a.label.compareTo(b.label));
    return list;
  }

  String _areaLabel(String id) {
    for (final area in _areas) {
      if (area.id == id) return area.label;
    }
    return id;
  }

  String _provinceOf(String areaId) {
    for (final area in _areas) {
      if (area.id == areaId) return area.provinceId;
    }
    return '';
  }

  List<String> get _batches {
    final ids = _places.map((place) => place.importBatchId).where((id) => id.isNotEmpty).toSet().toList();
    ids.sort();
    if (ids.length <= 30) return ids.reversed.toList();
    return ids.reversed.take(30).toList();
  }

  List<String> get _categories {
    final values = _places.map((place) => place.category).where((item) => item.isNotEmpty).toSet().toList();
    values.sort();
    return values;
  }

  bool _statusMatches(_PlaceRow place) {
    switch (_status) {
      case 'published':
        return place.published;
      case 'review':
        return !place.published && place.status == 'review';
      case 'inactive':
      case 'rejected':
      case 'rolled_back':
        return place.status == _status;
      default:
        return true;
    }
  }

  List<_PlaceRow> get _filtered {
    return _places.where((place) {
      if (_area != 'all' && place.areaId != _area) return false;
      if (_province != 'all' && _provinceOf(place.areaId) != _province) return false;
      if (_category != 'all' && place.category != _category) return false;
      if (_batch != 'all' && place.importBatchId != _batch) return false;
      if (!_statusMatches(place)) return false;
      return placeTextMatches(_search.text, [place.nameAr, place.nameEn, place.category]);
    }).toList()
      ..sort((a, b) => a.nameAr.compareTo(b.nameAr));
  }

  Map<String, _AreaTotals> get _totals {
    final totals = <String, _AreaTotals>{};
    for (final place in _places) {
      final bucket = totals.putIfAbsent(place.areaId, _AreaTotals.new);
      if (place.published) {
        bucket.published += 1;
      } else if (place.status == 'review') {
        bucket.pending += 1;
      }
    }
    return totals;
  }

  Future<Map<String, dynamic>> _call(String name, [Map<String, Object?> data = const {}]) async {
    setState(() => _busy = true);
    try {
      final result = await FirebaseFunctions.instance.httpsCallable(name).call(data);
      final payload = Map<String, dynamic>.from(result.data as Map? ?? {});
      final duplicates = payload['duplicates'];
      if (duplicates is List && duplicates.isNotEmpty && data['confirmDuplicate'] != true) {
        final names = duplicates.map((item) => '${(item as Map)['nameAr'] ?? ''}').join('، ');
        if (!mounted) return payload;
        final confirm = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('مكان مشابه موجود'),
            content: Text(names),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ رغم ذلك')),
            ],
          ),
        );
        if (confirm == true) {
          return await _call(name, {...data, 'confirmDuplicate': true});
        }
        return payload;
      }
      return payload;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _failed(bool isAr) => isAr
      ? 'تعذر إكمال العملية. حاول مرة أخرى.'
      : 'Could not finish that action. Try again.';

  void _upsert(_PlaceRow row) {
    final next = [for (final place in _places) if (place.id != row.id) place, row];
    setState(() => _places = next);
    _PlaceCache.write(next);
  }

  Future<void> _edit(_PlaceRow? place) async {
    final saved = await showDialog<_PlaceDraft>(
      context: context,
      builder: (_) => _PlaceEditor(place: place, areas: _areas),
    );
    if (saved == null || !mounted) return;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final payload = <String, Object?>{
      if (place != null) 'id': place.id,
      'nameAr': saved.nameAr,
      'nameEn': saved.nameEn,
      'category': saved.category,
      'lat': saved.point.latitude,
      'lng': saved.point.longitude,
      'areaId': saved.areaId,
      'published': saved.published,
      'status': saved.published ? 'published' : 'review',
      'aliases': place?.aliases ?? const <String>[],
      'source': place?.source ?? 'admin',
    };
    try {
      final result = await _call('adminSavePlace', payload);
      if (result['ok'] != true || !mounted) {
        final duplicates = result['duplicates'];
        if (mounted && (duplicates is! List || duplicates.isEmpty)) {
          _message(_failed(isAr));
        }
        return;
      }
      final id = '${result['id'] ?? place?.id ?? ''}';
      if (id.isEmpty) {
        await _sync(full: false);
        return;
      }
      _upsert(
        _PlaceRow(
          id: id,
          nameAr: saved.nameAr,
          nameEn: saved.nameEn,
          category: saved.category,
          areaId: saved.areaId,
          status: saved.published ? 'published' : 'review',
          published: saved.published,
          lat: saved.point.latitude,
          lng: saved.point.longitude,
          aliases: place?.aliases ?? const [],
          source: place?.source ?? 'admin',
        ),
      );
      _message(isAr ? 'تم حفظ المكان بنجاح.' : 'Place saved.');
    } catch (_) {
      _message(_failed(isAr));
    }
  }

  Future<void> _setPublished(_PlaceRow place, {required bool published}) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    try {
      final result = await _call('adminSavePlace', {
        'id': place.id,
        'nameAr': place.nameAr,
        'nameEn': place.nameEn,
        'category': place.category,
        'lat': place.lat,
        'lng': place.lng,
        'areaId': place.areaId,
        'aliases': place.aliases,
        'source': place.source,
        'published': published,
        'status': published ? 'published' : 'review',
      });
      if (result['ok'] == true) {
        _upsert(place.copyWith(published: published, status: published ? 'published' : 'review'));
        setState(() => _selected.remove(place.id));
        _message(
          published
              ? (isAr ? 'تم نشر المكان بنجاح.' : 'Place published.')
              : (isAr ? 'تم إلغاء نشر المكان بنجاح.' : 'Place unpublished.'),
        );
        return;
      }
      final duplicates = result['duplicates'];
      if (duplicates is List && duplicates.isNotEmpty) return;
      _message(_failed(isAr));
    } catch (_) {
      _message(_failed(isAr));
    }
  }

  Future<void> _delete(_PlaceRow place) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAr ? 'حذف المكان' : 'Delete place'),
        content: Text(place.nameAr),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(isAr ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(isAr ? 'حذف' : 'Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _call('adminDeletePlace', {'id': place.id});
      final next = [for (final item in _places) if (item.id != place.id) item];
      setState(() {
        _places = next;
        _selected.remove(place.id);
      });
      await _PlaceCache.write(next);
      _message(isAr ? 'تم حذف المكان بنجاح.' : 'Place deleted.');
    } catch (_) {
      _message(_failed(isAr));
    }
  }

  Future<void> _publishSelected() async {
    if (_busy) return;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final ids = _selected.where((id) {
      final match = _places.where((place) => place.id == id);
      return match.isNotEmpty && !match.first.published;
    }).toList();
    if (ids.isEmpty) {
      setState(() => _selected.clear());
      _message(isAr ? 'الأماكن المحددة منشورة بالفعل.' : 'Those places are already published.');
      return;
    }
    try {
      var updatedCount = 0;
      for (var index = 0; index < ids.length; index += 400) {
        final end = index + 400 > ids.length ? ids.length : index + 400;
        final result = await _call('adminBulkPublishPlaces', {'ids': ids.sublist(index, end)});
        if (result['ok'] == true) {
          updatedCount += (result['updated'] as num?)?.toInt() ?? 0;
        }
      }
      if (!mounted) return;
      final updated = updatedCount;
      if (updated > 0) {
        setState(() {
          _places = [
            for (final place in _places)
              ids.contains(place.id)
                  ? place.copyWith(published: true, status: 'published')
                  : place,
          ];
          _selected.clear();
        });
        await _PlaceCache.write(_places);
        _message('تم نشر الأماكن المحددة بنجاح.');
        return;
      }
      setState(() => _selected.clear());
      _message(isAr ? 'الأماكن المحددة منشورة بالفعل.' : 'Those places are already published.');
    } catch (_) {
      _message(isAr ? 'تعذر نشر الأماكن المحددة.' : 'Could not publish the selected places.');
    }
  }

  Future<void> _view(_PlaceRow place) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(place.nameAr),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(place.nameEn),
            const SizedBox(height: 8),
            Text('${_areaLabel(place.areaId)} · ${place.category}'),
            Text(place.published ? (isAr ? 'منشور' : 'Published') : (isAr ? 'بانتظار المراجعة' : 'Pending')),
            Text('${isAr ? 'خط العرض' : 'Latitude'}: ${place.lat}'),
            Text('${isAr ? 'خط الطول' : 'Longitude'}: ${place.lng}'),
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: '${place.lat}, ${place.lng}')),
              child: Text(isAr ? 'نسخ الإحداثيات' : 'Copy coordinates'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(isAr ? 'إغلاق' : 'Close')),
        ],
      ),
    );
  }

  Future<void> _importFile() async {
    final area = await _chooseImportArea();
    if (area == null) return;
    final file = await pickImportFile();
    final bytes = file?.bytes;
    if (file == null || bytes == null) return;
    final name = file.name.toLowerCase();
    final records = name.endsWith('.json') || name.endsWith('.csv')
        ? _parseImport(utf8.decode(bytes))
        : _parseExcel(bytes);
    await _reviewImport(records, area: area, fileName: file.name);
  }

  Future<_AreaChoice?> _chooseImportArea() async {
    if (_areas.isEmpty) {
      _message('لا توجد منطقة خدمة متاحة.');
      return null;
    }
    var selected = _areas.first.id;
    return showDialog<_AreaChoice>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          final area = _areas.firstWhere((item) => item.id == selected);
          final province = ServiceAreaCatalog.instance.localizedProvinceName(area.provinceId, isAr: true);
          return AlertDialog(
            title: const Text('منطقة الاستيراد'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(province.isEmpty ? 'المحافظة تُقرأ من منطقة الخدمة' : 'المحافظة: $province'),
                const SizedBox(height: 8),
                DropdownButton<String>(
                  value: selected,
                  isExpanded: true,
                  items: [
                    for (final item in _areas)
                      DropdownMenuItem(value: item.id, child: Text(item.label)),
                  ],
                  onChanged: (value) {
                    if (value != null) setLocal(() => selected = value);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () => Navigator.pop(context, area),
                child: const Text('متابعة'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _downloadTemplate() {
    final book = Excel.createExcel();
    final sheet = book['Sheet1'];
    const headers = [
      'Name',
      'Latitude',
      'Longitude',
      'English Name',
      'Category',
      'Alternative Names',
      'Data Source',
    ];
    for (var column = 0; column < headers.length; column++) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: column, rowIndex: 0)).value = TextCellValue(headers[column]);
    }
    final bytes = book.encode();
    if (bytes == null) return;
    downloadBytes('places-template.xlsx', bytes);
  }

  Future<void> _editPinDistance() async {
    final current = await FirebaseFirestore.instance.doc('config/placesCatalog').get();
    if (!mounted) return;
    final existing = current.data()?['pinMatchMeters'];
    final controller = TextEditingController(text: '${existing is num ? existing.round() : 300}');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مسافة اسم الدبوس'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'بالمتر، من 30 إلى 1000',
            helperText: 'إذا لم يوجد مكان أقرب من هذه المسافة يظهر «موقع محدد على الخريطة».',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ')),
        ],
      ),
    );
    final meters = int.tryParse(controller.text.trim());
    controller.dispose();
    if (saved != true || meters == null) return;
    await _call('adminSavePlacesSettings', {'pinMatchMeters': meters});
    _message('تم حفظ مسافة اسم الدبوس.');
  }

  Future<void> _importText() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('JSON أو CSV'),
        content: TextField(
          controller: controller,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'nameAr,lat,lng,areaId',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('مراجعة')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final area = await _chooseImportArea();
    if (area == null) return;
    await _reviewImport(_parseImport(text), area: area, fileName: 'pasted.csv');
  }

  Future<void> _reviewImport(
    List<Map<String, Object?>> records, {
    required _AreaChoice area,
    required String fileName,
  }) async {
    if (records.isEmpty || !mounted) return;
    if (records.length > 5000) {
      _message('الحد الأقصى 5000 مكان في الملف الواحد.');
      return;
    }
    final rows = rowsFromRecords(records, areaId: area.id);
    final existing = [
      for (final place in _places)
        ImportExistingPlace(name: place.nameAr, lat: place.lat, lng: place.lng, areaId: place.areaId),
    ];
    final result = await Navigator.of(context).push<ImportReviewResult>(
      MaterialPageRoute(
        builder: (context) => AdminPlaceImportReview(
          rows: rows,
          existing: existing,
          areaLabel: area.label,
          areaCenter: area.center,
          areaRadiusKm: area.radiusKm,
          boundary: area.boundary,
        ),
      ),
    );
    if (result == null || !mounted) return;
    final upload = result.rows.where((row) => row.nameAr.trim().isNotEmpty && row.lat != null && row.lng != null).toList();
    if (upload.isEmpty) return;
    final publish = result.action == ImportReviewAction.publishValid
        ? upload.where((row) => row.status == ImportRowStatus.valid).toList()
        : result.action == ImportReviewAction.publishSelected
            ? upload.where((row) => row.selected && row.status != ImportRowStatus.invalid && row.status != ImportRowStatus.outside && row.status != ImportRowStatus.reversed).toList()
            : const <ImportReviewRow>[];
    final batchId = 'imp_${DateTime.now().millisecondsSinceEpoch}';
    final summary = classifyImportRows(
      upload,
      existing: existing,
      areaCenter: area.center,
      areaRadiusKm: area.radiusKm,
      areaBoundary: area.boundary.isEmpty ? null : area.boundary,
      resetSelection: false,
    );
    var written = 0;
    var failed = 0;
    final recordsOut = upload.map((row) => row.toRecord()).toList();
    for (var index = 0; index < recordsOut.length; index += 400) {
      final end = index + 400 > recordsOut.length ? recordsOut.length : index + 400;
      try {
        final response = await _call('adminImportPlaces', {
          'records': recordsOut.sublist(index, end),
          'batchId': batchId,
          'fileName': fileName,
          'areaId': area.id,
          'provinceId': area.provinceId,
          'summary': {
            'total': summary.total,
            'valid': summary.valid,
            'duplicates': summary.duplicates,
            'invalid': summary.invalid,
            'outside': summary.outside,
            'pending': summary.total,
          },
        });
        written += (response['written'] as num?)?.toInt() ?? 0;
      } catch (_) {
        failed += end - index;
      }
    }
    var published = 0;
    final ids = publish.map((row) => '${row.toRecord()['id']}').toList();
    for (var index = 0; index < ids.length; index += 400) {
      final end = index + 400 > ids.length ? ids.length : index + 400;
      try {
        final response = await _call('adminBulkPublishPlaces', {'ids': ids.sublist(index, end)});
        published += (response['updated'] as num?)?.toInt() ?? 0;
      } catch (_) {
        failed += end - index;
      }
    }
    await _sync(full: false);
    if (!mounted) return;
    setState(() => _batch = batchId);
    _message(
      failed == 0
          ? 'تم حفظ $written مكان. نُشر $published. السجلات غير المعتمدة تبقى للمراجعة.'
          : 'تم حفظ $written ونشر $published. تعذر حفظ $failed سجل.',
    );
  }

  List<Map<String, Object?>> _parseImport(String text) {
    final trimmed = text.trim();
    if (trimmed.startsWith('[')) {
      final decoded = jsonDecode(trimmed);
      if (decoded is! List) return const [];
      return decoded.whereType<Map>().map((item) => Map<String, Object?>.from(item)).toList();
    }
    final lines = trimmed.split(RegExp(r'\r?\n')).where((line) => line.trim().isNotEmpty).toList();
    if (lines.length < 2) return const [];
    final headers = lines.first.split(',').map(_header).toList();
    return [
      for (final line in lines.skip(1))
        {
          for (var i = 0; i < headers.length && i < line.split(',').length; i++)
            headers[i]: line.split(',')[i].trim(),
        },
    ];
  }

  List<Map<String, Object?>> _parseExcel(List<int> bytes) {
    final book = Excel.decodeBytes(bytes);
    if (book.tables.isEmpty) return const [];
    final sheet = book.tables.values.first;
    if (sheet.rows.isEmpty) return const [];
    final headers = sheet.rows.first.map((cell) => _header('${cell?.value ?? ''}')).toList();
    return [
      for (final row in sheet.rows.skip(1))
        {
          for (var i = 0; i < headers.length && i < row.length; i++)
            if (headers[i].isNotEmpty) headers[i]: '${row[i]?.value ?? ''}'.trim(),
        },
    ];
  }

  String _header(String value) {
    switch (value.trim()) {
      case 'nameAr':
      case 'Name':
      case 'name':
      case 'الاسم':
      case 'اسم المكان بالعربية':
        return 'nameAr';
      case 'nameEn':
      case 'English Name':
      case 'english name':
      case 'اسم المكان بالإنجليزية':
        return 'nameEn';
      case 'aliases':
      case 'Alternative Names':
      case 'أسماء بديلة':
        return 'aliases';
      case 'category':
      case 'Category':
      case 'التصنيف':
        return 'category';
      case 'areaId':
      case 'منطقة الخدمة':
        return 'areaId';
      case 'lat':
      case 'Latitude':
      case 'latitude':
      case 'خط العرض':
        return 'lat';
      case 'lng':
      case 'Longitude':
      case 'longitude':
      case 'خط الطول':
        return 'lng';
      case 'source':
      case 'Data Source':
      case 'المصدر':
        return 'source';
      default:
        return value.trim();
    }
  }

  Future<void> _importHistory() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final snap = await FirebaseFirestore.instance
        .collection('placeImports')
        .orderBy('createdAt', descending: true)
        .limit(20)
        .get();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAr ? 'سجل الاستيراد' : 'Import history'),
        content: SizedBox(
          width: 420,
          child: snap.docs.isEmpty
              ? Text(isAr ? 'لا توجد دفعات.' : 'No batches.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final doc in snap.docs)
                      ListTile(
                        title: Text('${doc.data()['fileName'] ?? doc.id}'),
                        subtitle: Text(
                          '${doc.data()['status'] ?? ''} · الكل ${doc.data()['total'] ?? doc.data()['count'] ?? 0}'
                          ' · صالح ${doc.data()['valid'] ?? 0} · مكرر ${doc.data()['duplicates'] ?? 0}'
                          ' · ${doc.data()['areaId'] ?? ''}',
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          setState(() {
                            _batch = doc.id;
                            _page = 0;
                          });
                        },
                        trailing: TextButton(
                          onPressed: () async {
                            Navigator.pop(context);
                            await _call('adminRollbackPlaceImport', {'batchId': doc.id});
                            await _sync(full: false);
                          },
                          child: Text(isAr ? 'تراجع' : 'Roll back'),
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(isAr ? 'إغلاق' : 'Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final filtered = _filtered;
    final pageCount = filtered.isEmpty ? 1 : ((filtered.length + _pageSize - 1) ~/ _pageSize);
    final page = _page.clamp(0, pageCount - 1);
    final start = page * _pageSize;
    final visible = filtered.skip(start).take(_pageSize).toList();
    final totals = _totals;
    final published = _places.where((place) => place.published).length;
    final pending = _places.where((place) => place.status == 'review').length;
    final categories = _categories;
    final areas = _areas;

    return Material(
      color: const Color(0xFFF7F8F6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              children: [
                _CountCard(
                  title: isAr ? 'الكل' : 'All',
                  published: published,
                  pending: pending,
                  isAr: isAr,
                ),
                for (final area in areas)
                  if ((totals[area.id]?.published ?? 0) + (totals[area.id]?.pending ?? 0) > 0)
                    _CountCard(
                      title: area.label,
                      published: totals[area.id]?.published ?? 0,
                      pending: totals[area.id]?.pending ?? 0,
                      isAr: isAr,
                    ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 280,
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() => _page = 0),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: isAr ? 'بحث بالعربي أو الإنجليزي' : 'Search Arabic or English',
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: Colors.white,
                    ),
                  ),
                ),
                _filterMenu(
                  value: _province,
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل المحافظات' : 'All governorates')),
                    for (final id in {
                      for (final area in areas)
                        if (area.provinceId.isNotEmpty) area.provinceId,
                    })
                      DropdownMenuItem(
                        value: id,
                        child: Text(ServiceAreaCatalog.instance.localizedProvinceName(id, isAr: isAr)),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _province = value ?? 'all';
                    _page = 0;
                  }),
                ),
                _filterMenu(
                  value: areas.any((area) => area.id == _area) ? _area : 'all',
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل المناطق' : 'All areas')),
                    for (final area in areas) DropdownMenuItem(value: area.id, child: Text(area.label)),
                  ],
                  onChanged: (value) => setState(() {
                    _area = value ?? 'all';
                    _page = 0;
                  }),
                ),
                _filterMenu(
                  value: categories.contains(_category) ? _category : 'all',
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل التصنيفات' : 'All categories')),
                    for (final category in categories)
                      DropdownMenuItem(value: category, child: Text(category)),
                  ],
                  onChanged: (value) => setState(() {
                    _category = value ?? 'all';
                    _page = 0;
                  }),
                ),
                _filterMenu(
                  value: _status,
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل الحالات' : 'All statuses')),
                    DropdownMenuItem(value: 'published', child: Text(isAr ? 'منشور' : 'Published')),
                    DropdownMenuItem(value: 'review', child: Text(isAr ? 'بانتظار المراجعة' : 'Pending')),
                    DropdownMenuItem(value: 'inactive', child: Text(isAr ? 'متوقف' : 'Inactive')),
                    DropdownMenuItem(value: 'rejected', child: Text(isAr ? 'مرفوض' : 'Rejected')),
                  ],
                  onChanged: (value) => setState(() {
                    _status = value ?? 'all';
                    _page = 0;
                  }),
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _edit(null),
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: Text(isAr ? 'إضافة على الخريطة' : 'Add on map'),
                ),
                _filterMenu(
                  value: _batches.contains(_batch) ? _batch : 'all',
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل الدفعات' : 'All batches')),
                    for (final id in _batches) DropdownMenuItem(value: id, child: Text(id)),
                  ],
                  onChanged: (value) => setState(() {
                    _batch = value ?? 'all';
                    _page = 0;
                  }),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'file') _importFile();
                    if (value == 'text') _importText();
                    if (value == 'template') _downloadTemplate();
                    if (value == 'history') _importHistory();
                    if (value == 'pin') _editPinDistance();
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(value: 'file', child: Text(isAr ? 'استيراد Excel أو CSV أو JSON' : 'Import Excel, CSV, or JSON')),
                    PopupMenuItem(value: 'template', child: Text(isAr ? 'تنزيل قالب Excel' : 'Download Excel template')),
                    PopupMenuItem(value: 'text', child: Text(isAr ? 'لصق JSON أو CSV' : 'Paste JSON or CSV')),
                    PopupMenuItem(value: 'history', child: Text(isAr ? 'سجل الاستيراد' : 'Import history')),
                    PopupMenuItem(value: 'pin', child: Text(isAr ? 'مسافة اسم الدبوس' : 'Pin name distance')),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Text(isAr ? 'استيراد' : 'Import'),
                  ),
                ),
                if (_selected.isNotEmpty)
                  FilledButton.icon(
                    onPressed: _busy ? null : _publishSelected,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.publish_outlined),
                    label: Text(
                      _busy
                          ? (isAr ? 'جارٍ النشر…' : 'Publishing…')
                          : (isAr ? 'نشر المحدد (${_selected.length})' : 'Publish selected (${_selected.length})'),
                    ),
                  ),
                IconButton(
                  tooltip: isAr ? 'تحديث من قاعدة البيانات' : 'Reload from the database',
                  onPressed: _syncing ? null : () => _sync(full: true),
                  icon: const Icon(Icons.refresh),
                ),
                if (_syncing)
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 3),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(_error, style: const TextStyle(color: Color(0xFFB45309))),
            ),
          Expanded(
            child: _loading && _places.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : visible.isEmpty
                    ? Center(child: Text(isAr ? 'لا توجد أماكن مطابقة' : 'No matching places'))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final place = visible[index];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 8, 12, 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Checkbox(
                                        value: place.published ? false : _selected.contains(place.id),
                                        onChanged: place.published || _busy
                                            ? null
                                            : (checked) => setState(() {
                                                if (checked == true) {
                                                  _selected.add(place.id);
                                                } else {
                                                  _selected.remove(place.id);
                                                }
                                              }),
                                      ),
                                      Expanded(
                                        child: Text(
                                          place.nameAr,
                                          style: const TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                      _StatusLabel(published: place.published, status: place.status, isAr: isAr),
                                    ],
                                  ),
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(start: 48),
                                    child: Text(
                                      '${place.nameEn} · ${_areaLabel(place.areaId)} · ${place.category}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Wrap(
                                    children: [
                                      TextButton(onPressed: () => _view(place), child: Text(isAr ? 'عرض' : 'View')),
                                      TextButton(onPressed: _busy ? null : () => _edit(place), child: Text(isAr ? 'تعديل' : 'Edit')),
                                      if (!place.published)
                                        TextButton(
                                          onPressed: _busy ? null : () => _setPublished(place, published: true),
                                          child: Text(isAr ? 'نشر' : 'Publish'),
                                        )
                                      else
                                        TextButton(
                                          onPressed: _busy ? null : () => _setPublished(place, published: false),
                                          child: Text(isAr ? 'إلغاء النشر' : 'Unpublish'),
                                        ),
                                      TextButton(
                                        onPressed: _busy ? null : () => _delete(place),
                                        child: Text(isAr ? 'حذف' : 'Delete'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          Material(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Text(isAr
                      ? '${filtered.isEmpty ? 0 : start + 1}–${start + visible.length} من ${filtered.length}'
                      : '${filtered.isEmpty ? 0 : start + 1}–${start + visible.length} of ${filtered.length}'),
                  const Spacer(),
                  IconButton(
                    onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('${page + 1} / $pageCount'),
                  IconButton(
                    onPressed: page + 1 < pageCount ? () => setState(() => _page = page + 1) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterMenu({
    required String value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: DropdownButton<String>(
          value: value,
          items: items,
          onChanged: onChanged,
          underline: const SizedBox.shrink(),
        ),
      ),
    );
  }
}

class _CountCard extends StatelessWidget {
  const _CountCard({
    required this.title,
    required this.published,
    required this.pending,
    required this.isAr,
  });

  final String title;
  final int published;
  final int pending;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 168,
      margin: const EdgeInsetsDirectional.only(end: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(isAr ? 'منشور $published · بانتظار $pending' : 'Published $published · Pending $pending'),
        ],
      ),
    );
  }
}

class _StatusLabel extends StatelessWidget {
  const _StatusLabel({required this.published, required this.status, required this.isAr});

  final bool published;
  final String status;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final label = published
        ? (isAr ? 'منشور' : 'Published')
        : status == 'review'
            ? (isAr ? 'بانتظار' : 'Pending')
            : status;
    return Text(label, style: const TextStyle(fontWeight: FontWeight.w600));
  }
}

class _PlaceEditor extends StatefulWidget {
  const _PlaceEditor({required this.place, required this.areas});

  final _PlaceRow? place;
  final List<_AreaChoice> areas;

  @override
  State<_PlaceEditor> createState() => _PlaceEditorState();
}

class _PlaceEditorState extends State<_PlaceEditor> {
  final _mapController = MapController();
  late final TextEditingController _nameAr;
  late final TextEditingController _nameEn;
  late final TextEditingController _category;
  late final TextEditingController _lat;
  late final TextEditingController _lng;
  late String _areaId;
  late bool _published;
  late LatLng _point;
  var _moved = false;

  @override
  void initState() {
    super.initState();
    final place = widget.place;
    _nameAr = TextEditingController(text: place?.nameAr ?? '');
    _nameEn = TextEditingController(text: place?.nameEn ?? '');
    _category = TextEditingController(text: place?.category ?? '');
    _areaId = place?.areaId ?? (widget.areas.isEmpty ? '' : widget.areas.first.id);
    _published = place?.published ?? false;
    _point = place == null ? _centerFor(_areaId) : LatLng(place.lat, place.lng);
    _lat = TextEditingController(text: '${_point.latitude}');
    _lng = TextEditingController(text: '${_point.longitude}');
    _moved = place != null;
  }

  @override
  void dispose() {
    _nameAr.dispose();
    _nameEn.dispose();
    _category.dispose();
    _lat.dispose();
    _lng.dispose();
    super.dispose();
  }

  void _setPoint(LatLng point, {bool fromFields = false}) {
    setState(() {
      _point = point;
      _moved = true;
    });
    if (!fromFields) {
      _lat.text = '${point.latitude}';
      _lng.text = '${point.longitude}';
    }
    _mapController.move(point, 16);
  }

  void _applyTypedCoordinates() {
    final parts = '${_lat.text} ${_lng.text}'.split(RegExp(r'[, ]+')).where((part) => part.isNotEmpty).toList();
    if (parts.length < 2) return;
    final lat = double.tryParse(parts[0]);
    final lng = double.tryParse(parts[1]);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) return;
    _setPoint(LatLng(lat, lng), fromFields: true);
  }

  LatLng _centerFor(String areaId) {
    for (final area in widget.areas) {
      if (area.id == areaId) return area.center;
    }
    return const LatLng(32.37, 44.66);
  }

  void _selectArea(String areaId) {
    setState(() => _areaId = areaId);
    if (_moved) return;
    final center = _centerFor(areaId);
    setState(() => _point = center);
    _mapController.move(center, 15);
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return AlertDialog(
      title: Text(widget.place == null ? (isAr ? 'إضافة مكان' : 'Add place') : (isAr ? 'تعديل مكان' : 'Edit place')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: _nameAr, decoration: InputDecoration(labelText: isAr ? 'الاسم بالعربية' : 'Arabic name')),
              TextField(controller: _nameEn, decoration: InputDecoration(labelText: isAr ? 'الاسم بالإنجليزية' : 'English name')),
              TextField(controller: _category, decoration: InputDecoration(labelText: isAr ? 'التصنيف' : 'Category')),
              const SizedBox(height: 8),
              DropdownButton<String>(
                value: widget.areas.any((area) => area.id == _areaId) ? _areaId : null,
                isExpanded: true,
                hint: Text(isAr ? 'منطقة الخدمة' : 'Service area'),
                items: [
                  for (final area in widget.areas)
                    DropdownMenuItem(value: area.id, child: Text(area.label)),
                ],
                onChanged: (value) {
                  if (value != null) _selectArea(value);
                },
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 360,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AppMap(
                    mapController: _mapController,
                    center: _point,
                    zoom: 15,
                    onTap: (_, point) => _setPoint(point),
                    markers: [
                      Marker(
                        point: _point,
                        width: 36,
                        height: 36,
                        alignment: Alignment.bottomCenter,
                        child: const Icon(Icons.place, color: Color(0xFFB91C1C), size: 36),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _lat,
                decoration: InputDecoration(labelText: isAr ? 'خط العرض' : 'Latitude'),
                onChanged: (_) => _applyTypedCoordinates(),
              ),
              TextField(
                controller: _lng,
                decoration: InputDecoration(labelText: isAr ? 'خط الطول' : 'Longitude'),
                onChanged: (_) => _applyTypedCoordinates(),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => Clipboard.setData(ClipboardData(text: '${_point.latitude}, ${_point.longitude}')),
                  child: Text(isAr ? 'نسخ الإحداثيات' : 'Copy coordinates'),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(isAr ? 'منشور للزبائن' : 'Published for customers'),
                value: _published,
                onChanged: (value) => setState(() => _published = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(isAr ? 'إلغاء' : 'Cancel')),
        FilledButton(
          onPressed: () {
            final nameAr = _nameAr.text.trim();
            if (nameAr.isEmpty || _areaId.isEmpty) return;
            Navigator.pop(
              context,
              _PlaceDraft(
                nameAr: nameAr,
                nameEn: _nameEn.text.trim(),
                category: _category.text.trim(),
                areaId: _areaId,
                point: _point,
                published: _published,
              ),
            );
          },
          child: Text(isAr ? 'حفظ' : 'Save'),
        ),
      ],
    );
  }
}

class _PlaceDraft {
  const _PlaceDraft({
    required this.nameAr,
    required this.nameEn,
    required this.category,
    required this.areaId,
    required this.point,
    required this.published,
  });

  final String nameAr;
  final String nameEn;
  final String category;
  final String areaId;
  final LatLng point;
  final bool published;
}

class _AreaChoice {
  const _AreaChoice(
    this.id,
    this.label,
    this.center, {
    this.provinceId = '',
    this.radiusKm = 12,
    this.boundary = const [],
  });

  final String id;
  final String label;
  final LatLng center;
  final String provinceId;
  final double radiusKm;
  final List<LatLng> boundary;
}

class _AreaTotals {
  var published = 0;
  var pending = 0;
}

class _PlaceRow {
  const _PlaceRow({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.category,
    required this.areaId,
    required this.status,
    required this.published,
    required this.lat,
    required this.lng,
    required this.aliases,
    required this.source,
    this.importBatchId = '',
  });

  factory _PlaceRow.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final aliases = data['aliases'];
    return _PlaceRow(
      id: doc.id,
      nameAr: '${data['nameAr'] ?? ''}',
      nameEn: '${data['nameEn'] ?? ''}',
      category: '${data['category'] ?? ''}',
      areaId: '${data['areaId'] ?? ''}',
      status: '${data['status'] ?? ''}',
      published: data['published'] == true,
      lat: (data['lat'] as num?)?.toDouble() ?? 0,
      lng: (data['lng'] as num?)?.toDouble() ?? 0,
      aliases: aliases is List ? [for (final item in aliases) '$item'] : const [],
      source: '${data['source'] ?? ''}',
      importBatchId: '${data['importBatchId'] ?? ''}',
    );
  }

  factory _PlaceRow.fromJson(Map<String, dynamic> json) {
    final aliases = json['aliases'];
    return _PlaceRow(
      id: '${json['id'] ?? ''}',
      nameAr: '${json['nameAr'] ?? ''}',
      nameEn: '${json['nameEn'] ?? ''}',
      category: '${json['category'] ?? ''}',
      areaId: '${json['areaId'] ?? ''}',
      status: '${json['status'] ?? ''}',
      published: json['published'] == true,
      lat: (json['lat'] as num?)?.toDouble() ?? 0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0,
      aliases: aliases is List ? [for (final item in aliases) '$item'] : const [],
      source: '${json['source'] ?? ''}',
      importBatchId: '${json['importBatchId'] ?? ''}',
    );
  }

  final String id;
  final String nameAr;
  final String nameEn;
  final String category;
  final String areaId;
  final String status;
  final bool published;
  final double lat;
  final double lng;
  final List<String> aliases;
  final String source;
  final String importBatchId;

  Map<String, Object> toJson() => {
        'id': id,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'category': category,
        'areaId': areaId,
        'status': status,
        'published': published,
        'lat': lat,
        'lng': lng,
        'aliases': aliases,
        'source': source,
        'importBatchId': importBatchId,
      };

  _PlaceRow copyWith({bool? published, String? status}) {
    return _PlaceRow(
      id: id,
      nameAr: nameAr,
      nameEn: nameEn,
      category: category,
      areaId: areaId,
      status: status ?? this.status,
      published: published ?? this.published,
      lat: lat,
      lng: lng,
      aliases: aliases,
      source: source,
      importBatchId: importBatchId,
    );
  }
}

class _PlaceCache {
  static const _rowsKey = 'admin_places_rows_v1';
  static const _atKey = 'admin_places_synced_at_v1';

  static Future<List<_PlaceRow>> read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_rowsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map) _PlaceRow.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<DateTime?> syncedAt() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_atKey);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static Future<void> write(List<_PlaceRow> rows, {DateTime? at}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_rowsKey, jsonEncode([for (final row in rows) row.toJson()]));
    await prefs.setString(_atKey, (at ?? DateTime.now().toUtc()).toIso8601String());
  }
}
