import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:hilla_ride/core/services/place_import_review.dart';
import 'package:hilla_ride/core/widgets/app_map.dart';
import 'package:latlong2/latlong.dart';

enum ImportReviewAction { save, publishSelected, publishValid }

class ImportReviewResult {
  const ImportReviewResult({required this.rows, required this.action});

  final List<ImportReviewRow> rows;
  final ImportReviewAction action;
}

class AdminPlaceImportReview extends StatefulWidget {
  const AdminPlaceImportReview({
    super.key,
    required this.rows,
    required this.existing,
    required this.areaLabel,
    required this.areaCenter,
    required this.areaRadiusKm,
    required this.boundary,
  });

  final List<ImportReviewRow> rows;
  final List<ImportExistingPlace> existing;
  final String areaLabel;
  final LatLng areaCenter;
  final double areaRadiusKm;
  final List<LatLng> boundary;

  @override
  State<AdminPlaceImportReview> createState() => _AdminPlaceImportReviewState();
}

class _AdminPlaceImportReviewState extends State<AdminPlaceImportReview> {
  final _map = MapController();
  int? _highlight;
  var _zoom = 12.0;
  var _showExisting = false;
  late ImportReviewSummary _summary;

  @override
  void initState() {
    super.initState();
    _summary = _reclassify(reset: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
  }

  ImportReviewSummary _reclassify({bool reset = false}) {
    return classifyImportRows(
      widget.rows,
      existing: widget.existing,
      areaCenter: widget.areaCenter,
      areaRadiusKm: widget.areaRadiusKm,
      areaBoundary: widget.boundary.isEmpty ? null : widget.boundary,
      resetSelection: reset,
    );
  }

  void _fit() {
    final points = [
      for (final row in widget.rows)
        if (row.lat != null && row.lng != null) LatLng(row.lat!, row.lng!),
      ...widget.boundary,
    ];
    if (points.isEmpty) return;
    var minLat = points.first.latitude;
    var maxLat = minLat;
    var minLng = points.first.longitude;
    var maxLng = minLng;
    for (final point in points) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng)),
        padding: const EdgeInsets.all(32),
      ),
    );
  }

  Color _color(ImportRowStatus status) {
    switch (status) {
      case ImportRowStatus.valid:
        return const Color(0xFF1B8A3A);
      case ImportRowStatus.duplicate:
      case ImportRowStatus.reversed:
        return const Color(0xFFE07A00);
      case ImportRowStatus.outside:
      case ImportRowStatus.invalid:
        return const Color(0xFFC62828);
    }
  }

  List<Marker> _markers() {
    final located = [
      for (final row in widget.rows)
        if (row.lat != null && row.lng != null) row,
    ];
    final existing = _showExisting
        ? [
            for (final place in widget.existing.where((place) {
              final areaId = widget.rows.isEmpty ? '' : widget.rows.first.areaId;
              return areaId.isEmpty || place.areaId == areaId;
            }).take(400))
              Marker(
                point: LatLng(place.lat, place.lng),
                width: 12,
                height: 12,
                child: const DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xFF1565C0), shape: BoxShape.circle),
                ),
              ),
          ]
        : const <Marker>[];
    if (located.length <= 250 || _zoom >= 15) {
      return [
        ...existing,
        for (final row in located) _marker(row),
      ];
    }
    final cell = _zoom < 11 ? 0.05 : _zoom < 13 ? 0.02 : 0.008;
    final groups = <String, List<ImportReviewRow>>{};
    for (final row in located) {
      final key = '${(row.lat! / cell).floor()}|${(row.lng! / cell).floor()}';
      groups.putIfAbsent(key, () => []).add(row);
    }
    return [
      ...existing,
      for (final group in groups.values)
        if (group.length == 1)
          _marker(group.first)
        else
          Marker(
            point: LatLng(group.first.lat!, group.first.lng!),
            width: 36,
            height: 36,
            child: GestureDetector(
              onTap: () => _focus(group.first),
              child: CircleAvatar(
                backgroundColor: _color(group.first.status),
                child: Text('${group.length}', style: const TextStyle(color: Colors.white, fontSize: 12)),
              ),
            ),
          ),
    ];
  }

  Marker _marker(ImportReviewRow row) {
    final selected = _highlight == row.index;
    return Marker(
      point: LatLng(row.lat!, row.lng!),
      width: selected ? 22 : 16,
      height: selected ? 22 : 16,
      child: GestureDetector(
        onTap: () => _focus(row),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _color(row.status),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: selected ? 3 : 1),
          ),
        ),
      ),
    );
  }

  void _focus(ImportReviewRow row) {
    setState(() => _highlight = row.index);
    if (row.lat != null && row.lng != null) {
      _map.move(LatLng(row.lat!, row.lng!), 16);
    }
  }

  Future<void> _edit(ImportReviewRow row) async {
    final nameAr = TextEditingController(text: row.nameAr);
    final nameEn = TextEditingController(text: row.nameEn);
    final category = TextEditingController(text: row.category);
    final coords = TextEditingController(
      text: row.lat == null || row.lng == null ? '' : '${row.lat}, ${row.lng}',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تعديل المكان'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameAr, decoration: const InputDecoration(labelText: 'الاسم')),
            TextField(controller: nameEn, decoration: const InputDecoration(labelText: 'English name')),
            TextField(controller: category, decoration: const InputDecoration(labelText: 'التصنيف')),
            TextField(
              controller: coords,
              decoration: const InputDecoration(labelText: 'خط العرض، خط الطول'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (saved == true) {
      final parts = coords.text.split(RegExp(r'[, ]+')).where((part) => part.isNotEmpty).toList();
      row.nameAr = nameAr.text.trim();
      row.nameEn = nameEn.text.trim();
      row.category = category.text.trim();
      if (parts.length >= 2) {
        row.lat = double.tryParse(parts[0]);
        row.lng = double.tryParse(parts[1]);
      }
      setState(() => _summary = _reclassify());
    }
    nameAr.dispose();
    nameEn.dispose();
    category.dispose();
    coords.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final located = widget.rows.where((row) => row.lat != null && row.lng != null).toList();
    final center = located.isEmpty
        ? const LatLng(32.37, 44.66)
        : LatLng(located.first.lat!, located.first.lng!);
    return Scaffold(
      appBar: AppBar(
        title: Text('مراجعة الاستيراد · ${widget.areaLabel}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              ImportReviewResult(rows: widget.rows, action: ImportReviewAction.save),
            ),
            child: const Text('حفظ للمراجعة لاحقاً'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _chip('الكل ${summary.total}'),
                _chip('صالحة ${summary.valid}', const Color(0xFF1B8A3A)),
                _chip('مكررة ${summary.duplicates}', const Color(0xFFE07A00)),
                _chip('خارج المنطقة ${summary.outside}', const Color(0xFFC62828)),
                _chip('غير صالحة ${summary.invalid}', const Color(0xFFC62828)),
                _chip('إحداثيات مقلوبة ${summary.reversed}', const Color(0xFFE07A00)),
                FilterChip(
                  label: const Text('الأماكن المنشورة'),
                  selected: _showExisting,
                  onSelected: (value) => setState(() => _showExisting = value),
                ),
                TextButton(
                  onPressed: () {
                    for (final row in widget.rows) {
                      row.selected = row.status == ImportRowStatus.valid;
                    }
                    setState(() {});
                  },
                  child: const Text('تحديد الصالح'),
                ),
                TextButton(
                  onPressed: () {
                    for (final row in widget.rows) {
                      row.selected = false;
                    }
                    setState(() {});
                  },
                  child: const Text('إلغاء التحديد'),
                ),
                FilledButton(
                  onPressed: widget.rows.any((row) => row.selected && row.status != ImportRowStatus.invalid && row.status != ImportRowStatus.outside)
                      ? () => Navigator.pop(
                            context,
                            ImportReviewResult(rows: widget.rows, action: ImportReviewAction.publishSelected),
                          )
                      : null,
                  child: const Text('اعتماد المحدد'),
                ),
                FilledButton(
                  onPressed: summary.valid == 0
                      ? null
                      : () => Navigator.pop(
                            context,
                            ImportReviewResult(rows: widget.rows, action: ImportReviewAction.publishValid),
                          ),
                  child: Text('اعتماد كل الصالح (${summary.valid})'),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(
                    context,
                    ImportReviewResult(rows: widget.rows, action: ImportReviewAction.save),
                  ),
                  child: const Text('حفظ بدون نشر'),
                ),
                TextButton(
                  onPressed: () {
                    widget.rows.removeWhere((row) => row.selected);
                    setState(() => _summary = _reclassify());
                  },
                  child: const Text('رفض المحدد'),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AppMap(
                  mapController: _map,
                  center: center,
                  zoom: _zoom,
                  polylines: [
                    if (widget.boundary.length >= 3)
                      Polyline(points: widget.boundary, color: const Color(0xFF1565C0), strokeWidth: 2),
                  ],
                  markers: _markers(),
                  onTap: (_, point) {
                    final index = _highlight;
                    if (index == null) return;
                    for (final row in widget.rows) {
                      if (row.index != index) continue;
                      row.lat = point.latitude;
                      row.lng = point.longitude;
                    }
                    setState(() => _summary = _reclassify());
                  },
                  onMapReady: _fit,
                  onPositionChanged: (camera, _) {
                    if ((camera.zoom - _zoom).abs() < 0.4) return;
                    setState(() => _zoom = camera.zoom);
                  },
                ),
              ),
            ),
          ),
          if (_highlight != null)
            Builder(
              builder: (context) {
                final matches = widget.rows.where((row) => row.index == _highlight);
                if (matches.isEmpty) return const SizedBox.shrink();
                final row = matches.first;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    '${row.nameAr} · ${row.lat}, ${row.lng} · ${row.category} · ${widget.areaLabel} · ${row.status.name} · ${row.selected ? 'محدد للاعتماد' : 'غير محدد'}',
                    maxLines: 2,
                  ),
                );
              },
            ),
          SizedBox(
            height: 220,
            child: ListView.builder(
              itemCount: widget.rows.length,
              itemBuilder: (context, index) {
                final row = widget.rows[index];
                final coords = row.lat == null || row.lng == null
                    ? 'بدون إحداثيات'
                    : '${row.lat}, ${row.lng}';
                return ListTile(
                  selected: _highlight == row.index,
                  dense: true,
                  leading: Checkbox(
                    value: row.selected,
                    onChanged: row.status == ImportRowStatus.invalid || row.status == ImportRowStatus.outside
                        ? null
                        : (value) => setState(() => row.selected = value == true),
                  ),
                  title: Text(row.nameAr.isEmpty ? 'بدون اسم' : row.nameAr),
                  subtitle: Text('${row.status.name} · $coords · ${row.category}'),
                  onTap: () => _focus(row),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'نسخ الإحداثيات',
                        onPressed: row.lat == null
                            ? null
                            : () => Clipboard.setData(ClipboardData(text: '${row.lat}, ${row.lng}')),
                        icon: const Icon(Icons.copy, size: 18),
                      ),
                      IconButton(
                        onPressed: () => _edit(row),
                        icon: const Icon(Icons.edit, size: 18),
                      ),
                      IconButton(
                        onPressed: () => setState(() {
                          widget.rows.removeAt(index);
                          _summary = _reclassify();
                        }),
                        icon: const Icon(Icons.delete_outline, size: 18),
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

  Widget _chip(String label, [Color? color]) {
    return Chip(
      label: Text(label),
      backgroundColor: color?.withValues(alpha: 0.15),
      visualDensity: VisualDensity.compact,
    );
  }
}
