import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/services/approved_service_areas.dart';
import 'package:hilla_ride/core/services/customer_location_guard.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/region_search_context.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/ride_location_utils.dart';
import 'package:hilla_ride/features/auth/screens/app_shell.dart';
import 'package:hilla_ride/features/customer/screens/book_ride_screen.dart';
import 'package:hilla_ride/features/customer/screens/customer_saved_places_screen.dart';
import 'package:hilla_ride/features/customer/screens/google_map_pin_picker_screen.dart';
import 'package:hilla_ride/features/customer/widgets/commercial_ad_surfaces.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/features/customer/widgets/customer_daily_popup.dart';
import 'package:hilla_ride/features/customer/widgets/customer_dashboard_ads_bar.dart';
import 'package:hilla_ride/core/widgets/system_navigation_padding.dart';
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

class _CustomerBookingHomeScreenState extends State<CustomerBookingHomeScreen>
    with WidgetsBindingObserver {
  static const _hashimiyaId = 'hashimiya';

  String? _subDistrictId;
  var _manualArea = false;
  var _booking = false;
  var _locating = true;
  Future<void>? _locationTask;
  CustomerLocationFix _fix = const CustomerLocationFix(
    block: CustomerLocationBlock.none,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SavedPlaceNavigation.apply = _applySavedPlace;
    ServiceAreaCatalog.instance.addListener(_onAreas);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshLocation());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (SavedPlaceNavigation.apply == _applySavedPlace) {
      SavedPlaceNavigation.apply = null;
    }
    ServiceAreaCatalog.instance.removeListener(_onAreas);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshLocation();
  }

  Future<void> _refreshLocation() {
    final current = _locationTask;
    if (current != null) return current;
    final task = _readLocation();
    _locationTask = task;
    return task.whenComplete(() {
      if (identical(_locationTask, task)) _locationTask = null;
    });
  }

  Future<void> _readLocation() async {
    final fix = await CustomerLocationGuard.check(force: true);
    if (!mounted) return;
    setState(() {
      _fix = fix;
      _locating = false;
      if (fix.canBook && fix.area != null && !_manualArea) {
        _subDistrictId = fix.area!.id;
        context.read<AppState>().pricingService.prefetchConfig(
              districtId: _districtFor(fix.area!.id),
              subDistrictId: fix.area!.id,
            );
      }
    });
  }

  Future<void> _activateLocation() async {
    final permission = await Geolocator.checkPermission();
    if (_fix.block == CustomerLocationBlock.permissionDenied &&
        permission == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
      return;
    }
    if (_fix.block == CustomerLocationBlock.permissionDenied &&
        permission == LocationPermission.denied) {
      await Geolocator.requestPermission();
      await _refreshLocation();
      return;
    }
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled || _fix.block == CustomerLocationBlock.serviceDisabled) {
      await Geolocator.openLocationSettings();
      return;
    }
    await _refreshLocation();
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
    final catalog = ServiceAreaCatalog.instance;
    final list = catalog
        .activeSubsForDistrict(null)
        .where((sub) => sub.supportsRide)
        .toList();
    if (list.isNotEmpty) {
      list.sort((a, b) => a.nameAr.compareTo(b.nameAr));
      return list;
    }
    if (catalog.hasSynced) return list;
    return _seedSubsFromBabil();
  }

  List<ServiceSubDistrict> _seedSubsFromBabil() {
    final out = <ServiceSubDistrict>[];
    for (final district in BabilRegions.customerDistricts) {
      for (final sub in district.subDistricts) {
        out.add(
          ServiceSubDistrict(
            id: sub.id,
            districtId: district.id,
            provinceId: '',
            countryId: 'iq',
            nameAr: sub.nameAr,
            nameEn: sub.nameEn,
            center: sub.center,
            searchRadiusKm: sub.searchRadiusKm,
            boundary: sub.boundary,
            status: ServiceAreaStatus.active,
          ),
        );
      }
    }
    out.sort((a, b) => a.nameAr.compareTo(b.nameAr));
    return out;
  }

  String _districtFor(String subId) {
    for (final sub in _subs) {
      if (sub.id == subId && sub.districtId.isNotEmpty) return sub.districtId;
    }
    return _districtId;
  }

  Future<bool> _acceptDetectedArea(ApprovedArea area, bool isAr) async {
    final name = isAr ? area.nameAr : area.nameEn;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAr ? 'تم التحقق من موقعك' : 'Location checked'),
        content: Text(
          isAr
              ? 'موقعك الحالي ضمن $name. لا يمكن بدء الحجز في منطقة أخرى.'
              : 'You are currently in $name. A booking cannot start in a different area.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(isAr ? 'متابعة في $name' : 'Continue in $name'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _book() async {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    if (_booking) return;
    if (_fix.block == CustomerLocationBlock.serviceDisabled ||
        _fix.block == CustomerLocationBlock.permissionDenied) {
      await _activateLocation();
      return;
    }
    setState(() => _booking = true);
    try {
    final fix = await CustomerLocationGuard.check(force: true);
    if (!mounted) return;
    if (!fix.canBook || fix.area == null) {
      setState(() => _fix = fix);
      return;
    }
    var subId = _subs.any((sub) => sub.id == _subDistrictId)
        ? _subDistrictId!
        : fix.area!.id;
    if (subId != fix.area!.id) {
      final accepted = await _acceptDetectedArea(fix.area!, isAr);
      if (!mounted || !accepted) {
        setState(() => _fix = fix);
        return;
      }
      subId = fix.area!.id;
      _manualArea = false;
    }
    final districtId = _districtFor(subId);
    setState(() {
      _fix = fix;
      _subDistrictId = subId;
    });

    final region = RegionSearchContext(
      districtId: districtId,
      subDistrictId: subId,
    );
      final pickup = await Navigator.of(context).push<PlaceResult>(
        MaterialPageRoute(
          builder: (_) => GoogleMapPinPickerScreen(
            title: l10n.pickup,
            confirmLabel: l10n.confirmPickupPoint,
            region: region,
            isPickup: true,
            centerOnGps: true,
            initialPoint: fix.point ?? _subCenter(subId),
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
            districtId: districtId,
            subDistrictId: subId,
          ),
        ),
      );
      if (!mounted) return;
      context.read<AppState>().pricingService.prefetchConfig(
            districtId: districtId,
            subDistrictId: subId,
          );
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  void _applySavedPlace(SavedPlace place, {required bool asPickup}) {
    unawaited(_bookFromSaved(place, asPickup: asPickup));
  }

  Future<void> _bookFromSaved(
    SavedPlace place, {
    required bool asPickup,
  }) async {
    if (_booking) return;
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final subId = _subDistrictId;
    if (subId == null || subId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'اختر منطقة الانطلاق أولاً' : 'Choose a pickup area first',
          ),
        ),
      );
      return;
    }
    final saved = PlaceResult(
      label: place.label,
      latitude: place.latitude,
      longitude: place.longitude,
    );
    final point = LatLng(place.latitude, place.longitude);
    final districtId = _districtFor(subId);
    final catalog = ServiceAreaCatalog.instance;
    if (catalog.hasSynced) {
      final error = asPickup
          ? catalog.validateForNewRide(
              districtId: districtId,
              subDistrictId: subId,
              pickup: point,
            )
          : (catalog.isWithinAnyActiveArea(point) ? null : 'outside_area');
      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.searchOutsideRegion)),
        );
        return;
      }
    }
    setState(() => _booking = true);
    try {
      final region = RegionSearchContext(
        districtId: districtId,
        subDistrictId: subId,
      );
      var pickup = asPickup ? saved : null;
      var destination = asPickup ? null : saved;
      if (pickup == null) {
        pickup = await Navigator.of(context).push<PlaceResult>(
          MaterialPageRoute(
            builder: (_) => GoogleMapPinPickerScreen(
              title: l10n.pickup,
              confirmLabel: l10n.confirmPickupPoint,
              region: region,
              isPickup: true,
              centerOnGps: true,
              initialPoint: point,
            ),
          ),
        );
        if (pickup == null || !mounted) return;
      }
      if (destination == null) {
        destination = await Navigator.of(context).push<PlaceResult>(
          MaterialPageRoute(
            builder: (_) => GoogleMapPinPickerScreen(
              title: l10n.destination,
              confirmLabel: l10n.confirmArrivalPoint,
              region: region,
              isPickup: false,
              initialPoint: LatLng(pickup!.latitude, pickup.longitude),
              keptMarker: LatLng(pickup.latitude, pickup.longitude),
            ),
          ),
        );
        if (destination == null || !mounted) return;
      }
      if (!RideLocationRules.areDistinctPlaces(pickup, destination)) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.pickupDestinationMustDiffer)),
        );
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => BookRideScreen(
            user: widget.user,
            pickup: pickup!,
            destination: destination!,
            districtId: districtId,
            subDistrictId: subId,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  LatLng? _subCenter(String subId) {
    for (final sub in _subs) {
      if (sub.id == subId) {
        if (sub.center.latitude == 0 && sub.center.longitude == 0) return null;
        return sub.center;
      }
    }
    final sub = BabilRegions.subDistrictById(_districtFor(subId), subId);
    if (sub.center.latitude == 0 && sub.center.longitude == 0) return null;
    return sub.center;
  }

  String _provinceLabel(String? subId, bool isAr) {
    final districtId = _districtFor(subId ?? '');
    final catalog = ServiceAreaCatalog.instance;
    if (catalog.hasSynced) {
      final provinceId = catalog.provinceIdForDistrict(districtId) ?? '';
      if (provinceId.isNotEmpty) {
        final name = catalog.localizedProvinceName(provinceId, isAr: isAr);
        if (name.isNotEmpty && name != provinceId) return name;
      }
    }
    return isAr ? BabilRegions.provinceNameAr : BabilRegions.provinceNameEn;
  }

  static String _customerFirstName(String fullName) {
    final trimmed = fullName.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  String _districtLabel(String? subId, bool isAr, AppLocalizations l10n) {
    final districtId = subId == null ? _districtId : _districtFor(subId);
    final match = BabilRegions.districts.where((district) => district.id == districtId);
    if (match.isEmpty) return l10n.fixedCustomerDistrictLabel;
    return isAr ? match.first.nameAr : match.first.nameEn;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final subs = _subs;
    final selected = subs.any((sub) => sub.id == _subDistrictId)
        ? _subDistrictId
        : null;
    final canBook = !_locating && _fix.canBook;

    final province = _provinceLabel(selected, isAr);
    final bookingBlocked = widget.activeRideId != null || _booking;
    final firstName = _customerFirstName(widget.user.name);
    final greeting = firstName.isEmpty
        ? l10n.customerHomeGreetingGeneric
        : l10n.customerHomeGreeting(firstName);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarBrightness: Brightness.light,
        statusBarIconBrightness: Brightness.dark,
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
      backgroundColor: CustomerPalette.background,
      body: Column(
        children: [
          const SafeArea(
            bottom: false,
            child: MobileFloatingChrome(role: UserRole.customer),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          greeting,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: CustomerPalette.navy,
                              ),
                        ),
                      ),
                    ),
                    const CustomerDashboardAdsBar(navyCompact: true),
                    CommercialAdBanner(
                      userId: widget.user.uid,
                      districtId: _districtFor(selected ?? ''),
                      areaId: selected ?? '',
                    ),
                    if (widget.activeRideId != null &&
                        widget.onOpenCurrentRide != null) ...[
                      const SizedBox(height: 12),
                      _ActiveTripButton(
                        label: l10n.currentRideTitle,
                        onTap: widget.onOpenCurrentRide!,
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (_locating)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          isAr ? 'جاري تحديد موقعك…' : 'Finding your location…',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (!_locating && !canBook)
                      _LocationBlock(
                        isAr: isAr,
                        locating: false,
                        fix: _fix,
                        onRetry: _activateLocation,
                      ),
                    if (subs.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _AreaCard(
                        isAr: isAr,
                        governorate: province,
                        district: _districtLabel(selected, isAr, l10n),
                        subs: subs,
                        selectedId: selected,
                        detectedName: isAr
                            ? (_fix.area?.nameAr ?? '')
                            : (_fix.area?.nameEn ?? ''),
                        onChanged: (id) {
                          setState(() {
                            _manualArea = true;
                            _subDistrictId = id;
                          });
                          context.read<AppState>().pricingService.prefetchConfig(
                                districtId: _districtFor(id),
                                subDistrictId: id,
                              );
                        },
                        onUseLocation: () {
                          setState(() => _manualArea = false);
                          unawaited(_refreshLocation());
                        },
                      ),
                    ],
                  ],
                  ),
                ),
                Align(
                  alignment: Alignment.topCenter,
                  child: CustomerDailyPopup(
                  userId: widget.user.uid,
                  districtId: widget.user.lastBookedDistrictId,
                  blocked: bookingBlocked,
                ),
                ),
                Align(
                  alignment: Alignment.topCenter,
                  child: CommercialAdPopup(
                  userId: widget.user.uid,
                  districtId: _districtFor(selected ?? ''),
                  areaId: selected ?? '',
                  blocked: bookingBlocked,
                ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              8 + SystemNavigationPadding.inset(context),
            ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _booking ? null : _book,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: CustomerPalette.orange,
                    disabledBackgroundColor: CustomerPalette.orange.withValues(alpha: 0.55),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    textStyle: const TextStyle(
                      fontSize: 20,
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
          ),
        ],
      ),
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
    required this.detectedName,
    required this.onChanged,
    required this.onUseLocation,
  });

  final bool isAr;
  final String governorate;
  final String district;
  final List<ServiceSubDistrict> subs;
  final String? selectedId;
  final String detectedName;
  final ValueChanged<String> onChanged;
  final VoidCallback onUseLocation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: CustomerPalette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: CustomerPalette.cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
        child: Column(
          children: [
            if (governorate.isNotEmpty)
              _FixedRow(label: l10n.governorateLabel, value: governorate),
            _FixedRow(label: l10n.districtLabel, value: district),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 88,
                    child: Text(
                      l10n.subDistrictLabel,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: CustomerPalette.textSecondary,
                          ),
                    ),
                  ),
                  Expanded(
                    child: DropdownButton<String>(
                      value: selectedId,
                      isExpanded: true,
                      items: [
                        for (final sub in subs)
                          DropdownMenuItem(
                            value: sub.id,
                            child: Text(isAr ? sub.nameAr : sub.nameEn),
                          ),
                      ],
                      onChanged: (id) {
                        if (id != null) onChanged(id);
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (detectedName.trim().isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  isAr ? 'موقعك الحالي: $detectedName' : 'Current location: $detectedName',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            TextButton(
              onPressed: onUseLocation,
              child: Text(isAr ? 'تحديد المنطقة حسب موقعي' : 'Select this area from my location'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationBlock extends StatelessWidget {
  const _LocationBlock({
    required this.isAr,
    required this.locating,
    required this.fix,
    required this.onRetry,
  });

  final bool isAr;
  final bool locating;
  final CustomerLocationFix fix;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (locating) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final copy = _copy(l10n);
    return Material(
      color: CustomerPalette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: CustomerPalette.cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              copy.$1,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              copy.$2,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => onRetry(),
              child: Text(copy.$3),
            ),
          ],
        ),
      ),
    );
  }

  (String, String, String) _copy(AppLocalizations l10n) {
    switch (fix.block) {
      case CustomerLocationBlock.serviceDisabled:
        return isAr
            ? (
                'خدمة الموقع متوقفة',
                'يرجى تشغيل خدمة الموقع ثم العودة إلى التطبيق.',
                'تفعيل الموقع',
              )
            : (
                'Location is turned off',
                'Turn on location services, then return to the app.',
                'تفعيل الموقع',
              );
      case CustomerLocationBlock.permissionDenied:
        return isAr
            ? (
                'يلزم السماح بالموقع',
                l10n.locationPermissionDenied,
                'تفعيل الموقع',
              )
            : (
                'Location permission is required',
                l10n.locationPermissionDenied,
                'تفعيل الموقع',
              );
      case CustomerLocationBlock.inaccurate:
        return isAr
            ? (
                'الموقع غير دقيق بما يكفي',
                'انتقل إلى مكان مفتوح ثم أعد التحقق من موقعك.',
                'إعادة التحقق من موقعي',
              )
            : (
                'Location is not accurate enough',
                'Move to an open area, then check your location again.',
                'Check my location again',
              );
      case CustomerLocationBlock.outside:
      case CustomerLocationBlock.none:
        return isAr
            ? (
                'أنت خارج منطقة الخدمة',
                'نعتذر، خدمة هلو تكتك غير متوفرة في موقعك الحالي. نعمل على التوسع لتغطية مناطق جديدة قريباً.',
                'إعادة التحقق من موقعي',
              )
            : (
                'You are outside our service area.',
                'Hello TukTuk is currently unavailable at your location. We are working to expand our service to more areas.',
                'Check my location again',
              );
    }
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
                    color: CustomerPalette.textSecondary,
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
      color: CustomerPalette.navy,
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
