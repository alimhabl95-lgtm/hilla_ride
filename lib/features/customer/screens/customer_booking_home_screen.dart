import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/region_search_context.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/ride_location_utils.dart';
import 'package:hilla_ride/features/auth/screens/app_shell.dart';
import 'package:hilla_ride/features/customer/screens/book_ride_screen.dart';
import 'package:hilla_ride/features/customer/screens/google_map_pin_picker_screen.dart';
import 'package:hilla_ride/features/customer/widgets/customer_daily_popup.dart';
import 'package:hilla_ride/features/customer/widgets/customer_dashboard_ads_bar.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

/// Customer home after login: offers, rewards, area, and one booking button.
class CustomerBookingHomeScreen extends StatefulWidget {
  const CustomerBookingHomeScreen({
    super.key,
    required this.user,
    this.activeRideId,
    this.onOpenCurrentRide,
  });

  final AppUser user;
  final String? activeRideId;
  final VoidCallback? onOpenCurrentRide;

  @override
  State<CustomerBookingHomeScreen> createState() =>
      _CustomerBookingHomeScreenState();
}

class _CustomerBookingHomeScreenState extends State<CustomerBookingHomeScreen> {
  static const _hashimiyaId = 'hashimiya';

  String? _subDistrictId;
  var _booking = false;

  @override
  void initState() {
    super.initState();
    ServiceAreaCatalog.instance.addListener(_onAreas);
    final last = widget.user.lastBookedSubDistrictId.trim();
    if (last.isNotEmpty) _subDistrictId = last;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppState>().pricingService.prefetchConfig(
            districtId: _districtId,
            subDistrictId: _subDistrictId,
          );
    });
  }

  @override
  void dispose() {
    ServiceAreaCatalog.instance.removeListener(_onAreas);
    super.dispose();
  }

  void _onAreas() {
    if (mounted) setState(() {});
  }

  String get _districtId {
    final catalog = ServiceAreaCatalog.instance;
    for (final district in catalog.activeDistrictsForProvince(null)) {
      if (district.id == _hashimiyaId) return district.id;
      if (district.nameAr.contains('الهاشمية')) return district.id;
    }
    return _hashimiyaId;
  }

  List<ServiceSubDistrict> get _subs {
    return ServiceAreaCatalog.instance
        .activeSubsForDistrict(_districtId)
        .where((sub) => sub.supportsRide)
        .toList();
  }

  RegionSearchContext get _region => RegionSearchContext(
        districtId: _districtId,
        subDistrictId: _subDistrictId,
      );

  Future<void> _book() async {
    final l10n = AppLocalizations.of(context)!;
    final subId = _subDistrictId?.trim() ?? '';
    if (subId.isEmpty || _booking) {
      if (subId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.selectSubDistrictRequired)),
        );
      }
      return;
    }

    setState(() => _booking = true);
    try {
      final region = _region;
      final pickup = await Navigator.of(context).push<PlaceResult>(
        MaterialPageRoute(
          builder: (_) => GoogleMapPinPickerScreen(
            title: l10n.pickup,
            confirmLabel: l10n.confirmPickupPoint,
            region: region,
            isPickup: true,
            centerOnGps: true,
            initialPoint: _subCenter(subId),
          ),
        ),
      );
      if (pickup == null || !mounted) return;

      final arrival = await Navigator.of(context).push<PlaceResult>(
        MaterialPageRoute(
          builder: (_) => GoogleMapPinPickerScreen(
            title: l10n.destination,
            confirmLabel: l10n.confirmArrivalPoint,
            region: region,
            isPickup: false,
            initialPoint: LatLng(pickup.latitude, pickup.longitude),
            keptMarker: LatLng(pickup.latitude, pickup.longitude),
          ),
        ),
      );
      if (arrival == null || !mounted) return;
      if (!RideLocationRules.areDistinctPlaces(pickup, arrival)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.pickupDestinationMustDiffer)),
        );
        return;
      }

      HapticFeedback.lightImpact();
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => BookRideScreen(
            user: widget.user,
            pickup: pickup,
            destination: arrival,
            districtId: _districtId,
            subDistrictId: subId,
          ),
        ),
      );
      if (!mounted) return;
      context.read<AppState>().pricingService.prefetchConfig(
            districtId: _districtId,
            subDistrictId: subId,
          );
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  LatLng? _subCenter(String subId) {
    final sub = BabilRegions.subDistrictById(_districtId, subId);
    if (sub.center.latitude == 0 && sub.center.longitude == 0) return null;
    return sub.center;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final subs = _subs;
    final selected = subs.any((sub) => sub.id == _subDistrictId)
        ? _subDistrictId
        : null;

    return Scaffold(
      backgroundColor: const Color(0xFFF7F8F6),
      body: Column(
        children: [
          const SafeArea(
            bottom: false,
            child: MobileFloatingChrome(role: UserRole.customer),
          ),
          Expanded(
            child: Stack(
              children: [
                ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    const CustomerDashboardAdsBar(),
                    if (widget.activeRideId != null &&
                        widget.onOpenCurrentRide != null) ...[
                      const SizedBox(height: 12),
                      _ActiveTripButton(
                        label: l10n.currentRideTitle,
                        onTap: widget.onOpenCurrentRide!,
                      ),
                    ],
                    const SizedBox(height: 12),
                    _AreaCard(
                      isAr: isAr,
                      governorate: isAr ? 'محافظة بابل' : 'Babil Governorate',
                      district: l10n.fixedCustomerDistrictLabel,
                      subs: subs,
                      selectedId: selected,
                      onChanged: (id) {
                        setState(() => _subDistrictId = id);
                        context.read<AppState>().pricingService.prefetchConfig(
                              districtId: _districtId,
                              subDistrictId: id,
                            );
                      },
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 64,
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _booking ? null : _book,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppBrandAssets.brandTealDark,
                          foregroundColor: Colors.white,
                          textStyle: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: _booking
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: Colors.white,
                                ),
                              )
                            : Text(l10n.bookRideConfirmButton),
                      ),
                    ),
                  ],
                ),
                CustomerDailyPopup(
                  userId: widget.user.uid,
                  districtId: widget.user.lastBookedDistrictId,
                  blocked: widget.activeRideId != null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AreaCard extends StatelessWidget {
  const _AreaCard({
    required this.isAr,
    required this.governorate,
    required this.district,
    required this.subs,
    required this.selectedId,
    required this.onChanged,
  });

  final bool isAr;
  final String governorate;
  final String district;
  final List<ServiceSubDistrict> subs;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          children: [
            _FixedRow(label: l10n.governorateLabel, value: governorate),
            _FixedRow(label: l10n.districtLabel, value: district),
            DropdownButtonFormField<String>(
              value: selectedId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.subDistrictLabel,
                border: InputBorder.none,
              ),
              hint: Text(l10n.selectSubDistrictHint),
              items: [
                for (final sub in subs)
                  DropdownMenuItem(
                    value: sub.id,
                    child: Text(isAr ? sub.nameAr : sub.nameEn),
                  ),
              ],
              onChanged: subs.isEmpty ? null : onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _FixedRow extends StatelessWidget {
  const _FixedRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppBrandAssets.brandMuted,
                  ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveTripButton extends StatelessWidget {
  const _ActiveTripButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppBrandAssets.brandTealDark,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.local_taxi, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}
