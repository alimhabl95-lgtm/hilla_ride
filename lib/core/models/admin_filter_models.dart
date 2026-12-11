/// Shared advanced filter criteria for Admin Dashboard pages.
class AdminFilterCriteria {
  const AdminFilterCriteria({
    this.provinceId,
    this.districtId,
    this.subDistrictId,
    this.businessTypeId,
    this.driverStatus,
    this.customerStatus,
    this.rideStatus,
    this.orderStatus,
    this.serviceAreaId,
    this.paymentMethod,
    this.requestStatus,
    this.driverName = '',
    this.driverPhone = '',
    this.dateFrom,
    this.dateTo,
    this.query = '',
    this.areaScope = 'active',
  });

  final String? provinceId;
  final String? districtId;
  final String? subDistrictId;
  final String? serviceAreaId;
  final String? paymentMethod;
  final String? requestStatus;
  final String driverName;
  final String driverPhone;
  final String? businessTypeId;
  final String? driverStatus;
  final String? customerStatus;
  final String? rideStatus;
  final String? orderStatus;
  final DateTime? dateFrom;
  final DateTime? dateTo;
  final String query;

  /// `active` uses the driver's current work area. `registered` uses the
  /// area stored at registration, falling back to the active area until a
  /// driver changes area.
  final String areaScope;

  static const empty = AdminFilterCriteria();

  bool get hasGeo =>
      (provinceId != null && provinceId!.isNotEmpty) ||
      (districtId != null && districtId!.isNotEmpty) ||
      (subDistrictId != null && subDistrictId!.isNotEmpty);

  bool get hasDateRange => dateFrom != null || dateTo != null;

  AdminFilterCriteria copyWith({
    String? provinceId,
    String? districtId,
    String? subDistrictId,
    String? businessTypeId,
    String? driverStatus,
    String? customerStatus,
    String? rideStatus,
    String? orderStatus,
    String? serviceAreaId,
    String? paymentMethod,
    String? requestStatus,
    String? driverName,
    String? driverPhone,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? query,
    String? areaScope,
    bool clearProvince = false,
    bool clearDistrict = false,
    bool clearSubDistrict = false,
    bool clearServiceArea = false,
    bool clearPaymentMethod = false,
    bool clearRequestStatus = false,
    bool clearBusinessType = false,
    bool clearDriverStatus = false,
    bool clearCustomerStatus = false,
    bool clearRideStatus = false,
    bool clearOrderStatus = false,
    bool clearDateFrom = false,
    bool clearDateTo = false,
  }) {
    return AdminFilterCriteria(
      provinceId: clearProvince ? null : (provinceId ?? this.provinceId),
      districtId: clearDistrict ? null : (districtId ?? this.districtId),
      subDistrictId:
          clearSubDistrict ? null : (subDistrictId ?? this.subDistrictId),
      serviceAreaId:
          clearServiceArea ? null : (serviceAreaId ?? this.serviceAreaId),
      paymentMethod:
          clearPaymentMethod ? null : (paymentMethod ?? this.paymentMethod),
      requestStatus:
          clearRequestStatus ? null : (requestStatus ?? this.requestStatus),
      driverName: driverName ?? this.driverName,
      driverPhone: driverPhone ?? this.driverPhone,
      businessTypeId:
          clearBusinessType ? null : (businessTypeId ?? this.businessTypeId),
      driverStatus:
          clearDriverStatus ? null : (driverStatus ?? this.driverStatus),
      customerStatus:
          clearCustomerStatus ? null : (customerStatus ?? this.customerStatus),
      rideStatus: clearRideStatus ? null : (rideStatus ?? this.rideStatus),
      orderStatus: clearOrderStatus ? null : (orderStatus ?? this.orderStatus),
      dateFrom: clearDateFrom ? null : (dateFrom ?? this.dateFrom),
      dateTo: clearDateTo ? null : (dateTo ?? this.dateTo),
      query: query ?? this.query,
      areaScope: areaScope ?? this.areaScope,
    );
  }

  bool matchesDate(DateTime? value) {
    if (value == null) return !hasDateRange;
    if (dateFrom != null && value.isBefore(dateFrom!)) return false;
    if (dateTo != null) {
      final end = DateTime(dateTo!.year, dateTo!.month, dateTo!.day, 23, 59, 59);
      if (value.isAfter(end)) return false;
    }
    return true;
  }

  bool matchesGeo({
    String? provinceId,
    String? districtId,
    String? subDistrictId,
  }) {
    if (this.provinceId != null &&
        this.provinceId!.isNotEmpty &&
        (provinceId ?? '') != this.provinceId) {
      return false;
    }
    if (this.districtId != null &&
        this.districtId!.isNotEmpty &&
        (districtId ?? '') != this.districtId) {
      return false;
    }
    if (this.subDistrictId != null &&
        this.subDistrictId!.isNotEmpty &&
        (subDistrictId ?? '') != this.subDistrictId) {
      return false;
    }
    if (serviceAreaId != null &&
        serviceAreaId!.isNotEmpty &&
        (subDistrictId ?? '') != serviceAreaId) {
      return false;
    }
    return true;
  }

  bool matchesDriverWorkArea({
    required String assignedDistrictId,
    required String assignedSubDistrictId,
    required String registeredDistrictId,
    required String registeredSubDistrictId,
    required String? activeProvinceId,
    required String? registeredProvinceId,
  }) {
    final useRegistered =
        areaScope == 'registered' && registeredDistrictId.isNotEmpty;
    return matchesGeo(
      provinceId: useRegistered ? registeredProvinceId : activeProvinceId,
      districtId: useRegistered ? registeredDistrictId : assignedDistrictId,
      subDistrictId:
          useRegistered ? registeredSubDistrictId : assignedSubDistrictId,
    );
  }

  bool matchesFinance({
    required String provinceId,
    required String districtId,
    required String subDistrictId,
    required String method,
    required String status,
    required String driverName,
    required String phone,
    required DateTime? createdAt,
    String reference = '',
  }) {
    if (!matchesGeo(
      provinceId: provinceId,
      districtId: districtId,
      subDistrictId: subDistrictId,
    )) {
      return false;
    }
    if (!matchesDate(createdAt)) return false;
    if (paymentMethod != null &&
        paymentMethod!.isNotEmpty &&
        method != paymentMethod) {
      return false;
    }
    if (requestStatus != null &&
        requestStatus!.isNotEmpty &&
        status != requestStatus) {
      return false;
    }
    final nameQuery = this.driverName.trim().toLowerCase();
    if (nameQuery.isNotEmpty &&
        !driverName.toLowerCase().contains(nameQuery)) {
      return false;
    }
    final phoneQuery = driverPhone.replaceAll(RegExp(r'\D'), '');
    if (phoneQuery.isNotEmpty &&
        !phone.replaceAll(RegExp(r'\D'), '').contains(phoneQuery)) {
      return false;
    }
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty) {
      final haystack =
          '$driverName $phone $reference'.toLowerCase();
      if (!haystack.contains(q)) return false;
    }
    return true;
  }
}

enum AdminFilterField {
  province,
  district,
  subDistrict,
  driverAreaScope,
  serviceArea,
  paymentMethod,
  requestStatus,
  driverName,
  driverPhone,
  businessType,
  driverStatus,
  customerStatus,
  rideStatus,
  orderStatus,
  dateRange,
  search,
}
