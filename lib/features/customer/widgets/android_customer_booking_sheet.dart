import 'package:flutter/material.dart';
import 'package:hilla_ride/core/utils/native_mobile_platform.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/customer/widgets/saved_places_bar.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

/// Android customer booking card matching the confirm-ride mockup.
class AndroidCustomerBookingSheet extends StatelessWidget {
  const AndroidCustomerBookingSheet({
    super.key,
    required this.l10n,
    required this.districtId,
    required this.subDistrictId,
    required this.isArabic,
    required this.pickupLabel,
    required this.destinationLabel,
    required this.pickupLoading,
    required this.pickup,
    required this.destination,
    required this.onDistrictChanged,
    required this.onSubDistrictChanged,
    required this.onOpenPickupSearch,
    required this.onOpenDestinationSearch,
    required this.onPinPickup,
    required this.onUseCurrentLocation,
    required this.onPinDestination,
    required this.onSavedPlaceSelected,
    this.onBookRide,
    this.bookRideLoading = false,
  });

  final AppLocalizations l10n;
  final String districtId;
  final String? subDistrictId;
  final bool isArabic;
  final String? pickupLabel;
  final String? destinationLabel;
  final bool pickupLoading;
  final PlaceResult? pickup;
  final PlaceResult? destination;
  final ValueChanged<String?> onDistrictChanged;
  final ValueChanged<String?> onSubDistrictChanged;
  final VoidCallback? onOpenPickupSearch;
  final VoidCallback onOpenDestinationSearch;
  final VoidCallback onPinPickup;
  final VoidCallback onUseCurrentLocation;
  final VoidCallback onPinDestination;
  final ValueChanged<PlaceResult> onSavedPlaceSelected;
  final VoidCallback? onBookRide;
  final bool bookRideLoading;

  static bool get isSupported => isNativeMobileApp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasPickup = !pickupLoading && pickup != null;
    final hasDestination = destination != null;
    final canBook = hasPickup && hasDestination;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          var cap = MediaQuery.sizeOf(context).height * 0.42;
          if (constraints.maxHeight.isFinite && constraints.maxHeight < cap) {
            cap = constraints.maxHeight;
          }
          final listMax = cap > 88 ? cap - 72 : cap;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: listMax),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Text(
                    isArabic ? 'اطلب رحلتك' : 'Request your ride',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: const Color(0xFF1F2937),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _AndroidRegionFields(
                    districtId: districtId,
                    subDistrictId: subDistrictId,
                    isArabic: isArabic,
                    onDistrictChanged: onDistrictChanged,
                    onSubDistrictChanged: onSubDistrictChanged,
                  ),
                  const SizedBox(height: 14),
                  _AndroidLocationBlock(
                    label: l10n.pickup,
                    value: pickupLoading
                        ? l10n.locatingCurrentPosition
                        : pickupLabel,
                    hint: isArabic
                        ? 'اكتب موقع الانطلاق (مكان، شارع، معلم...)'
                        : 'Type a pickup (place, street, landmark...)',
                    loading: pickupLoading,
                    filled: hasPickup,
                    markerColor: const Color(0xFF1F8A70),
                    onSearch: pickupLoading ? null : onOpenPickupSearch,
                    onMarkerTap: pickupLoading ? null : onPinPickup,
                    linkIcon: Icons.my_location_outlined,
                    linkLabel: isArabic
                        ? 'تحديد من موقعي الحالي'
                        : 'Use my current location',
                    onLink: pickupLoading ? null : onUseCurrentLocation,
                  ),
                  const SizedBox(height: 10),
                  _AndroidLocationBlock(
                    label: l10n.destination,
                    value: destinationLabel,
                    hint: isArabic
                        ? 'حرّك الخريطة لتحديد نقطة الوصول'
                        : 'Type a destination (place, street, landmark...)',
                    loading: false,
                    filled: hasDestination,
                    markerColor: const Color(0xFFE11D48),
                    onSearch: onOpenDestinationSearch,
                    fieldTrailing: SavedPlacesButton(
                      onPlaceSelected: onSavedPlaceSelected,
                    ),
                    linkIcon: Icons.map_outlined,
                    linkLabel: isArabic ? 'تحديد من الخريطة' : 'Choose on the map',
                    onLink: onPinDestination,
                  ),
                    ],
                  ),
                ),
              ),
              if (onBookRide != null) ...[
                const SizedBox(height: 8),
                FilledButton(
                      onPressed:
                          canBook && !bookRideLoading ? onBookRide : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0E6B56),
                        disabledBackgroundColor:
                            const Color(0xFF0E6B56).withValues(alpha: 0.4),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(28),
                        ),
                      ),
                      child: bookRideLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  l10n.bookRideConfirmButton,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(Icons.electric_rickshaw_outlined, size: 22),
                              ],
                            ),
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _AndroidLocationBlock extends StatelessWidget {
  const _AndroidLocationBlock({
    required this.label,
    required this.value,
    required this.hint,
    required this.loading,
    required this.filled,
    required this.markerColor,
    required this.onSearch,
    this.fieldTrailing,
    required this.linkIcon,
    required this.linkLabel,
    required this.onLink,
    this.onMarkerTap,
  });

  final String label;
  final String? value;
  final String hint;
  final bool loading;
  final bool filled;
  final Color markerColor;
  final VoidCallback? onSearch;
  final Widget? fieldTrailing;
  final IconData linkIcon;
  final String linkLabel;
  final VoidCallback? onLink;
  final VoidCallback? onMarkerTap;

  @override
  Widget build(BuildContext context) {
    final trimmed = value?.trim();
    final display = (trimmed != null && trimmed.isNotEmpty) ? trimmed : hint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            InkWell(
              onTap: onMarkerTap,
              child: Icon(Icons.location_on, size: 18, color: markerColor),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1F2937),
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  onTap: onSearch,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            display,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.start,
                            style: TextStyle(
                              color: filled
                                  ? const Color(0xFF1F2937)
                                  : const Color(0xFF9CA3AF),
                              fontWeight:
                                  filled ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                        ),
                        const Icon(Icons.search, color: Color(0xFF9CA3AF)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            ?fieldTrailing,
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: onLink,
            icon: Icon(linkIcon, size: 18),
            label: Text(linkLabel),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF0E6B56),
              padding: const EdgeInsets.symmetric(horizontal: 2),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ),
      ],
    );
  }
}

class _AndroidRegionFields extends StatefulWidget {
  const _AndroidRegionFields({
    required this.districtId,
    required this.subDistrictId,
    required this.isArabic,
    required this.onDistrictChanged,
    required this.onSubDistrictChanged,
  });

  final String districtId;
  final String? subDistrictId;
  final bool isArabic;
  final ValueChanged<String?> onDistrictChanged;
  final ValueChanged<String?> onSubDistrictChanged;

  @override
  State<_AndroidRegionFields> createState() => _AndroidRegionFieldsState();
}

class _AndroidRegionFieldsState extends State<_AndroidRegionFields> {
  late String _provinceId = _resolveProvinceId(widget.districtId);

  String _resolveProvinceId(String districtId) {
    final owning =
        ServiceAreaCatalog.instance.provinceIdForDistrict(districtId);
    if (owning != null && owning.isNotEmpty) return owning;
    final provinces = ServiceAreaCatalog.instance.customerProvinces;
    return provinces.isNotEmpty ? provinces.first.id : '';
  }

  @override
  void didUpdateWidget(_AndroidRegionFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.districtId == widget.districtId) return;
    final owning =
        ServiceAreaCatalog.instance.provinceIdForDistrict(widget.districtId);
    if (owning != null && owning.isNotEmpty && owning != _provinceId) {
      setState(() => _provinceId = owning);
    }
  }

  void _onProvinceChanged(String? provinceId) {
    if (provinceId == null || provinceId == _provinceId) return;
    final districts =
        ServiceAreaCatalog.instance.customerDistrictsForProvince(provinceId);
    setState(() => _provinceId = provinceId);
    widget.onDistrictChanged(districts.isNotEmpty ? districts.first.id : null);
  }

  String _effectiveDistrictId(String districtId, String? subDistrictId) {
    if (subDistrictId == null || subDistrictId.isEmpty) return districtId;
    for (final district in BabilRegions.customerDistricts) {
      if (district.subDistricts.any((sub) => sub.id == subDistrictId)) {
        return district.id;
      }
    }
    return districtId;
  }

  List<BabilDistrict> _districtOptions() {
    final effectiveDistrictId =
        _effectiveDistrictId(widget.districtId, widget.subDistrictId);
    final options =
        ServiceAreaCatalog.instance.customerDistrictsForProvince(_provinceId);
    if (effectiveDistrictId.isEmpty ||
        options.any((district) => district.id == effectiveDistrictId)) {
      return options;
    }
    final known = BabilRegions.districtById(effectiveDistrictId);
    if (known.id.isEmpty) return options;
    return [known, ...options];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final catalog = ServiceAreaCatalog.instance;
    final provinces = catalog.customerProvinces;
    final effectiveDistrictId =
        _effectiveDistrictId(widget.districtId, widget.subDistrictId);
    final districtsInProvince = _districtOptions();
    final district = districtsInProvince.firstWhere(
      (d) => d.id == effectiveDistrictId,
      orElse: () => BabilRegions.districtById(effectiveDistrictId),
    );
    final provinceValue =
        provinces.any((p) => p.id == _provinceId) ? _provinceId : null;
    final districtValue = districtsInProvince.any((d) => d.id == effectiveDistrictId)
        ? effectiveDistrictId
        : (districtsInProvince.isNotEmpty ? districtsInProvince.first.id : null);
    final subIds = district.subDistricts.map((s) => s.id).toSet();
    final subValue = (widget.subDistrictId != null &&
            subIds.contains(widget.subDistrictId))
        ? widget.subDistrictId
        : null;

    return Row(
      children: [
        Expanded(
          child: _SelectCard(
          label: l10n.governorateLabel,
          value: provinceValue,
          hint: l10n.governorateLabel,
          items: provinces
              .map(
                (p) => DropdownMenuItem(
                  value: p.id,
                  child: Text(
                    widget.isArabic ? p.nameAr : p.nameEn,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: provinces.length > 1 ? _onProvinceChanged : null,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SelectCard(
          label: l10n.districtLabel,
          value: districtValue,
          hint: l10n.districtLabel,
          items: districtsInProvince
              .map(
                (d) => DropdownMenuItem(
                  value: d.id,
                  child: Text(
                    widget.isArabic ? d.nameAr : d.nameEn,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: widget.onDistrictChanged,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SelectCard(
          label: l10n.areaLabel,
          value: subValue,
          hint: l10n.selectSubDistrictHint,
          items: district.subDistricts
              .map(
                (s) => DropdownMenuItem(
                  value: s.id,
                  child: Text(
                    widget.isArabic ? s.nameAr : s.nameEn,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: widget.onSubDistrictChanged,
          ),
        ),
      ],
    );
  }
}

class _SelectCard extends StatelessWidget {
  const _SelectCard({
    required this.label,
    required this.value,
    required this.hint,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final String hint;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF4FBFA),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD7EFE8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.location_on, size: 14, color: Color(0xFF1F8A70)),
              const SizedBox(width: 2),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF6B7280),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              isDense: true,
              value: value,
              hint: Text(
                hint,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF9CA3AF),
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Color(0xFF1F8A70),
                size: 18,
              ),
              style: const TextStyle(
                color: Color(0xFF1F2937),
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
