enum UserRole { customer, driver, manager, assistant, businessOwner }

extension UserRoleX on UserRole {
  String get value => name;

  static UserRole fromString(String? value) {
    return UserRole.values.firstWhere(
      (role) => role.name == value,
      orElse: () => UserRole.customer,
    );
  }
}

enum DriverApprovalStatus { pending, approved, rejected }

enum PaymentMethod { cash }

extension PaymentMethodX on PaymentMethod {
  String get value => name;

  static PaymentMethod fromString(String? value) {
    return PaymentMethod.values.firstWhere(
      (method) => method.name == value,
      orElse: () => PaymentMethod.cash,
    );
  }
}

extension DriverApprovalStatusX on DriverApprovalStatus {
  String get value => name;

  static DriverApprovalStatus fromString(String? value) {
    final normalized = value?.trim().toLowerCase();
    return DriverApprovalStatus.values.firstWhere(
      (status) => status.name == normalized,
      orElse: () => DriverApprovalStatus.pending,
    );
  }
}

String _driverText(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

String _personName(Map<String, dynamic> data) {
  for (final key in ['name', 'fullName', 'displayName', 'driverName']) {
    final text = _driverText(data[key]);
    if (text.isNotEmpty) return text;
  }
  return '';
}

String _personPhone(Map<String, dynamic> data) {
  for (final key in ['phone', 'phoneNumber', 'mobile']) {
    final text = _driverText(data[key]);
    if (text.isNotEmpty) return text;
  }
  return '';
}

bool _driverFlag(dynamic value, {bool fallback = false}) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    switch (value.trim().toLowerCase()) {
      case 'true':
      case '1':
      case 'yes':
        return true;
      case 'false':
      case '0':
      case 'no':
        return false;
    }
  }
  return fallback;
}

int _driverInt(dynamic value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? 0;
  return 0;
}

double _driverDouble(dynamic value, {double fallback = 0}) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim()) ?? fallback;
  return fallback;
}

double? _driverDoubleOrNull(dynamic value) {
  if (value == null || value == '') return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

DateTime? _driverDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  try {
    final converted = (value as dynamic).toDate();
    if (converted is DateTime) return converted;
  } catch (_) {}
  if (value is num) {
    final raw = value.toInt();
    if (raw > 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(raw);
    }
    if (raw > 1000000000) {
      return DateTime.fromMillisecondsSinceEpoch(raw * 1000);
    }
  }
  if (value is String) return DateTime.tryParse(value.trim());
  return null;
}

enum RideStatus {
  searching,
  matched,
  accepted,
  inProgress,
  awaitingCashPayment,
  completed,
  cancelled,
}

extension RideStatusX on RideStatus {
  String get value => name;

  static RideStatus fromString(String? value) {
    return RideStatus.values.firstWhere(
      (status) => status.name == value,
      orElse: () => RideStatus.searching,
    );
  }
}

class AppUser {
  const AppUser({
    required this.uid,
    required this.phone,
    required this.role,
    required this.name,
    required this.age,
    this.email,
    this.gender,
    this.createdAt,
    this.isBlocked = false,
    this.cancelledRidesCount = 0,
    this.permissions = const [],
    this.createdBy,
    this.promoCode = '',
    this.promoRidesUsed = 0,
    this.promoRidesLimit = 0,
    this.profilePhotoUrl = '',
    this.approvalStatus = '',
    this.businessId = '',
    this.referralCode = '',
    this.referralAppliedAt,
    this.referralReferrerId = '',
    this.completedRidesCount = 0,
    this.loyaltyFreeRidesRemaining = 0,
    this.loyaltyFreeRidesEarned = 0,
    this.roleTemplate = '',
    this.latitude,
    this.longitude,
    this.lastBookedDistrictId = '',
    this.lastBookedSubDistrictId = '',
    this.homeRewardTitle = '',
    this.homeRewardBody = '',
  });

  final String uid;
  final String phone;
  final UserRole role;
  final String name;
  final int age;
  final String? email;
  final String? gender;
  final DateTime? createdAt;
  final bool isBlocked;
  final int cancelledRidesCount;
  final List<String> permissions;
  final String? createdBy;
  final String promoCode;
  final int promoRidesUsed;
  final int promoRidesLimit;
  final String profilePhotoUrl;
  final String approvalStatus;
  final String businessId;
  final String referralCode;
  final DateTime? referralAppliedAt;
  final String referralReferrerId;
  final int completedRidesCount;
  final int loyaltyFreeRidesRemaining;
  final int loyaltyFreeRidesEarned;
  final String roleTemplate;
  final double? latitude;
  final double? longitude;
  final String lastBookedDistrictId;
  final String lastBookedSubDistrictId;
  final String homeRewardTitle;
  final String homeRewardBody;

  bool get hasActivePromo =>
      promoCode.isNotEmpty && promoRidesUsed < promoRidesLimit;

  bool get hasLoyaltyFreeRide => loyaltyFreeRidesRemaining > 0;

  bool get isPendingAssistant =>
      role == UserRole.assistant && approvalStatus == 'pending';

  /// Customers need only a display name (phone comes from auth). Drivers and
  /// staff keep the age gate for registration workflows.
  bool get isProfileComplete {
    if (name.trim().isEmpty) return false;
    if (role == UserRole.customer) return true;
    return age > 0;
  }

  bool get isAdminUser =>
      role == UserRole.manager || role == UserRole.assistant;

  bool get isOwnerManager => role == UserRole.manager;

  bool hasAdminPermission(String permission) {
    if (role == UserRole.manager) return true;
    if (role == UserRole.assistant) return permissions.contains(permission);
    return false;
  }

  factory AppUser.fromMap(String uid, Map<String, dynamic> data) {
    return AppUser(
      uid: uid,
      phone: data['phone'] as String? ?? '',
      role: UserRoleX.fromString(data['role'] as String?),
      name: data['name'] as String? ?? '',
      age: (data['age'] as num?)?.toInt() ?? 0,
      email: data['email'] as String?,
      gender: data['gender'] as String?,
      createdAt: (data['createdAt'] as dynamic)?.toDate() as DateTime?,
      isBlocked: data['isBlocked'] as bool? ?? false,
      cancelledRidesCount: (data['cancelledRidesCount'] as num?)?.toInt() ?? 0,
      permissions: (data['permissions'] as List<dynamic>?)
              ?.map((value) => value.toString())
              .toList() ??
          const [],
      createdBy: data['createdBy'] as String?,
      promoCode: data['promoCode'] as String? ?? '',
      promoRidesUsed: (data['promoRidesUsed'] as num?)?.toInt() ?? 0,
      promoRidesLimit: (data['promoRidesLimit'] as num?)?.toInt() ?? 0,
      profilePhotoUrl: data['profilePhotoUrl'] as String? ?? '',
      approvalStatus: data['approvalStatus'] as String? ?? '',
      businessId: data['businessId'] as String? ?? '',
      referralCode: data['referralCode'] as String? ?? '',
      referralAppliedAt:
          (data['referralAppliedAt'] as dynamic)?.toDate() as DateTime?,
      referralReferrerId: data['referralReferrerId'] as String? ?? '',
      completedRidesCount: (data['completedRidesCount'] as num?)?.toInt() ?? 0,
      loyaltyFreeRidesRemaining:
          (data['loyaltyFreeRidesRemaining'] as num?)?.toInt() ?? 0,
      loyaltyFreeRidesEarned:
          (data['loyaltyFreeRidesEarned'] as num?)?.toInt() ?? 0,
      roleTemplate: data['roleTemplate'] as String? ?? '',
      latitude: (data['latitude'] as num?)?.toDouble(),
      longitude: (data['longitude'] as num?)?.toDouble(),
      lastBookedDistrictId: data['lastBookedDistrictId'] as String? ?? '',
      lastBookedSubDistrictId: data['lastBookedSubDistrictId'] as String? ?? '',
      homeRewardTitle: _homeRewardField(data, 'title'),
      homeRewardBody: _homeRewardField(data, 'body'),
    );
  }

  static String _homeRewardField(Map<String, dynamic> data, String key) {
    final snip = data['homeRewardSnippet'];
    if (snip is Map) {
      final m = Map<String, dynamic>.from(snip);
      return '${m[key] ?? m['${key}Ar'] ?? ''}'.trim();
    }
    return '';
  }

  Map<String, dynamic> toMap() {
    return {
      'phone': phone,
      'role': role.value,
      'name': name,
      'age': age,
      if (email != null && email!.isNotEmpty) 'email': email,
      if (gender != null) 'gender': gender,
      'createdAt': createdAt,
      'isBlocked': isBlocked,
      'cancelledRidesCount': cancelledRidesCount,
      if (businessId.isNotEmpty) 'businessId': businessId,
      if (permissions.isNotEmpty) 'permissions': permissions,
      if (createdBy != null) 'createdBy': createdBy,
      if (promoCode.isNotEmpty) 'promoCode': promoCode,
      'promoRidesUsed': promoRidesUsed,
      if (promoRidesLimit > 0) 'promoRidesLimit': promoRidesLimit,
      if (profilePhotoUrl.isNotEmpty) 'profilePhotoUrl': profilePhotoUrl,
      if (approvalStatus.isNotEmpty) 'approvalStatus': approvalStatus,
      if (referralCode.isNotEmpty) 'referralCode': referralCode,
      if (referralAppliedAt != null) 'referralAppliedAt': referralAppliedAt,
      if (referralReferrerId.isNotEmpty) 'referralReferrerId': referralReferrerId,
      'completedRidesCount': completedRidesCount,
      'loyaltyFreeRidesRemaining': loyaltyFreeRidesRemaining,
      'loyaltyFreeRidesEarned': loyaltyFreeRidesEarned,
      if (roleTemplate.isNotEmpty) 'roleTemplate': roleTemplate,
    };
  }
}

class DriverProfile {
  const DriverProfile({
    required this.uid,
    required this.phone,
    required this.name,
    required this.vehicleType,
    required this.vehiclePlate,
    required this.licenseNumber,
    required this.approvalStatus,
    required this.isOnline,
    this.vehicleColor = '',
    this.vehicleColorNote = '',
    this.vehiclePhotoUrl = '',
    this.rating = 5.0,
    this.ratingCount = 0,
    this.latitude,
    this.longitude,
    this.locationUpdatedAt,
    this.lastSeenAt,
    this.hasNotificationToken = false,
    this.completedRidesCount = 0,
    this.totalFareCollectedIqd = 0,
    this.totalPlatformCommissionIqd = 0,
    this.outstandingPlatformCommissionIqd = 0,
    this.totalDriverEarningsIqd = 0,
    this.outstandingDriverEarningsIqd = 0,
    this.pendingBonusIqd = 0,
    this.totalBonusGrantedIqd = 0,
    this.lastProfitReceivedAt,
    this.idPhotoUrl = '',
    this.profilePhotoUrl = '',
    this.termsAcceptedAt,
    this.createdAt,
    this.isBlocked = false,
    this.cancelledRidesCount = 0,
    this.isRemoved = false,
    this.monthlyRideCount = 0,
    this.monthlyMonthKey = '',
    this.completedDayCount = 0,
    this.completedDayKey = '',
    this.isFakeDriver = false,
    this.autoAcceptRides = false,
    this.hasActiveRide = false,
    this.geohash = '',
    this.heading = 0,
    this.operationalStatus = 'offline',
    this.walletBalanceIqd = 0,
    this.walletStatus = 'active',
    this.assignedDistrictId = '',
    this.assignedSubDistrictId = '',
    this.registeredDistrictId = '',
    this.registeredSubDistrictId = '',
    this.statsOffersReceived = 0,
    this.statsOffersAccepted = 0,
    this.statsOffersRejected = 0,
    this.onlineSecondsTotal = 0,
    this.totalRewardsEarnedIqd = 0,
    this.warningCount = 0,
    this.lastWarningAt,
    this.walletWelcomeLockedIqd = 0,
    this.walletWithdrawalReservedIqd = 0,
    this.homeRewardTitle = '',
    this.homeRewardBody = '',
    this.hasDriverRecord = true,
  });

  final String uid;
  final String phone;
  final String name;
  final String vehicleType;
  final String vehiclePlate;
  final String vehicleColor;
  final String vehicleColorNote;
  final String vehiclePhotoUrl;
  final String licenseNumber;
  final DriverApprovalStatus approvalStatus;
  final bool isOnline;
  final double rating;
  final int ratingCount;
  final double? latitude;
  final double? longitude;
  final double heading;
  final String operationalStatus;
  final int walletBalanceIqd;
  final String walletStatus;
  final DateTime? locationUpdatedAt;
  /// Heartbeat only. It does not make a stale GPS coordinate fresh.
  final DateTime? lastSeenAt;
  final bool hasNotificationToken;
  final int completedRidesCount;
  final int totalFareCollectedIqd;
  final int totalPlatformCommissionIqd;
  final int outstandingPlatformCommissionIqd;
  final int totalDriverEarningsIqd;
  final int outstandingDriverEarningsIqd;
  final int pendingBonusIqd;
  final int totalBonusGrantedIqd;
  final DateTime? lastProfitReceivedAt;
  final String idPhotoUrl;
  final String profilePhotoUrl;
  final DateTime? termsAcceptedAt;
  final DateTime? createdAt;
  final bool isBlocked;
  final int cancelledRidesCount;
  final bool isRemoved;
  final int monthlyRideCount;
  final String monthlyMonthKey;
  final int completedDayCount;
  final String completedDayKey;
  final bool isFakeDriver;
  final bool autoAcceptRides;
  final bool hasActiveRide;
  final String geohash;
  final String assignedDistrictId;
  final String assignedSubDistrictId;
  final String registeredDistrictId;
  final String registeredSubDistrictId;
  final int statsOffersReceived;
  final int statsOffersAccepted;
  final int statsOffersRejected;
  final int onlineSecondsTotal;
  final int totalRewardsEarnedIqd;
  final int warningCount;
  final DateTime? lastWarningAt;
  final int walletWelcomeLockedIqd;
  final int walletWithdrawalReservedIqd;
  final String homeRewardTitle;
  final String homeRewardBody;

  /// False when the account role is driver but `drivers/{uid}` was never saved.
  final bool hasDriverRecord;

  bool get isApproved => approvalStatus == DriverApprovalStatus.approved;

  /// Fields the admin lists display. Each GPS tick is left out so a moving
  /// driver does not rebuild the dashboard. Freshness is the 60-minute
  /// boundary only, so a heartbeat can refresh a stale or eligible chip
  /// without following every coordinate.
  String adminListSignature() {
    return [
      uid,
      name,
      phone,
      approvalStatus.name,
      isOnline,
      isBlocked,
      isRemoved,
      hasDriverRecord,
      assignedDistrictId,
      assignedSubDistrictId,
      completedRidesCount,
      cancelledRidesCount,
      walletBalanceIqd,
      walletStatus,
      vehiclePlate,
      vehicleColor,
      profilePhotoUrl,
      isFakeDriver,
      hasActiveRide,
      operationalStatus,
      monthlyRideCount,
      rating.toStringAsFixed(1),
      ratingCount,
      gpsFreshForDispatch,
      hasNotificationToken,
    ].join('|');
  }
  bool get canDrive => isApproved && !isBlocked && !isRemoved;
  bool get hasAssignedWorkArea =>
      assignedDistrictId.trim().isNotEmpty &&
      assignedSubDistrictId.trim().isNotEmpty;
  /// Empty or blocked wallets cannot receive ride offers.
  bool get walletAllowsMatching =>
      walletStatus != 'blocked' && walletBalanceIqd > 0;

  bool walletAllowsMatchingWithMin(int minBalanceIqd) =>
      walletStatus != 'blocked' &&
      walletBalanceIqd > 0 &&
      walletBalanceIqd >= minBalanceIqd;

  bool get isAvailableForRides =>
      isOnline &&
      canDrive &&
      !hasActiveRide &&
      hasAssignedWorkArea &&
      walletAllowsMatching;

  /// Same 60-minute window as ride dispatch. A heartbeat must not extend it.
  static const gpsDispatchMaxAge = Duration(minutes: 60);

  bool get gpsFreshForDispatch {
    final updated = locationUpdatedAt;
    if (updated == null || latitude == null || longitude == null) return false;
    return DateTime.now().difference(updated) <= gpsDispatchMaxAge;
  }

  /// Online, approved, free, funded, and inside the GPS window.
  /// The pickup polygon and search radius are still checked when the offer is sent.
  bool get dispatchSelectable =>
      isOnline &&
      canDrive &&
      !hasActiveRide &&
      hasAssignedWorkArea &&
      walletAllowsMatchingWithMin(1000) &&
      gpsFreshForDispatch;

  bool get dispatchEligible => dispatchSelectable && hasNotificationToken;

  int get owedPlatformCommissionIqd => outstandingPlatformCommissionIqd;

  factory DriverProfile.fromMap(String uid, Map<String, dynamic> data) {
    final online = _driverFlag(data['isOnline']);
    final busy = _driverFlag(data['hasActiveRide']);
    final balance = _driverInt(data['walletBalanceIqd']);
    return DriverProfile(
      uid: uid,
      phone: _personPhone(data),
      name: _personName(data),
      vehicleType: _driverText(data['vehicleType']),
      vehiclePlate: _driverText(data['vehiclePlate']),
      vehicleColor: _driverText(data['vehicleColor']),
      vehicleColorNote: _driverText(data['vehicleColorNote']),
      vehiclePhotoUrl: _driverText(data['vehiclePhotoUrl']),
      licenseNumber: _driverText(data['licenseNumber']),
      approvalStatus: DriverApprovalStatusX.fromString(
        _driverText(data['approvalStatus']),
      ),
      isOnline: online,
      rating: _driverDouble(data['rating'], fallback: 5),
      ratingCount: _driverInt(data['ratingCount']),
      latitude: _driverDoubleOrNull(data['latitude']),
      longitude: _driverDoubleOrNull(data['longitude']),
      locationUpdatedAt: _driverDate(data['locationUpdatedAt']),
      lastSeenAt: _driverDate(data['lastSeenAt']),
      hasNotificationToken: _driverText(data['fcmToken']).isNotEmpty,
      completedRidesCount: _driverInt(data['completedRidesCount']),
      totalFareCollectedIqd: _driverInt(data['totalFareCollectedIqd']),
      totalPlatformCommissionIqd: _driverInt(data['totalPlatformCommissionIqd']),
      outstandingPlatformCommissionIqd:
          data.containsKey('outstandingPlatformCommissionIqd')
              ? _driverInt(data['outstandingPlatformCommissionIqd'])
              : _driverInt(data['totalPlatformCommissionIqd']),
      totalDriverEarningsIqd: _driverInt(data['totalDriverEarningsIqd']),
      outstandingDriverEarningsIqd:
          data.containsKey('outstandingDriverEarningsIqd')
              ? _driverInt(data['outstandingDriverEarningsIqd'])
              : _driverInt(data['totalDriverEarningsIqd']),
      pendingBonusIqd: _driverInt(data['pendingBonusIqd']),
      totalBonusGrantedIqd: _driverInt(data['totalBonusGrantedIqd']),
      lastProfitReceivedAt: _driverDate(data['lastProfitReceivedAt']),
      idPhotoUrl: _driverText(data['idPhotoUrl']),
      profilePhotoUrl: _driverText(data['profilePhotoUrl']),
      termsAcceptedAt: _driverDate(data['termsAcceptedAt']),
      createdAt: _driverDate(data['createdAt']),
      isBlocked: _driverFlag(data['isBlocked']),
      cancelledRidesCount: _driverInt(data['cancelledRidesCount']),
      isRemoved: _driverFlag(data['isRemoved']),
      monthlyRideCount: _driverInt(data['monthlyRideCount']),
      monthlyMonthKey: _driverText(data['monthlyMonthKey']),
      completedDayCount: _driverInt(data['completedDayCount']),
      completedDayKey: _driverText(data['completedDayKey']),
      isFakeDriver: _driverFlag(data['isFakeDriver']),
      autoAcceptRides: _driverFlag(data['autoAcceptRides']),
      hasActiveRide: busy,
      geohash: _driverText(data['geohash']),
      heading: _driverDouble(data['heading']),
      operationalStatus: _driverText(data['operationalStatus']).isNotEmpty
          ? _driverText(data['operationalStatus'])
          : (online ? (busy ? 'rideAccepted' : 'available') : 'offline'),
      walletBalanceIqd: balance,
      walletStatus: _driverText(data['walletStatus']).isNotEmpty
          ? _driverText(data['walletStatus'])
          : (balance > 0 ? 'active' : 'blocked'),
      assignedDistrictId: _driverText(data['assignedDistrictId']),
      assignedSubDistrictId: _driverText(data['assignedSubDistrictId']),
      registeredDistrictId: _driverText(data['registeredDistrictId']),
      registeredSubDistrictId: _driverText(data['registeredSubDistrictId']),
      statsOffersReceived: _driverInt(data['statsOffersReceived']),
      statsOffersAccepted: _driverInt(data['statsOffersAccepted']),
      statsOffersRejected: _driverInt(data['statsOffersRejected']),
      onlineSecondsTotal: _driverInt(data['onlineSecondsTotal']),
      totalRewardsEarnedIqd: _driverInt(data['totalRewardsEarnedIqd']),
      warningCount: _driverInt(data['warningCount']),
      lastWarningAt: _driverDate(data['lastWarningAt']),
      walletWelcomeLockedIqd: _driverInt(data['walletWelcomeLockedIqd']),
      walletWithdrawalReservedIqd:
          _driverInt(data['walletWithdrawalReservedIqd']),
      homeRewardTitle: AppUser._homeRewardField(data, 'title'),
      homeRewardBody: AppUser._homeRewardField(data, 'body'),
      hasDriverRecord: true,
    );
  }

  /// Account that chose the driver role before a `drivers/{uid}` file existed.
  factory DriverProfile.fromUserAccount(String uid, Map<String, dynamic> data) {
    return DriverProfile(
      uid: uid,
      phone: _personPhone(data),
      name: _personName(data),
      vehicleType: '',
      vehiclePlate: '',
      licenseNumber: '',
      approvalStatus: DriverApprovalStatus.pending,
      isOnline: false,
      profilePhotoUrl: _driverText(data['profilePhotoUrl']),
      createdAt: _driverDate(data['createdAt']),
      isRemoved: _driverFlag(data['isRemoved']),
      hasDriverRecord: false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'phone': phone,
      'name': name,
      'vehicleType': vehicleType,
      'vehiclePlate': vehiclePlate,
      'vehicleColor': vehicleColor,
      if (vehicleColorNote.isNotEmpty) 'vehicleColorNote': vehicleColorNote,
      if (vehiclePhotoUrl.isNotEmpty) 'vehiclePhotoUrl': vehiclePhotoUrl,
      'licenseNumber': licenseNumber,
      'approvalStatus': approvalStatus.value,
      'isOnline': isOnline,
      'hasActiveRide': hasActiveRide,
      'operationalStatus': operationalStatus,
      'heading': heading,
      'rating': rating,
      'ratingCount': ratingCount,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (geohash.isNotEmpty) 'geohash': geohash,
      if (assignedDistrictId.isNotEmpty) 'assignedDistrictId': assignedDistrictId,
      if (assignedSubDistrictId.isNotEmpty)
        'assignedSubDistrictId': assignedSubDistrictId,
      if (registeredDistrictId.isNotEmpty)
        'registeredDistrictId': registeredDistrictId,
      if (registeredSubDistrictId.isNotEmpty)
        'registeredSubDistrictId': registeredSubDistrictId,
      if (locationUpdatedAt != null) 'locationUpdatedAt': locationUpdatedAt,
      'completedRidesCount': completedRidesCount,
      'totalFareCollectedIqd': totalFareCollectedIqd,
      'totalPlatformCommissionIqd': totalPlatformCommissionIqd,
      'outstandingPlatformCommissionIqd': outstandingPlatformCommissionIqd,
      'totalDriverEarningsIqd': totalDriverEarningsIqd,
      'outstandingDriverEarningsIqd': outstandingDriverEarningsIqd,
      'pendingBonusIqd': pendingBonusIqd,
      'totalBonusGrantedIqd': totalBonusGrantedIqd,
      if (lastProfitReceivedAt != null)
        'lastProfitReceivedAt': lastProfitReceivedAt,
      'idPhotoUrl': idPhotoUrl,
      'profilePhotoUrl': profilePhotoUrl,
      if (termsAcceptedAt != null) 'termsAcceptedAt': termsAcceptedAt,
      if (createdAt != null) 'createdAt': createdAt,
      'isBlocked': isBlocked,
      'cancelledRidesCount': cancelledRidesCount,
      'isRemoved': isRemoved,
      'monthlyRideCount': monthlyRideCount,
      if (monthlyMonthKey.isNotEmpty) 'monthlyMonthKey': monthlyMonthKey,
      if (isFakeDriver) 'isFakeDriver': true,
      if (autoAcceptRides) 'autoAcceptRides': true,
      'statsOffersReceived': statsOffersReceived,
      'statsOffersAccepted': statsOffersAccepted,
      'statsOffersRejected': statsOffersRejected,
      'onlineSecondsTotal': onlineSecondsTotal,
      'totalRewardsEarnedIqd': totalRewardsEarnedIqd,
    };
  }
}

class DriverBonus {
  const DriverBonus({
    required this.id,
    required this.driverId,
    required this.amountIqd,
    required this.reason,
    required this.createdBy,
    this.createdAt,
    this.isPaid = false,
    this.paidAt,
  });

  final String id;
  final String driverId;
  final int amountIqd;
  final String reason;
  final String createdBy;
  final DateTime? createdAt;
  final bool isPaid;
  final DateTime? paidAt;

  factory DriverBonus.fromMap(
    String id,
    String driverId,
    Map<String, dynamic> data,
  ) {
    return DriverBonus(
      id: id,
      driverId: driverId,
      amountIqd: (data['amountIqd'] as num?)?.toInt() ?? 0,
      reason: data['reason'] as String? ?? '',
      createdBy: data['createdBy'] as String? ?? '',
      createdAt: (data['createdAt'] as dynamic)?.toDate() as DateTime?,
      isPaid: data['isPaid'] as bool? ?? false,
      paidAt: (data['paidAt'] as dynamic)?.toDate() as DateTime?,
    );
  }
}

class Ride {
  const Ride({
    required this.id,
    required this.customerId,
    required this.pickupLabel,
    required this.destinationLabel,
    required this.pickupLat,
    required this.pickupLng,
    required this.destinationLat,
    required this.destinationLng,
    required this.status,
    this.driverId,
    this.createdAt,
    this.fareAmountIqd = 0,
    this.paymentMethod = PaymentMethod.cash,
    this.cashCollectedByDriver = false,
    this.cashConfirmedByCustomer = false,
    this.commissionPercent,
    this.platformCommissionIqd = 0,
    this.driverEarningsIqd = 0,
    this.completedAt,
    this.driverRating,
    this.driverFeedback,
    this.ratedAt,
    this.districtId = '',
    this.subDistrictId = '',
    this.originalFareIqd = 0,
    this.promoDiscountIqd = 0,
    this.promoCode = '',
    this.loyaltyFreeRide = false,
    this.loyaltyCompensationIqd = 0,
    this.campaignDiscountIqd = 0,
    this.campaignName = '',
    this.campaignId = '',
    this.fareEscalationAmountIqd = 0,
    this.fareEscalationBaseFareIqd = 0,
    this.offeredDriverIds = const [],
    this.rideNumber = '',
    this.cancelledBy = '',
    this.cancelledAt,
    this.cancelReason = '',
    this.statusBeforeCancel = '',
    this.acceptedAt,
    this.matchedAt,
    this.driverArrivedAtPickupAt,
    this.customerReportedTripCompleted = false,
    this.startedAt,
    this.distanceKm = 0,
    this.acceptanceDistanceToPickupM,
    this.acceptanceGpsAccuracyM,
    this.acceptanceGpsAtMs,
    this.cancelDistanceToPickupM,
    this.cancelDistanceToDestinationM,
    this.cancelDistanceToCustomerM,
    this.cancelGpsAccuracyM,
    this.cancelGpsAtMs,
    this.cancelNearDestinationReview = false,
    this.pickupLabelAr = '',
    this.destinationLabelAr = '',
    this.privateTesting = false,
  });

  final String id;
  final String customerId;
  final String? driverId;
  final List<String> offeredDriverIds;
  final String pickupLabel;
  final String destinationLabel;
  final String pickupLabelAr;
  final String destinationLabelAr;
  final double pickupLat;
  final double pickupLng;
  final double destinationLat;
  final double destinationLng;
  final RideStatus status;
  final DateTime? createdAt;
  final int fareAmountIqd;
  final PaymentMethod paymentMethod;
  final bool cashCollectedByDriver;
  final bool cashConfirmedByCustomer;
  final double? commissionPercent;
  final int platformCommissionIqd;
  final int driverEarningsIqd;
  final DateTime? completedAt;
  final int? driverRating;
  final String? driverFeedback;
  final DateTime? ratedAt;
  final String districtId;
  final String subDistrictId;
  final int originalFareIqd;
  final int promoDiscountIqd;
  final String promoCode;
  final bool loyaltyFreeRide;
  final int loyaltyCompensationIqd;
  final int campaignDiscountIqd;
  final String campaignName;
  final String campaignId;
  final int fareEscalationAmountIqd;
  final int fareEscalationBaseFareIqd;
  final String rideNumber;
  final String cancelledBy;
  final DateTime? cancelledAt;
  final String cancelReason;
  final String statusBeforeCancel;
  final DateTime? acceptedAt;
  final DateTime? matchedAt;
  final DateTime? driverArrivedAtPickupAt;
  final bool customerReportedTripCompleted;
  final DateTime? startedAt;
  final double distanceKm;
  final double? acceptanceDistanceToPickupM;
  final double? acceptanceGpsAccuracyM;
  final int? acceptanceGpsAtMs;
  final double? cancelDistanceToPickupM;
  final double? cancelDistanceToDestinationM;
  final double? cancelDistanceToCustomerM;
  final double? cancelGpsAccuracyM;
  final int? cancelGpsAtMs;
  final bool cancelNearDestinationReview;
  final bool privateTesting;

  bool get isCashPaymentComplete => cashCollectedByDriver;

  Duration? get acceptanceToCancelElapsed {
    final accepted = acceptedAt;
    final cancelled = cancelledAt;
    if (accepted == null || cancelled == null) return null;
    if (cancelled.isBefore(accepted)) return null;
    return cancelled.difference(accepted);
  }

  String localizedPickup({required bool isAr}) =>
      isAr && pickupLabelAr.trim().isNotEmpty ? pickupLabelAr : pickupLabel;

  String localizedDestination({required bool isAr}) =>
      isAr && destinationLabelAr.trim().isNotEmpty
          ? destinationLabelAr
          : destinationLabel;

  bool get cancelledByDriver =>
      cancelledBy.trim().toLowerCase() == 'driver';

  bool get cancelledByCustomer =>
      cancelledBy.trim().toLowerCase() == 'customer';

  String cancellationLabel({required bool isAr}) {
    if (cancelledByDriver) {
      return isAr ? 'ألغاها السائق' : 'Cancelled by driver';
    }
    if (cancelledByCustomer) {
      return isAr ? 'ألغاها الزبون' : 'Cancelled by customer';
    }
    if (cancelledBy.trim().toLowerCase() == 'system') {
      return isAr ? 'ألغاها النظام' : 'Cancelled by system';
    }
    if (cancelledBy.trim().isNotEmpty) {
      return isAr ? 'ألغاها: $cancelledBy' : 'Cancelled by $cancelledBy';
    }
    return isAr ? 'ملغاة' : 'Cancelled';
  }

  bool get isLoyaltyFreeRide =>
      loyaltyFreeRide || promoCode.toUpperCase() == 'LOYALTY';

  /// Amount Hello Tuk-Tuk pays the driver. Admin snapshot, otherwise the quoted fare.
  int get platformCompensationIqd =>
      loyaltyCompensationIqd > 0 ? loyaltyCompensationIqd : coveredFareIqd;

  int get coveredFareIqd =>
      originalFareIqd > 0 ? originalFareIqd : fareAmountIqd;

  factory Ride.fromMap(String id, Map<String, dynamic> data) {
    String asText(dynamic value, [String fallback = '']) {
      if (value == null) return fallback;
      return value.toString();
    }

    String? asNullableText(dynamic value) {
      if (value == null) return null;
      final text = value.toString();
      return text.isEmpty ? null : text;
    }

    return Ride(
      id: id,
      customerId: asText(data['customerId']),
      driverId: asNullableText(data['driverId']),
      pickupLabel: asText(data['pickupLabel']),
      destinationLabel: asText(data['destinationLabel']),
      pickupLabelAr: asText(data['pickupLabelAr']),
      destinationLabelAr: asText(data['destinationLabelAr']),
      pickupLat: (data['pickupLat'] as num?)?.toDouble() ?? 0,
      pickupLng: (data['pickupLng'] as num?)?.toDouble() ?? 0,
      destinationLat: (data['destinationLat'] as num?)?.toDouble() ?? 0,
      destinationLng: (data['destinationLng'] as num?)?.toDouble() ?? 0,
      status: RideStatusX.fromString(asNullableText(data['status'])),
      createdAt: (data['createdAt'] as dynamic)?.toDate() as DateTime?,
      fareAmountIqd: (data['fareAmountIqd'] as num?)?.toInt() ?? 0,
      paymentMethod:
          PaymentMethodX.fromString(asNullableText(data['paymentMethod'])),
      cashCollectedByDriver: data['cashCollectedByDriver'] as bool? ?? false,
      cashConfirmedByCustomer:
          data['cashConfirmedByCustomer'] as bool? ?? false,
      commissionPercent: (data['commissionPercent'] as num?)?.toDouble(),
      platformCommissionIqd:
          (data['platformCommissionIqd'] as num?)?.toInt() ?? 0,
      driverEarningsIqd: (data['driverEarningsIqd'] as num?)?.toInt() ?? 0,
      completedAt: (data['completedAt'] as dynamic)?.toDate() as DateTime?,
      driverRating: (data['driverRating'] as num?)?.toInt(),
      driverFeedback: asNullableText(data['driverFeedback']),
      ratedAt: (data['ratedAt'] as dynamic)?.toDate() as DateTime?,
      districtId: asText(data['districtId']),
      subDistrictId: asText(data['subDistrictId']),
      originalFareIqd: (data['originalFareIqd'] as num?)?.toInt() ?? 0,
      promoDiscountIqd: (data['promoDiscountIqd'] as num?)?.toInt() ?? 0,
      promoCode: asText(data['promoCode']),
      loyaltyFreeRide: data['loyaltyFreeRide'] as bool? ?? false,
      loyaltyCompensationIqd:
          (data['loyaltyCompensationIqd'] as num?)?.toInt() ?? 0,
      campaignDiscountIqd: (data['campaignDiscountIqd'] as num?)?.toInt() ?? 0,
      campaignName: asText(data['campaignName']),
      campaignId: asText(data['campaignId']),
      fareEscalationAmountIqd:
          (data['fareEscalationAmountIqd'] as num?)?.toInt() ?? 0,
      fareEscalationBaseFareIqd:
          (data['fareEscalationBaseFareIqd'] as num?)?.toInt() ?? 0,
      offeredDriverIds: (data['offeredDriverIds'] as List<dynamic>?)
              ?.map((value) => value.toString())
              .where((value) => value.isNotEmpty)
              .toList() ??
          const [],
      // Server stores rideNumber as int; older docs may use String.
      rideNumber: asText(data['rideNumber']),
      cancelledBy: asText(data['cancelledBy']),
      cancelledAt: (data['cancelledAt'] as dynamic)?.toDate() as DateTime?,
      cancelReason: asText(data['cancelReason']),
      statusBeforeCancel: asText(data['statusBeforeCancel']),
      acceptedAt: (data['acceptedAt'] as dynamic)?.toDate() as DateTime?,
      matchedAt: (data['matchedAt'] as dynamic)?.toDate() as DateTime?,
      driverArrivedAtPickupAt:
          (data['driverArrivedAtPickupAt'] as dynamic)?.toDate() as DateTime?,
      customerReportedTripCompleted:
          data['customerReportedTripCompleted'] == true,
      startedAt: (data['startedAt'] as dynamic)?.toDate() as DateTime?,
      distanceKm: (data['distanceKm'] as num?)?.toDouble() ?? 0,
      acceptanceDistanceToPickupM:
          (data['acceptanceDistanceToPickupM'] as num?)?.toDouble(),
      acceptanceGpsAccuracyM:
          (data['acceptanceGpsAccuracyM'] as num?)?.toDouble(),
      acceptanceGpsAtMs: (data['acceptanceGpsAtMs'] as num?)?.toInt(),
      cancelDistanceToPickupM:
          (data['cancelDistanceToPickupM'] as num?)?.toDouble(),
      cancelDistanceToDestinationM:
          (data['cancelDistanceToDestinationM'] as num?)?.toDouble(),
      cancelDistanceToCustomerM:
          (data['cancelDistanceToCustomerM'] as num?)?.toDouble(),
      cancelGpsAccuracyM: (data['cancelGpsAccuracyM'] as num?)?.toDouble(),
      cancelGpsAtMs: (data['cancelGpsAtMs'] as num?)?.toInt(),
      cancelNearDestinationReview:
          data['cancelNearDestinationReview'] == true,
      privateTesting: data['privateTesting'] == true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'customerId': customerId,
      if (driverId != null) 'driverId': driverId,
      if (offeredDriverIds.isNotEmpty) 'offeredDriverIds': offeredDriverIds,
      'pickupLabel': pickupLabel,
      'destinationLabel': destinationLabel,
      'pickupLat': pickupLat,
      'pickupLng': pickupLng,
      'destinationLat': destinationLat,
      'destinationLng': destinationLng,
      'status': status.value,
      'createdAt': createdAt,
      'fareAmountIqd': fareAmountIqd,
      'paymentMethod': paymentMethod.value,
      'cashCollectedByDriver': cashCollectedByDriver,
      'cashConfirmedByCustomer': cashConfirmedByCustomer,
      if (commissionPercent != null) 'commissionPercent': commissionPercent,
      if (platformCommissionIqd > 0) 'platformCommissionIqd': platformCommissionIqd,
      if (driverEarningsIqd > 0) 'driverEarningsIqd': driverEarningsIqd,
      if (completedAt != null) 'completedAt': completedAt,
      if (driverRating != null) 'driverRating': driverRating,
      if (driverFeedback != null) 'driverFeedback': driverFeedback,
      if (ratedAt != null) 'ratedAt': ratedAt,
      if (districtId.isNotEmpty) 'districtId': districtId,
      if (subDistrictId.isNotEmpty) 'subDistrictId': subDistrictId,
      if (originalFareIqd > 0) 'originalFareIqd': originalFareIqd,
      if (promoDiscountIqd > 0) 'promoDiscountIqd': promoDiscountIqd,
      if (promoCode.isNotEmpty) 'promoCode': promoCode,
      if (loyaltyFreeRide) 'loyaltyFreeRide': true,
      if (loyaltyCompensationIqd > 0)
        'loyaltyCompensationIqd': loyaltyCompensationIqd,
      if (campaignDiscountIqd > 0) 'campaignDiscountIqd': campaignDiscountIqd,
      if (campaignName.isNotEmpty) 'campaignName': campaignName,
      if (campaignId.isNotEmpty) 'campaignId': campaignId,
      if (fareEscalationAmountIqd > 0)
        'fareEscalationAmountIqd': fareEscalationAmountIqd,
      if (fareEscalationBaseFareIqd > 0)
        'fareEscalationBaseFareIqd': fareEscalationBaseFareIqd,
      if (rideNumber.isNotEmpty) 'rideNumber': rideNumber,
      if (cancelledBy.isNotEmpty) 'cancelledBy': cancelledBy,
      if (cancelledAt != null) 'cancelledAt': cancelledAt,
    };
  }

  Ride copyWith({
    String? driverId,
    RideStatus? status,
    List<String>? offeredDriverIds,
    int? fareAmountIqd,
    bool? cashCollectedByDriver,
    bool? cashConfirmedByCustomer,
    int? driverRating,
    String? driverFeedback,
    DateTime? ratedAt,
    bool? loyaltyFreeRide,
    bool? customerReportedTripCompleted,
    DateTime? driverArrivedAtPickupAt,
  }) {
    return Ride(
      id: id,
      customerId: customerId,
      driverId: driverId ?? this.driverId,
      offeredDriverIds: offeredDriverIds ?? this.offeredDriverIds,
      pickupLabel: pickupLabel,
      destinationLabel: destinationLabel,
      pickupLabelAr: pickupLabelAr,
      destinationLabelAr: destinationLabelAr,
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      destinationLat: destinationLat,
      destinationLng: destinationLng,
      status: status ?? this.status,
      createdAt: createdAt,
      fareAmountIqd: fareAmountIqd ?? this.fareAmountIqd,
      paymentMethod: paymentMethod,
      cashCollectedByDriver:
          cashCollectedByDriver ?? this.cashCollectedByDriver,
      cashConfirmedByCustomer:
          cashConfirmedByCustomer ?? this.cashConfirmedByCustomer,
      commissionPercent: commissionPercent,
      platformCommissionIqd: platformCommissionIqd,
      driverEarningsIqd: driverEarningsIqd,
      completedAt: completedAt,
      driverRating: driverRating ?? this.driverRating,
      driverFeedback: driverFeedback ?? this.driverFeedback,
      ratedAt: ratedAt ?? this.ratedAt,
      districtId: districtId,
      subDistrictId: subDistrictId,
      originalFareIqd: originalFareIqd,
      promoDiscountIqd: promoDiscountIqd,
      promoCode: promoCode,
      loyaltyFreeRide: loyaltyFreeRide ?? this.loyaltyFreeRide,
      loyaltyCompensationIqd: loyaltyCompensationIqd,
      campaignDiscountIqd: campaignDiscountIqd,
      campaignName: campaignName,
      campaignId: campaignId,
      fareEscalationAmountIqd: fareEscalationAmountIqd,
      fareEscalationBaseFareIqd: fareEscalationBaseFareIqd,
      rideNumber: rideNumber,
      cancelledBy: cancelledBy,
      cancelledAt: cancelledAt,
      cancelReason: cancelReason,
      statusBeforeCancel: statusBeforeCancel,
      acceptedAt: acceptedAt,
      matchedAt: matchedAt,
      driverArrivedAtPickupAt:
          driverArrivedAtPickupAt ?? this.driverArrivedAtPickupAt,
      customerReportedTripCompleted: customerReportedTripCompleted ??
          this.customerReportedTripCompleted,
      startedAt: startedAt,
      distanceKm: distanceKm,
      acceptanceDistanceToPickupM: acceptanceDistanceToPickupM,
      acceptanceGpsAccuracyM: acceptanceGpsAccuracyM,
      acceptanceGpsAtMs: acceptanceGpsAtMs,
      cancelDistanceToPickupM: cancelDistanceToPickupM,
      cancelDistanceToDestinationM: cancelDistanceToDestinationM,
      cancelDistanceToCustomerM: cancelDistanceToCustomerM,
      cancelGpsAccuracyM: cancelGpsAccuracyM,
      cancelGpsAtMs: cancelGpsAtMs,
      cancelNearDestinationReview: cancelNearDestinationReview,
    );
  }
}

extension RidePromo on Ride {
  bool get usedPromo => promoCode.isNotEmpty && promoDiscountIqd > 0;

  int get fullFareBeforePromoIqd =>
      originalFareIqd > 0 ? originalFareIqd : fareAmountIqd + promoDiscountIqd;

  int get driverPromoCompensationIqd => promoDiscountIqd;
}

class PlaceResult {
  const PlaceResult({
    required this.label,
    required this.latitude,
    required this.longitude,
    this.placeId,
    this.sessionToken,
    this.coordinatesPending = false,
  });

  final String label;
  final double latitude;
  final double longitude;

  /// Present for an Autocomplete suggestion. Stored only until the customer
  /// selects it. Place IDs may be kept; other Places content is not cached.
  final String? placeId;
  final String? sessionToken;

  /// True until Place Details has returned a coordinate for [placeId].
  final bool coordinatesPending;
}

class SavedPlace {
  const SavedPlace({
    required this.id,
    required this.label,
    required this.latitude,
    required this.longitude,
    this.createdAt,
    this.placeType = SavedPlaceType.other,
  });

  final String id;
  final String label;
  final double latitude;
  final double longitude;
  final DateTime? createdAt;
  final SavedPlaceType placeType;

  bool get isHome => placeType == SavedPlaceType.home;
  bool get isWork => placeType == SavedPlaceType.work;

  PlaceResult toPlaceResult() => PlaceResult(
        label: label,
        latitude: latitude,
        longitude: longitude,
      );

  factory SavedPlace.fromMap(String id, Map<String, dynamic> data) {
    return SavedPlace(
      id: id,
      label: data['label'] as String? ?? '',
      latitude: (data['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (data['longitude'] as num?)?.toDouble() ?? 0,
      createdAt: (data['createdAt'] as dynamic)?.toDate() as DateTime?,
      placeType: SavedPlaceTypeX.fromString(data['placeType'] as String?),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'label': label,
      'latitude': latitude,
      'longitude': longitude,
      'createdAt': createdAt,
      'placeType': placeType.value,
    };
  }
}

enum SavedPlaceType { home, work, other }

extension SavedPlaceTypeX on SavedPlaceType {
  String get value => name;

  static SavedPlaceType fromString(String? raw) {
    return SavedPlaceType.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => SavedPlaceType.other,
    );
  }
}
