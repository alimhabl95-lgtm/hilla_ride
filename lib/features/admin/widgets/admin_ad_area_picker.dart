import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';

class AdminAdAreaSelection {
  const AdminAdAreaSelection({
    required this.allActiveAreas,
    required this.provinces,
    required this.districts,
    required this.areas,
  });

  final bool allActiveAreas;
  final Set<String> provinces;
  final Set<String> districts;
  final Set<String> areas;
}

/// Active service areas only, grouped governorate → district → subdistrict.
class AdminAdAreaPicker extends StatefulWidget {
  const AdminAdAreaPicker({
    super.key,
    required this.selection,
    required this.onChanged,
  });

  final AdminAdAreaSelection selection;
  final ValueChanged<AdminAdAreaSelection> onChanged;

  @override
  State<AdminAdAreaPicker> createState() => _AdminAdAreaPickerState();
}

class _AdminAdAreaPickerState extends State<AdminAdAreaPicker> {
  final _search = TextEditingController();
  final _open = <String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(String query, String ar, String en) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    return ar.toLowerCase().contains(q) || en.toLowerCase().contains(q);
  }

  void _emit(AdminAdAreaSelection next) => widget.onChanged(next);

  void _selectAll(bool value) {
    _emit(AdminAdAreaSelection(
      allActiveAreas: value,
      provinces: value ? const {} : widget.selection.provinces,
      districts: value ? const {} : widget.selection.districts,
      areas: value ? const {} : widget.selection.areas,
    ));
  }

  bool _provinceOn(ServiceProvince province, ServiceAreaCatalog catalog) {
    if (widget.selection.allActiveAreas) return true;
    return widget.selection.provinces.contains(province.id);
  }

  bool _districtOn(ServiceDistrict district) {
    if (widget.selection.allActiveAreas) return true;
    if (widget.selection.provinces.contains(district.provinceId)) return true;
    return widget.selection.districts.contains(district.id);
  }

  bool _areaOn(ServiceSubDistrict area, ServiceDistrict district) {
    if (_districtOn(district)) return true;
    return widget.selection.areas.contains(area.id);
  }

  void _toggleProvince(ServiceProvince province, bool selected, ServiceAreaCatalog catalog) {
    final nextP = {...widget.selection.provinces};
    final nextD = {...widget.selection.districts};
    final nextA = {...widget.selection.areas};
    if (widget.selection.allActiveAreas && !selected) {
      _materialize(catalog, skipProvince: province.id);
      return;
    }
    if (selected) {
      nextP.add(province.id);
      for (final district in catalog.activeDistrictsForProvince(province.id)) {
        nextD.remove(district.id);
        for (final area in catalog.activeSubsForDistrict(district.id)) {
          nextA.remove(area.id);
        }
      }
    } else {
      nextP.remove(province.id);
      for (final district in catalog.activeDistrictsForProvince(province.id)) {
        nextD.remove(district.id);
        for (final area in catalog.activeSubsForDistrict(district.id)) {
          nextA.remove(area.id);
        }
      }
    }
    _emit(AdminAdAreaSelection(
      allActiveAreas: false,
      provinces: nextP,
      districts: nextD,
      areas: nextA,
    ));
  }

  void _toggleDistrict(ServiceDistrict district, bool selected, ServiceAreaCatalog catalog) {
    if (widget.selection.allActiveAreas && !selected) {
      _materialize(catalog, skipDistrict: district.id);
      return;
    }
    final nextP = {...widget.selection.provinces}..remove(district.provinceId);
    final nextD = {...widget.selection.districts};
    final nextA = {...widget.selection.areas};
    final subs = catalog.activeSubsForDistrict(district.id);
    if (selected) {
      nextD.add(district.id);
      for (final area in subs) {
        nextA.remove(area.id);
      }
    } else {
      nextD.remove(district.id);
      for (final area in subs) {
        nextA.remove(area.id);
      }
    }
    _emit(AdminAdAreaSelection(
      allActiveAreas: false,
      provinces: nextP,
      districts: nextD,
      areas: nextA,
    ));
  }

  void _toggleArea(
    ServiceSubDistrict area,
    ServiceDistrict district,
    bool selected,
    ServiceAreaCatalog catalog,
  ) {
    if (widget.selection.allActiveAreas && !selected) {
      _materialize(catalog, skipArea: area.id);
      return;
    }
    final nextP = {...widget.selection.provinces}..remove(district.provinceId);
    final nextD = {...widget.selection.districts}..remove(district.id);
    final nextA = {...widget.selection.areas};
    if (_districtOn(district) && !widget.selection.areas.contains(area.id)) {
      for (final sibling in catalog.activeSubsForDistrict(district.id)) {
        if (sibling.id != area.id) nextA.add(sibling.id);
      }
    }
    if (selected) {
      nextA.add(area.id);
      final siblings = catalog.activeSubsForDistrict(district.id);
      if (siblings.isNotEmpty && siblings.every((item) => nextA.contains(item.id))) {
        nextD.add(district.id);
        for (final sibling in siblings) {
          nextA.remove(sibling.id);
        }
      }
    } else {
      nextA.remove(area.id);
    }
    _emit(AdminAdAreaSelection(
      allActiveAreas: false,
      provinces: nextP,
      districts: nextD,
      areas: nextA,
    ));
  }

  void _materialize(
    ServiceAreaCatalog catalog, {
    String? skipProvince,
    String? skipDistrict,
    String? skipArea,
  }) {
    final areas = <String>{};
    for (final province in catalog.activeProvinces) {
      if (province.id == skipProvince) continue;
      for (final district in catalog.activeDistrictsForProvince(province.id)) {
        if (district.id == skipDistrict) continue;
        for (final area in catalog.activeSubsForDistrict(district.id)) {
          if (area.id == skipArea) continue;
          areas.add(area.id);
        }
      }
    }
    _emit(AdminAdAreaSelection(
      allActiveAreas: false,
      provinces: const {},
      districts: const {},
      areas: areas,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ServiceAreaCatalog.instance,
      builder: (context, _) => _buildTree(context),
    );
  }

  Widget _buildTree(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final catalog = ServiceAreaCatalog.instance;
    final query = _search.text.trim();
    final provinces = catalog.activeProvinces.where((province) {
      if (_matches(query, province.nameAr, province.nameEn)) return true;
      for (final district in catalog.activeDistrictsForProvince(province.id)) {
        if (_matches(query, district.nameAr, district.nameEn)) return true;
        for (final area in catalog.activeSubsForDistrict(district.id)) {
          if (_matches(query, area.nameAr, area.nameEn)) return true;
        }
      }
      return false;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: isAr ? 'بحث في مناطق الخدمة النشطة' : 'Search active service areas',
          ),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: widget.selection.allActiveAreas,
          onChanged: (value) => _selectAll(value == true),
          title: Text(isAr ? 'كل مناطق الخدمة النشطة' : 'All active service areas'),
          subtitle: Text(
            isAr
                ? 'المناطق التي تُفعَّل لاحقاً تُضاف تلقائياً'
                : 'Areas activated later are included automatically',
          ),
        ),
        if (provinces.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(isAr ? 'لا توجد مناطق خدمة نشطة' : 'No active service areas'),
          ),
        for (final province in provinces)
          _ProvinceBlock(
            province: province,
            catalog: catalog,
            isAr: isAr,
            query: query,
            expanded: _open.contains(province.id) || query.isNotEmpty,
            checked: _provinceOn(province, catalog),
            districtOn: _districtOn,
            areaOn: _areaOn,
            matches: _matches,
            onToggleOpen: () => setState(() {
              if (!_open.add(province.id)) _open.remove(province.id);
            }),
            onProvince: (selected) => _toggleProvince(province, selected, catalog),
            onDistrict: (district, selected) => _toggleDistrict(district, selected, catalog),
            onArea: (area, district, selected) => _toggleArea(area, district, selected, catalog),
          ),
      ],
    );
  }
}

class _ProvinceBlock extends StatelessWidget {
  const _ProvinceBlock({
    required this.province,
    required this.catalog,
    required this.isAr,
    required this.query,
    required this.expanded,
    required this.checked,
    required this.districtOn,
    required this.areaOn,
    required this.matches,
    required this.onToggleOpen,
    required this.onProvince,
    required this.onDistrict,
    required this.onArea,
  });

  final ServiceProvince province;
  final ServiceAreaCatalog catalog;
  final bool isAr;
  final String query;
  final bool expanded;
  final bool checked;
  final bool Function(ServiceDistrict district) districtOn;
  final bool Function(ServiceSubDistrict area, ServiceDistrict district) areaOn;
  final bool Function(String query, String ar, String en) matches;
  final VoidCallback onToggleOpen;
  final ValueChanged<bool> onProvince;
  final void Function(ServiceDistrict district, bool selected) onDistrict;
  final void Function(ServiceSubDistrict area, ServiceDistrict district, bool selected) onArea;

  @override
  Widget build(BuildContext context) {
    final districts = catalog.activeDistrictsForProvince(province.id).where((district) {
      if (query.isEmpty || matches(query, province.nameAr, province.nameEn)) return true;
      if (matches(query, district.nameAr, district.nameEn)) return true;
      return catalog.activeSubsForDistrict(district.id).any(
            (area) => matches(query, area.nameAr, area.nameEn),
          );
    }).toList();
    return Column(
      children: [
        Row(
          children: [
            Checkbox(value: checked, onChanged: (value) => onProvince(value == true)),
            Expanded(
              child: InkWell(
                onTap: onToggleOpen,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    isAr ? province.nameAr : province.nameEn,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: onToggleOpen,
              icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            ),
          ],
        ),
        if (expanded)
          for (final district in districts)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 24),
              child: _DistrictBlock(
                district: district,
                catalog: catalog,
                isAr: isAr,
                query: query,
                checked: districtOn(district),
                areaOn: areaOn,
                matches: matches,
                onDistrict: (selected) => onDistrict(district, selected),
                onArea: (area, selected) => onArea(area, district, selected),
              ),
            ),
      ],
    );
  }
}

class _DistrictBlock extends StatelessWidget {
  const _DistrictBlock({
    required this.district,
    required this.catalog,
    required this.isAr,
    required this.query,
    required this.checked,
    required this.areaOn,
    required this.matches,
    required this.onDistrict,
    required this.onArea,
  });

  final ServiceDistrict district;
  final ServiceAreaCatalog catalog;
  final bool isAr;
  final String query;
  final bool checked;
  final bool Function(ServiceSubDistrict area, ServiceDistrict district) areaOn;
  final bool Function(String query, String ar, String en) matches;
  final ValueChanged<bool> onDistrict;
  final void Function(ServiceSubDistrict area, bool selected) onArea;

  @override
  Widget build(BuildContext context) {
    final areas = catalog.activeSubsForDistrict(district.id).where((area) {
      if (query.isEmpty || matches(query, district.nameAr, district.nameEn)) return true;
      return matches(query, area.nameAr, area.nameEn);
    }).toList();
    return Column(
      children: [
        Row(
          children: [
            Checkbox(value: checked, onChanged: (value) => onDistrict(value == true)),
            Expanded(child: Text(isAr ? district.nameAr : district.nameEn)),
          ],
        ),
        for (final area in areas)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 28),
            child: CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: areaOn(area, district),
              onChanged: (value) => onArea(area, value == true),
              title: Text(isAr ? area.nameAr : area.nameEn),
            ),
          ),
      ],
    );
  }
}
