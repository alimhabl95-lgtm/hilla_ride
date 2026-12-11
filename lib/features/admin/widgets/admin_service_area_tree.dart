import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:latlong2/latlong.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/admin/screens/admin_area_boundary_editor_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_places_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_service_areas_panel.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Iraq → governorate → district → subdistrict, with a switch on every level.
class AdminServiceAreaTree extends StatefulWidget {
  const AdminServiceAreaTree({super.key});

  @override
  State<AdminServiceAreaTree> createState() => _AdminServiceAreaTreeState();
}

class _AdminServiceAreaTreeState extends State<AdminServiceAreaTree> {
  final _searchCtrl = TextEditingController();
  final _expanded = <String>{'country:iq', 'province:babil'};
  var _query = '';
  var _filter = 'all';
  var _seeding = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _hits(String ar, String en) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return false;
    return ar.toLowerCase().contains(q) || en.toLowerCase().contains(q);
  }

  bool _statusVisible(bool active) {
    if (_filter == 'active') return active;
    if (_filter == 'inactive') return !active;
    return true;
  }

  Future<void> _setStatus({
    required String kind,
    required String id,
    required bool enabled,
  }) async {
    await context.read<AppState>().serviceAreaService.setAreaStatus(
          kind: kind,
          id: id,
          status: enabled ? ServiceAreaStatus.active : ServiceAreaStatus.inactive,
          cascade: !enabled,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final areas = context.read<AppState>().serviceAreaService;

    return StreamBuilder<List<ServiceCountry>>(
      stream: areas.watchCountries(),
      builder: (context, countrySnap) {
        return StreamBuilder<List<ServiceProvince>>(
          stream: areas.watchProvinces(),
          builder: (context, provinceSnap) {
            return StreamBuilder<List<ServiceDistrict>>(
              stream: areas.watchDistricts(),
              builder: (context, districtSnap) {
                return StreamBuilder<List<ServiceSubDistrict>>(
                  stream: areas.watchSubDistricts(),
                  builder: (context, subSnap) {
                    final countries = countrySnap.data ?? const <ServiceCountry>[];
                    final provinces = [...?provinceSnap.data]
                      ..sort((a, b) => a.nameAr.compareTo(b.nameAr));
                    final districts = districtSnap.data ?? const <ServiceDistrict>[];
                    final subs = subSnap.data ?? const <ServiceSubDistrict>[];
                    final iraq = countries.where((c) => c.id == 'iq').toList();
                    final country = iraq.isEmpty ? null : iraq.first;

                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(
                          isAr ? 'إدارة مناطق الخدمة' : 'Service areas',
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isAr
                              ? 'المناطق المفعلة فقط تظهر للزبون والسائق. إيقاف منطقة يوقف الحجز الجديد داخلها دون إلغاء المشاوير الجارية.'
                              : 'Only enabled areas appear in the apps. Turning an area off blocks new bookings inside it. Trips already underway finish normally.',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: const Color(0xFF6B7280),
                              ),
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FilledButton.icon(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const AdminPlacesScreen(),
                                ),
                              );
                            },
                            icon: const Icon(Icons.place_outlined),
                            label: Text(isAr ? 'إدارة الأماكن' : 'Places'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (value) => setState(() => _query = value),
                          decoration: InputDecoration(
                            hintText: isAr ? 'بحث عن محافظة أو قضاء أو ناحية' : 'Search areas',
                            prefixIcon: const Icon(Icons.search),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SegmentedButton<String>(
                          segments: [
                            ButtonSegment(value: 'all', label: Text(isAr ? 'الكل' : 'All')),
                            ButtonSegment(value: 'active', label: Text(isAr ? 'مفعلة' : 'Active')),
                            ButtonSegment(value: 'inactive', label: Text(isAr ? 'متوقفة' : 'Inactive')),
                          ],
                          selected: {_filter},
                          onSelectionChanged: (value) => setState(() => _filter = value.first),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _seeding
                                  ? null
                                  : () async {
                                      setState(() => _seeding = true);
                                      try {
                                        await areas.seedDefaults();
                                        if (!context.mounted) return;
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              isAr
                                                  ? 'أُضيفت المناطق الناقصة كمتوقفة دون تغيير المناطق المعتمدة'
                                                  : 'Missing areas were added as inactive. Approved areas were left unchanged.',
                                            ),
                                          ),
                                        );
                                      } catch (e) {
                                        if (!context.mounted) return;
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('$e')),
                                        );
                                      } finally {
                                        if (mounted) setState(() => _seeding = false);
                                      }
                                    },
                              icon: const Icon(Icons.download_outlined),
                              label: Text(isAr ? 'تحميل مناطق العراق' : 'Load Iraq areas'),
                            ),
                            TextButton(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const Scaffold(
                                      body: SafeArea(child: AdminServiceAreasPanel()),
                                    ),
                                  ),
                                );
                              },
                              child: Text(isAr ? 'إعدادات متقدمة' : 'Advanced settings'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (country == null)
                          const LinearProgressIndicator()
                        else
                          _CountryCard(
                            country: country,
                            provinces: provinces,
                            districts: districts,
                            subs: subs,
                            expanded: _expanded,
                            isAr: isAr,
                            visible: (active, names) =>
                                (_query.trim().isEmpty && _statusVisible(active)) ||
                                names.any((n) => _hits(n.ar, n.en)),
                            matches: _hits,
                            onToggleExpanded: (key) => setState(() {
                              if (_expanded.contains(key)) {
                                _expanded.remove(key);
                              } else {
                                _expanded.add(key);
                              }
                            }),
                            onStatus: _setStatus,
                          ),
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _Name {
  const _Name(this.ar, this.en);
  final String ar;
  final String en;
}

class _CountryCard extends StatelessWidget {
  const _CountryCard({
    required this.country,
    required this.provinces,
    required this.districts,
    required this.subs,
    required this.expanded,
    required this.isAr,
    required this.visible,
    required this.matches,
    required this.onToggleExpanded,
    required this.onStatus,
  });

  final ServiceCountry country;
  final List<ServiceProvince> provinces;
  final List<ServiceDistrict> districts;
  final List<ServiceSubDistrict> subs;
  final Set<String> expanded;
  final bool isAr;
  final bool Function(bool active, List<_Name> names) visible;
  final bool Function(String ar, String en) matches;
  final ValueChanged<String> onToggleExpanded;
  final Future<void> Function({
    required String kind,
    required String id,
    required bool enabled,
  }) onStatus;

  @override
  Widget build(BuildContext context) {
    final open = expanded.contains('country:${country.id}');
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isAr ? country.nameAr : country.nameEn,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                ),
                _StatusChip(active: country.isActive, isAr: isAr),
                IconButton(
                  tooltip: isAr ? 'تعديل' : 'Edit',
                  onPressed: () => _editCountry(context, country, isAr),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: isAr ? 'إضافة محافظة' : 'Add governorate',
                  onPressed: () => _addProvince(context, country.id, isAr),
                  icon: const Icon(Icons.add),
                ),
                Switch(
                  value: country.isActive,
                  onChanged: (value) => onStatus(
                    kind: 'country',
                    id: country.id,
                    enabled: value,
                  ),
                ),
                IconButton(
                  onPressed: () => onToggleExpanded('country:${country.id}'),
                  icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                ),
              ],
            ),
            if (open)
              for (final province in provinces.where((p) => p.countryId == country.id))
                if (visible(province.isActive, [
                  _Name(province.nameAr, province.nameEn),
                  for (final d in districts.where((d) => d.provinceId == province.id))
                    _Name(d.nameAr, d.nameEn),
                ]) ||
                    matches(province.nameAr, province.nameEn))
                  _ProvinceBlock(
                    province: province,
                    parentActive: country.isActive,
                    districts: districts.where((d) => d.provinceId == province.id).toList(),
                    subs: subs,
                    expanded: expanded,
                    isAr: isAr,
                    matches: matches,
                    filterActive: visible,
                    onToggleExpanded: onToggleExpanded,
                    onStatus: onStatus,
                  ),
          ],
        ),
      ),
    );
  }
}

class _ProvinceBlock extends StatelessWidget {
  const _ProvinceBlock({
    required this.province,
    required this.parentActive,
    required this.districts,
    required this.subs,
    required this.expanded,
    required this.isAr,
    required this.matches,
    required this.filterActive,
    required this.onToggleExpanded,
    required this.onStatus,
  });

  final ServiceProvince province;
  final bool parentActive;
  final List<ServiceDistrict> districts;
  final List<ServiceSubDistrict> subs;
  final Set<String> expanded;
  final bool isAr;
  final bool Function(String ar, String en) matches;
  final bool Function(bool active, List<_Name> names) filterActive;
  final ValueChanged<String> onToggleExpanded;
  final Future<void> Function({
    required String kind,
    required String id,
    required bool enabled,
  }) onStatus;

  @override
  Widget build(BuildContext context) {
    final key = 'province:${province.id}';
    final open = expanded.contains(key);
    final shownDistricts = districts.where((d) {
      final names = [
        _Name(d.nameAr, d.nameEn),
        for (final s in subs.where((s) => s.districtId == d.id)) _Name(s.nameAr, s.nameEn),
      ];
      return filterActive(d.isActive && province.isActive && parentActive, names) ||
          matches(d.nameAr, d.nameEn) ||
          matches(province.nameAr, province.nameEn);
    }).toList();
    if (!matches(province.nameAr, province.nameEn) &&
        shownDistricts.isEmpty &&
        !filterActive(province.isActive, [_Name(province.nameAr, province.nameEn)])) {
      return const SizedBox.shrink();
    }
    return Column(
      children: [
        const Divider(height: 1),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(
            isAr ? province.nameAr : province.nameEn,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: parentActive
              ? null
              : Text(isAr ? 'متوقفة لأن العراق متوقف' : 'Off because Iraq is off'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StatusChip(active: province.isActive && parentActive, isAr: isAr),
              IconButton(
                tooltip: isAr ? 'تعديل' : 'Edit',
                onPressed: () => _editProvince(context, province, isAr),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: isAr ? 'إضافة قضاء' : 'Add district',
                onPressed: () => _addDistrict(context, province, isAr),
                icon: const Icon(Icons.add),
              ),
              Switch(
                value: province.isActive,
                onChanged: (value) => onStatus(
                  kind: 'province',
                  id: province.id,
                  enabled: value,
                ),
              ),
              IconButton(
                onPressed: () => onToggleExpanded(key),
                icon: Icon(open ? Icons.expand_less : Icons.expand_more),
              ),
            ],
          ),
        ),
        if (open)
          for (final district in shownDistricts)
            _DistrictBlock(
              district: district,
              parentActive: parentActive && province.isActive,
              subs: subs.where((s) => s.districtId == district.id).toList(),
              expanded: expanded,
              isAr: isAr,
              matches: matches,
              onToggleExpanded: onToggleExpanded,
              onStatus: onStatus,
            ),
      ],
    );
  }
}

class _DistrictBlock extends StatelessWidget {
  const _DistrictBlock({
    required this.district,
    required this.parentActive,
    required this.subs,
    required this.expanded,
    required this.isAr,
    required this.matches,
    required this.onToggleExpanded,
    required this.onStatus,
  });

  final ServiceDistrict district;
  final bool parentActive;
  final List<ServiceSubDistrict> subs;
  final Set<String> expanded;
  final bool isAr;
  final bool Function(String ar, String en) matches;
  final ValueChanged<String> onToggleExpanded;
  final Future<void> Function({
    required String kind,
    required String id,
    required bool enabled,
  }) onStatus;

  @override
  Widget build(BuildContext context) {
    final key = 'district:${district.id}';
    final open = expanded.contains(key);
    final shown = subs.where((s) {
      if (matches(district.nameAr, district.nameEn) || matches(s.nameAr, s.nameEn)) {
        return true;
      }
      final effective = s.isActive && district.isActive && parentActive;
      return effective || !s.isActive;
    }).toList();
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16),
      child: Column(
        children: [
          ListTile(
            dense: true,
            title: Text(isAr ? district.nameAr : district.nameEn),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StatusChip(active: district.isActive && parentActive, isAr: isAr),
                IconButton(
                  tooltip: isAr ? 'تعديل' : 'Edit',
                  onPressed: () => _editDistrict(context, district, isAr),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: isAr ? 'إضافة ناحية' : 'Add subdistrict',
                  onPressed: () => _addSub(context, district, isAr),
                  icon: const Icon(Icons.add),
                ),
                Switch(
                  value: district.isActive,
                  onChanged: (value) => onStatus(
                    kind: 'district',
                    id: district.id,
                    enabled: value,
                  ),
                ),
                IconButton(
                  onPressed: () => onToggleExpanded(key),
                  icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                ),
              ],
            ),
          ),
          if (open)
            for (final sub in shown)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16),
                child: ListTile(
                  dense: true,
                  title: Text(isAr ? sub.nameAr : sub.nameEn),
                  subtitle: !parentActive || !district.isActive
                      ? Text(isAr ? 'متوقفة بسبب المنطقة الأعلى' : 'Off because a parent area is off')
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: isAr ? 'تعديل' : 'Edit',
                        onPressed: () => _editSub(context, sub, isAr),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: isAr ? 'حدود المنطقة' : 'Edit boundary',
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AdminAreaBoundaryEditorScreen(
                                subDistrict: sub,
                                isAr: isAr,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.polyline_outlined),
                      ),
                      Switch(
                        value: sub.isActive,
                        onChanged: (value) => onStatus(
                          kind: 'subDistrict',
                          id: sub.id,
                          enabled: value,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

Future<({String ar, String en})?> _askNames(
  BuildContext context, {
  required bool isAr,
  String nameAr = '',
  String nameEn = '',
}) async {
  final arCtrl = TextEditingController(text: nameAr);
  final enCtrl = TextEditingController(text: nameEn);
  final result = await showDialog<({String ar, String en})>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(isAr ? 'الاسم بالعربية والإنجليزية' : 'Arabic and English name'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: arCtrl,
            decoration: InputDecoration(labelText: isAr ? 'الاسم العربي' : 'Arabic name'),
          ),
          TextField(
            controller: enCtrl,
            decoration: InputDecoration(labelText: isAr ? 'الاسم الإنجليزي' : 'English name'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(isAr ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final ar = arCtrl.text.trim();
            final en = enCtrl.text.trim();
            if (ar.isEmpty || en.isEmpty) return;
            Navigator.pop(context, (ar: ar, en: en));
          },
          child: Text(isAr ? 'حفظ' : 'Save'),
        ),
      ],
    ),
  );
  arCtrl.dispose();
  enCtrl.dispose();
  return result;
}

String _areaId(String nameEn) {
  final slug = nameEn.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  final trimmed = slug.replaceAll(RegExp(r'^_+|_+$'), '');
  if (trimmed.isEmpty) return 'area_${DateTime.now().millisecondsSinceEpoch}';
  return trimmed;
}

Future<void> _editCountry(BuildContext context, ServiceCountry country, bool isAr) async {
  final names = await _askNames(context, isAr: isAr, nameAr: country.nameAr, nameEn: country.nameEn);
  if (names == null || !context.mounted) return;
  await context.read<AppState>().serviceAreaService.saveCountry(
        ServiceCountry(
          id: country.id,
          nameAr: names.ar,
          nameEn: names.en,
          code: country.code,
          currency: country.currency,
          status: country.status,
        ),
      );
}

Future<void> _addProvince(BuildContext context, String countryId, bool isAr) async {
  final names = await _askNames(context, isAr: isAr);
  if (names == null || !context.mounted) return;
  await context.read<AppState>().serviceAreaService.saveProvince(
        ServiceProvince(
          id: _areaId(names.en),
          countryId: countryId,
          nameAr: names.ar,
          nameEn: names.en,
          customerVisible: false,
          status: ServiceAreaStatus.inactive,
        ),
      );
}

Future<void> _editProvince(BuildContext context, ServiceProvince province, bool isAr) async {
  final names = await _askNames(context, isAr: isAr, nameAr: province.nameAr, nameEn: province.nameEn);
  if (names == null || !context.mounted) return;
  await context.read<AppState>().serviceAreaService.saveProvince(
        ServiceProvince(
          id: province.id,
          countryId: province.countryId,
          nameAr: names.ar,
          nameEn: names.en,
          customerVisible: province.customerVisible,
          status: province.status,
        ),
      );
}

Future<void> _addDistrict(BuildContext context, ServiceProvince province, bool isAr) async {
  final names = await _askNames(context, isAr: isAr);
  if (names == null || !context.mounted) return;
  await context.read<AppState>().serviceAreaService.saveDistrict(
        ServiceDistrict(
          id: _areaId(names.en),
          provinceId: province.id,
          countryId: province.countryId,
          nameAr: names.ar,
          nameEn: names.en,
          customerVisible: false,
          status: ServiceAreaStatus.inactive,
        ),
      );
}

Future<void> _editDistrict(BuildContext context, ServiceDistrict district, bool isAr) async {
  final names = await _askNames(context, isAr: isAr, nameAr: district.nameAr, nameEn: district.nameEn);
  if (names == null || !context.mounted) return;
  await context.read<AppState>().serviceAreaService.saveDistrict(
        ServiceDistrict(
          id: district.id,
          provinceId: district.provinceId,
          countryId: district.countryId,
          nameAr: names.ar,
          nameEn: names.en,
          customerVisible: district.customerVisible,
          status: district.status,
        ),
      );
}

Future<void> _addSub(BuildContext context, ServiceDistrict district, bool isAr) async {
  final names = await _askNames(context, isAr: isAr);
  if (names == null || !context.mounted) return;
  await context.read<AppState>().serviceAreaService.saveSubDistrict(
        ServiceSubDistrict(
          id: _areaId(names.en),
          districtId: district.id,
          provinceId: district.provinceId,
          countryId: district.countryId,
          nameAr: names.ar,
          nameEn: names.en,
          center: const LatLng(33.3, 44.4),
          searchRadiusKm: 18,
          status: ServiceAreaStatus.inactive,
        ),
      );
}

Future<void> _editSub(BuildContext context, ServiceSubDistrict sub, bool isAr) async {
  final names = await _askNames(context, isAr: isAr, nameAr: sub.nameAr, nameEn: sub.nameEn);
  if (names == null || !context.mounted) return;
  await context.read<AppState>().serviceAreaService.saveSubDistrict(
        ServiceSubDistrict(
          id: sub.id,
          districtId: sub.districtId,
          provinceId: sub.provinceId,
          countryId: sub.countryId,
          nameAr: names.ar,
          nameEn: names.en,
          center: sub.center,
          searchRadiusKm: sub.searchRadiusKm,
          boundary: sub.boundary,
          status: sub.status,
          services: sub.services,
          commissionPercent: sub.commissionPercent,
          useGlobalCommission: sub.useGlobalCommission,
          pricing: sub.pricing,
          operatingHours: sub.operatingHours,
        ),
      );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.active, required this.isAr});

  final bool active;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: active ? const Color(0xFFE7F6EF) : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        active ? (isAr ? 'مفعلة' : 'On') : (isAr ? 'متوقفة' : 'Off'),
        style: TextStyle(
          color: active ? const Color(0xFF0E8C7B) : const Color(0xFF6B7280),
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}
