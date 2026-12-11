import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

class AdminPlacesScreen extends StatefulWidget {
  const AdminPlacesScreen({super.key});

  @override
  State<AdminPlacesScreen> createState() => _AdminPlacesScreenState();
}

class _AdminPlacesScreenState extends State<AdminPlacesScreen> {
  final _search = TextEditingController();
  var _area = 'all';
  var _status = 'all';
  var _busy = false;
  var _places = <QueryDocumentSnapshot<Map<String, dynamic>>>[];

  static const _areas = {
    'shumali': 'الشوملي',
    'madhatiyah': 'المدحتية',
    'qasim': 'القاسم',
    'hashimiya_center': 'الهاشمية',
    'siyahi': 'السياحي',
  };

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final snap = await FirebaseFirestore.instance.collection('places').limit(1200).get();
    if (!mounted) return;
    setState(() => _places = snap.docs);
  }

  Future<void> _call(String name, [Map<String, Object?> data = const {}]) async {
    setState(() => _busy = true);
    try {
      final result = await FirebaseFunctions.instance.httpsCallable(name).call(data);
      if (!mounted) return;
      final payload = Map<String, dynamic>.from(result.data as Map? ?? {});
      final duplicates = payload['duplicates'];
      if (duplicates is List && duplicates.isNotEmpty && data['confirmDuplicate'] != true) {
        final names = duplicates.map((item) => '${(item as Map)['nameAr'] ?? ''}').join('، ');
        final confirm = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Possible duplicate'),
            content: Text(names),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save anyway')),
            ],
          ),
        );
        if (confirm == true && mounted) {
          await _call(name, {...data, 'confirmDuplicate': true});
        }
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved')),
      );
      await _reload();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> get _visible {
    final query = _search.text.trim().toLowerCase();
    return _places.where((doc) {
      final data = doc.data();
      if (_area != 'all' && data['areaId'] != _area) return false;
      if (_status != 'all' && '${data['status']}' != _status) return false;
      if (query.isEmpty) return true;
      final blob = '${data['nameAr']} ${data['nameEn']} ${data['category']}'.toLowerCase();
      return blob.contains(query);
    }).toList();
  }

  Map<String, Object?> _placePayload(
    QueryDocumentSnapshot<Map<String, dynamic>> doc, {
    required bool published,
    String? status,
  }) {
    final data = doc.data();
    return {
      'id': doc.id,
      'nameAr': data['nameAr'],
      'nameEn': data['nameEn'],
      'category': data['category'],
      'lat': data['lat'],
      'lng': data['lng'],
      'areaId': data['areaId'],
      'aliases': data['aliases'] ?? const [],
      'source': data['source'] ?? 'admin',
      'published': published,
      if (status != null) 'status': status,
    };
  }

  Future<void> _edit(QueryDocumentSnapshot<Map<String, dynamic>>? doc) async {
    final data = doc?.data() ?? const <String, dynamic>{};
    final nameAr = TextEditingController(text: '${data['nameAr'] ?? ''}');
    final nameEn = TextEditingController(text: '${data['nameEn'] ?? ''}');
    final category = TextEditingController(text: '${data['category'] ?? ''}');
    final lat = TextEditingController(text: '${data['lat'] ?? ''}');
    final lng = TextEditingController(text: '${data['lng'] ?? ''}');
    var areaId = '${data['areaId'] ?? 'qasim'}';
    var published = data['published'] == true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(doc == null ? 'Add place' : 'Edit place'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameAr, decoration: const InputDecoration(labelText: 'Arabic name')),
                TextField(controller: nameEn, decoration: const InputDecoration(labelText: 'English name')),
                TextField(controller: category, decoration: const InputDecoration(labelText: 'Category')),
                TextField(controller: lat, decoration: const InputDecoration(labelText: 'Latitude')),
                TextField(controller: lng, decoration: const InputDecoration(labelText: 'Longitude')),
                DropdownButton<String>(
                  value: areaId,
                  isExpanded: true,
                  items: [
                    for (final entry in _areas.entries)
                      DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (value) => setLocal(() => areaId = value ?? areaId),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Published'),
                  value: published,
                  onChanged: (value) => setLocal(() => published = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final payload = <String, Object?>{
      if (doc != null) 'id': doc.id,
      'nameAr': nameAr.text.trim(),
      'nameEn': nameEn.text.trim(),
      'category': category.text.trim(),
      'lat': double.tryParse(lat.text.trim()),
      'lng': double.tryParse(lng.text.trim()),
      'areaId': areaId,
      'published': published,
      'aliases': data['aliases'] ?? const [],
    };
    await _call('adminSavePlace', payload);
  }

  List<Map<String, Object?>> _parseImport(String text) {
    final trimmed = text.trim();
    if (trimmed.startsWith('[')) {
      final decoded = jsonDecode(trimmed);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((item) => Map<String, Object?>.from(item))
          .toList();
    }
    final lines = trimmed
        .split(RegExp(r'\r?\n'))
        .where((line) => line.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) return const [];
    final headers = lines.first.split(',').map((item) => item.trim()).toList();
    return [
      for (final line in lines.skip(1))
        {
          for (var i = 0; i < headers.length && i < line.split(',').length; i++)
            headers[i]: line.split(',')[i].trim(),
        },
    ];
  }

  Future<void> _importText() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import JSON or CSV'),
        content: TextField(
          controller: controller,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'nameAr,lat,lng,areaId\nالهاشمية,32.37,44.65,hashimiya_center',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Queue for review'),
          ),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final records = _parseImport(text);
    if (records.isEmpty) return;
    await _call('adminImportPlaces', {'records': records});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final visible = _visible;
    final published = _places.where((doc) => doc.data()['published'] == true).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'إدارة الأماكن' : 'Places'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              isAr
                  ? 'المنشورة $published من ${_places.length}. السجلات غير المراجعة تبقى مخفية عن الزبون.'
                  : '$published published of ${_places.length}. Unreviewed records stay hidden from customers.',
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy ? null : () => _call('adminSeedPlaces'),
                  child: Text(isAr ? 'استيراد قاعدة الأماكن' : 'Import place database'),
                ),
                FilledButton.tonal(
                  onPressed: _busy ? null : () => _call('adminPublishAreaBoundaries'),
                  child: Text(isAr ? 'نشر حدود المناطق' : 'Publish area boundaries'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : _importText,
                  child: Text(isAr ? 'استيراد JSON' : 'Import JSON'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _edit(null),
                  child: Text(isAr ? 'إضافة مكان' : 'Add place'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: isAr ? 'بحث' : 'Search',
                prefixIcon: const Icon(Icons.search),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButton<String>(
                    value: _area,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل المناطق' : 'All areas')),
                      for (final entry in _areas.entries)
                        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                    ],
                    onChanged: (value) => setState(() => _area = value ?? 'all'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButton<String>(
                    value: _status,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(value: 'all', child: Text(isAr ? 'كل الحالات' : 'All statuses')),
                      DropdownMenuItem(value: 'published', child: Text(isAr ? 'منشور' : 'Published')),
                      DropdownMenuItem(value: 'review', child: Text(isAr ? 'مراجعة' : 'Review')),
                      DropdownMenuItem(value: 'rejected', child: Text(isAr ? 'مرفوض' : 'Rejected')),
                      DropdownMenuItem(value: 'inactive', child: Text(isAr ? 'متوقف' : 'Inactive')),
                    ],
                    onChanged: (value) => setState(() => _status = value ?? 'all'),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final doc = visible[index];
                final data = doc.data();
                return ListTile(
                  title: Text('${data['nameAr'] ?? ''}'),
                  subtitle: Text('${_areas[data['areaId']] ?? data['areaId']} · ${data['status']} · ${data['category'] ?? ''}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (data['published'] != true)
                        IconButton(
                          tooltip: isAr ? 'نشر' : 'Publish',
                          onPressed: _busy
                              ? null
                              : () => _call('adminSavePlace', _placePayload(doc, published: true)),
                          icon: const Icon(Icons.publish),
                        ),
                      IconButton(
                        tooltip: isAr ? 'إيقاف' : 'Deactivate',
                        onPressed: _busy
                            ? null
                            : () => _call('adminSavePlace', _placePayload(doc, published: false, status: 'inactive')),
                        icon: const Icon(Icons.visibility_off_outlined),
                      ),
                      IconButton(
                        onPressed: _busy ? null : () => _edit(doc),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
