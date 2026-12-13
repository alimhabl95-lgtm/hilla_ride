import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/utils/geo_polygon.dart';
import 'package:latlong2/latlong.dart';

/// In-memory geo catalog synced from Firestore.
///
/// After the first snapshot, seed data is never used — an empty active set
/// means no new rides (deactivated areas stay out immediately).
class ServiceAreaCatalog extends ChangeNotifier {
  ServiceAreaCatalog._();
  static final ServiceAreaCatalog instance = ServiceAreaCatalog._();

  List<ServiceDistrictNode>? _liveDistricts;
  /// All districts (active + inactive) for admin filters / labels.
  List<ServiceDistrictNode>? _allDistricts;
  List<ServiceDistrict> _rawDistricts = const [];
  List<ServiceSubDistrict> _rawSubs = const [];
  Map<String, ServiceSubDistrict> _subById = {};
  Map<String, ServiceProvince> _provincesById = {};
  Map<String, ServiceCountry> _countriesById = {};
  var _synced = false;

  /// True once at least one Firestore snapshot has been applied.
  bool get hasSynced => _synced;

  /// True when live active districts are available for booking.
  bool get hasLiveData =>
      _synced && _liveDistricts != null && _liveDistricts!.isNotEmpty;

  void replaceFromFirestore({
    required List<ServiceCountry> countries,
    required List<ServiceProvince> provinces,
    required List<ServiceDistrict> districts,
    required List<ServiceSubDistrict> subs,
  }) {
    _synced = true;
    _countriesById = {for (final c in countries) c.id: c};
    _provincesById = {for (final p in provinces) p.id: p};
    _rawDistricts = List<ServiceDistrict>.from(districts);
    _rawSubs = List<ServiceSubDistrict>.from(subs);

    bool parentActive(ServiceDistrict d) {
      final province = _provincesById[d.provinceId];
      if (province != null && !province.status.acceptsNewRides) return false;
      final countryId =
          (province != null && province.countryId.isNotEmpty)
              ? province.countryId
              : d.countryId;
      final country = _countriesById[countryId];
      if (country != null && !country.status.acceptsNewRides) return false;
      return true;
    }

    final activeDistricts = districts
        .where((d) => d.status.acceptsNewRides && parentActive(d))
        .toList();
    final activeSubs = subs
        .where(
          (s) =>
              s.status.acceptsNewRides &&
              s.supportsRide &&
              activeDistricts.any((d) => d.id == s.districtId),
        )
        .toList();
    _subById = {for (final s in activeSubs) s.id: s};

    _liveDistricts = [
      for (final d in activeDistricts)
        ServiceDistrictNode(
          id: d.id,
          nameAr: d.nameAr,
          nameEn: d.nameEn,
          customerVisible: d.customerVisible,
          subDistricts: [
            for (final s in activeSubs.where((x) => x.districtId == d.id))
              ServiceSubDistrictNode(
                id: s.id,
                nameAr: s.nameAr,
                nameEn: s.nameEn,
                center: s.center,
                searchRadiusKm: s.searchRadiusKm,
                boundary: s.boundary,
              ),
          ],
        ),
    ].where((d) => d.subDistricts.isNotEmpty).toList();

    _allDistricts = [
      for (final d in districts)
        ServiceDistrictNode(
          id: d.id,
          nameAr: d.nameAr,
          nameEn: d.nameEn,
          customerVisible: d.customerVisible,
          subDistricts: [
            for (final s in subs.where((x) => x.districtId == d.id))
              ServiceSubDistrictNode(
                id: s.id,
                nameAr: s.nameAr,
                nameEn: s.nameEn,
                center: s.center,
                searchRadiusKm: s.searchRadiusKm,
                boundary: s.boundary,
              ),
          ],
        ),
    ];
    notifyListeners();
  }

  List<BabilDistrict> _nodesToBabil(List<ServiceDistrictNode> nodes) {
    return [
      for (final d in nodes)
        BabilDistrict(
          id: d.id,
          nameAr: d.nameAr,
          nameEn: d.nameEn,
          subDistricts: [
            for (final s in d.subDistricts)
              BabilSubDistrict(
                id: s.id,
                nameAr: s.nameAr,
                nameEn: s.nameEn,
                center: s.center,
                searchRadiusKm: s.searchRadiusKm,
                boundary: s.boundary,
              ),
          ],
        ),
    ];
  }

  List<BabilDistrict> get districtsAsBabil {
    if (!_synced) return const [];
    return _nodesToBabil(_liveDistricts ?? const <ServiceDistrictNode>[]);
  }

  /// Admin city filters: every configured district from Firestore.
  List<BabilDistrict> get districtsForAdminFilters {
    if (!_synced) return const [];
    return _nodesToBabil(_allDistricts ?? const <ServiceDistrictNode>[]);
  }

  List<BabilDistrict> get customerDistrictsAsBabil {
    if (!_synced) return const [];
    return _nodesToBabil(_liveDistricts ?? const <ServiceDistrictNode>[]);
  }

  ServiceSubDistrict? subDistrictConfig(String id) => _subById[id];

  /// All governorates (provinces) for admin filters — dynamic, never hardcoded.
  List<ServiceProvince> get provincesForAdminFilters {
    if (!_synced) return const [];
    final list = _provincesById.values.toList();
    list.sort((a, b) => a.nameEn.toLowerCase().compareTo(b.nameEn.toLowerCase()));
    return list;
  }

  /// Governorates a customer or driver can choose. Only areas an admin has
  /// set to active, and only after the live catalog has loaded.
  List<ServiceProvince> get customerProvinces {
    if (!_synced) return const [];
    final list = _provincesById.values.where((p) => p.isActive).toList();
    list.sort((a, b) => a.nameEn.toLowerCase().compareTo(b.nameEn.toLowerCase()));
    return list;
  }

  /// Customer-visible districts (with their customer-visible sub-districts)
  /// under [provinceId], matching the same active/customerVisible filtering
  /// as [customerDistrictsAsBabil]. Backed entirely by live Firestore data
  /// once synced, so Admin-added districts appear without an app update.
  List<BabilDistrict> customerDistrictsForProvince(String provinceId) {
    final all = customerDistrictsAsBabil;
    if (provinceId.isEmpty || !_synced) return provinceId.isEmpty ? all : const [];
    final idsInProvince = _rawDistricts
        .where((d) => d.provinceId == provinceId)
        .map((d) => d.id)
        .toSet();
    return all.where((d) => idsInProvince.contains(d.id)).toList();
  }

  bool _countryAcceptsRides(String countryId) {
    if (countryId.isEmpty) return true;
    final country = _countriesById[countryId];
    return country == null || country.status.acceptsNewRides;
  }

  /// Active governorate whose country is also active.
  bool provinceIsSelectable(ServiceProvince province) =>
      province.status.acceptsNewRides && _countryAcceptsRides(province.countryId);

  /// Active district whose governorate and country are also active.
  bool districtIsSelectable(ServiceDistrict district) {
    if (!district.status.acceptsNewRides) return false;
    final province = _provincesById[district.provinceId];
    if (province != null && !province.status.acceptsNewRides) return false;
    final countryId = province != null && province.countryId.isNotEmpty
        ? province.countryId
        : district.countryId;
    return _countryAcceptsRides(countryId);
  }

  /// Active subdistrict whose district, governorate, and country are active.
  bool subIsSelectable(ServiceSubDistrict sub) {
    if (!sub.status.acceptsNewRides) return false;
    final district = districtById(sub.districtId);
    return district != null && districtIsSelectable(district);
  }

  /// Governorates offered in admin dropdowns. Inactive areas stay in Service Areas.
  List<ServiceProvince> get activeProvinces {
    if (!_synced) return const [];
    final list = _provincesById.values.where(provinceIsSelectable).toList();
    list.sort((a, b) => a.nameEn.toLowerCase().compareTo(b.nameEn.toLowerCase()));
    return list;
  }

  /// Active districts, optionally limited to one governorate.
  List<ServiceDistrict> activeDistrictsForProvince(String? provinceId) {
    if (!_synced) return const [];
    final list = _rawDistricts.where((district) {
      if (!districtIsSelectable(district)) return false;
      if (provinceId == null || provinceId.isEmpty) return true;
      return district.provinceId == provinceId;
    }).toList();
    list.sort((a, b) => a.nameEn.toLowerCase().compareTo(b.nameEn.toLowerCase()));
    return list;
  }

  /// Active subdistricts, optionally limited to one district.
  List<ServiceSubDistrict> activeSubsForDistrict(String? districtId) {
    if (!_synced) return const [];
    final list = _rawSubs.where((sub) {
      if (!subIsSelectable(sub)) return false;
      if (districtId == null || districtId.isEmpty) return true;
      return sub.districtId == districtId;
    }).toList();
    list.sort((a, b) => a.nameEn.toLowerCase().compareTo(b.nameEn.toLowerCase()));
    return list;
  }

  /// Active subdistricts under one governorate.
  List<ServiceSubDistrict> activeSubsForProvince(String? provinceId) {
    final subs = activeSubsForDistrict(null);
    if (provinceId == null || provinceId.isEmpty) return subs;
    return subs.where((sub) => sub.provinceId == provinceId).toList();
  }

  List<ServiceDistrict> get _allDistrictsForAdmin => _rawDistricts;

  List<ServiceSubDistrict> get _allSubsForAdmin => _rawSubs;

  List<ServiceDistrict> districtsForProvince(String? provinceId) {
    final source = _allDistrictsForAdmin;
    if (provinceId == null || provinceId.isEmpty) return source;
    return source.where((d) => d.provinceId == provinceId).toList();
  }

  List<ServiceSubDistrict> subsForDistrict(String? districtId) {
    final source = _allSubsForAdmin;
    if (districtId == null || districtId.isEmpty) return source;
    return source.where((s) => s.districtId == districtId).toList();
  }

  String? provinceIdForDistrict(String districtId) {
    for (final d in _allDistrictsForAdmin) {
      if (d.id == districtId) return d.provinceId;
    }
    return null;
  }

  ServiceProvince? provinceById(String id) => _provincesById[id];

  ServiceDistrict? districtById(String id) {
    for (final d in _allDistrictsForAdmin) {
      if (d.id == id) return d;
    }
    return null;
  }

  String localizedProvinceName(String id, {required bool isAr}) {
    final p = provinceById(id);
    if (p == null) return id;
    return isAr ? p.nameAr : p.nameEn;
  }

  String localizedDistrictName(String id, {required bool isAr}) {
    final d = districtById(id);
    if (d == null) return id;
    return isAr ? d.nameAr : d.nameEn;
  }

  String localizedSubName(String id, {required bool isAr}) {
    for (final s in _allSubsForAdmin) {
      if (s.id == id) return isAr ? s.nameAr : s.nameEn;
    }
    final live = _subById[id];
    if (live != null) return isAr ? live.nameAr : live.nameEn;
    return id;
  }

  List<ServiceSubDistrict> get activeSubs => _subById.values.toList();

  /// True if [point] falls inside any active sub-district's effective
  /// boundary (Admin-drawn polygon, or one synthesized from center + radius).
  bool isWithinAnyActiveArea(LatLng point) => activeSubForPoint(point) != null;

  /// The active service area that contains [point], using the same boundary
  /// rules as booking validation. Null when the point is outside every
  /// active area.
  ServiceSubDistrict? activeSubForPoint(LatLng point) {
    for (final sub in _subById.values) {
      if (GeoPolygon.isWithinBoundary(
        point: point,
        center: sub.center,
        radiusKm: sub.searchRadiusKm,
        storedBoundary: sub.boundary,
      )) {
        return sub;
      }
    }
    return null;
  }

  /// Validates a district/sub pair for a new ride request.
  /// Returns null when allowed, otherwise a short error code.
  String? validateForNewRide({
    required String districtId,
    required String subDistrictId,
    LatLng? pickup,
    LatLng? destination,
  }) {
    if (_synced) {
      final sub = _subById[subDistrictId];
      if (sub == null || sub.districtId != districtId) {
        return 'area_inactive';
      }
      if (!sub.acceptsNewRideRequests()) {
        return sub.operatingHours.alwaysOpen ||
                sub.operatingHours.isOpenAt(DateTime.now())
            ? 'area_inactive'
            : 'area_closed';
      }

      bool pointAllowed(LatLng point) {
        if (sub.boundary != null && sub.boundary!.length >= 3) {
          return GeoPolygon.isWithinBoundary(
            point: point,
            center: sub.center,
            radiusKm: sub.searchRadiusKm,
            storedBoundary: sub.boundary,
          );
        }
        return const Distance().as(LengthUnit.Kilometer, sub.center, point) <=
            sub.searchRadiusKm + 2;
      }

      if (pickup != null && !pointAllowed(pickup)) {
        return 'outside_area';
      }
      // The destination is independent of the pickup area. It may be in the
      // selected area or any other active area. The selected area stays the
      // pickup area used for dispatch.
      if (destination != null && !isWithinAnyActiveArea(destination)) {
        return 'outside_area';
      }
      return null;
    }
    return 'area_inactive';
  }
}
