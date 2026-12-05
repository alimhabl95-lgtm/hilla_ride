import 'package:cloud_firestore/cloud_firestore.dart';

enum PromotionAudience { customer, driver }

enum PromotionType {
  freeRideEveryN('free_ride_every_n', PromotionAudience.customer),
  rideCountCash('ride_count_cash', PromotionAudience.customer),
  discount('discount', PromotionAudience.customer),
  rideBonus('ride_bonus', PromotionAudience.driver),
  promoCredit('promo_credit', PromotionAudience.driver),
  commissionDiscount('commission_discount', PromotionAudience.driver);

  const PromotionType(this.value, this.audience);
  final String value;
  final PromotionAudience audience;

  static PromotionType? fromValue(String? value) {
    for (final t in values) {
      if (t.value == value) return t;
    }
    return null;
  }

  /// Rewards earned by completing rides (vs. granted directly to a target group).
  bool get isRideBased =>
      this == freeRideEveryN || this == rideCountCash || this == rideBonus;

  String label(bool isAr) {
    switch (this) {
      case freeRideEveryN:
        return isAr ? 'مشوار مجاني كل عدد مشاوير' : 'Free ride every N rides';
      case rideCountCash:
        return isAr ? 'مكافأة نقدية حسب عدد المشاوير' : 'Cash reward for rides';
      case discount:
        return isAr ? 'خصم (نسبة أو مبلغ)' : 'Discount (percent or fixed)';
      case rideBonus:
        return isAr ? 'مكافأة حسب عدد المشاوير' : 'Bonus for completed rides';
      case promoCredit:
        return isAr ? 'رصيد ترويجي' : 'Promotional credit';
      case commissionDiscount:
        return isAr ? 'خصم أو إعفاء من العمولة' : 'Commission discount / exemption';
    }
  }

  String help(bool isAr) {
    switch (this) {
      case freeRideEveryN:
        return isAr
            ? 'بعد عدد محدد من المشاوير المدفوعة يحصل الزبون على مشوار مجاني. HELLOX تدفع أجرة المشوار المجاني للسائق.'
            : 'After a set number of paid rides the customer gets a free ride. HELLOX pays the driver the fare of the free ride.';
      case rideCountCash:
        return isAr
            ? 'عند إكمال عدد المشاوير يُسجَّل مبلغ نقدي للزبون في قائمة الدفعات لتسليمه يدوياً.'
            : 'When the ride target is reached, a cash reward is added to Payouts for your team to hand over.';
      case discount:
        return isAr
            ? 'يُمنح الزبائن المؤهلون كود خصم يظهر تلقائياً في التطبيق الحالي.'
            : 'Eligible customers are assigned a discount that the current app applies automatically.';
      case rideBonus:
        return isAr
            ? 'عند إكمال عدد المشاوير تُضاف المكافأة إلى محفظة السائق تلقائياً.'
            : 'When the ride target is reached, the bonus is added to the driver wallet automatically.';
      case promoCredit:
        return isAr
            ? 'رصيد يُضاف لمحفظة سائق محدد أو لكل السائقين المؤهلين.'
            : 'Wallet credit for selected drivers or every eligible driver.';
      case commissionDiscount:
        return isAr
            ? 'إعفاء من العمولة لعدد مشاوير، أو خصم نسبة من العمولة لعدد أيام.'
            : 'No commission for a number of trips, or a commission discount for a number of days.';
    }
  }
}

enum PromotionStatus { draft, active, paused, ended, deleted }

PromotionStatus promotionStatusFrom(String? value) {
  for (final s in PromotionStatus.values) {
    if (s.name == value) return s;
  }
  return PromotionStatus.draft;
}

String promotionStatusLabel(PromotionStatus s, bool isAr) {
  switch (s) {
    case PromotionStatus.draft:
      return isAr ? 'مسودة' : 'Draft';
    case PromotionStatus.active:
      return isAr ? 'نشط' : 'Active';
    case PromotionStatus.paused:
      return isAr ? 'متوقف مؤقتاً' : 'Paused';
    case PromotionStatus.ended:
      return isAr ? 'منتهي' : 'Ended';
    case PromotionStatus.deleted:
      return isAr ? 'محذوف' : 'Deleted';
  }
}

int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
int? _optInt(dynamic v) => v == null ? null : (v is num ? v.toInt() : int.tryParse('$v'));
double? _optDouble(dynamic v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
DateTime? _date(dynamic v) => v is Timestamp ? v.toDate() : null;
Map<String, dynamic> _map(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<String> _strings(dynamic v) =>
    v is List ? v.map((e) => '$e').where((e) => e.isNotEmpty).toList() : <String>[];

class PromotionEligibility {
  const PromotionEligibility({
    this.districtIds = const [],
    this.minCompletedRides = 0,
    this.maxCompletedRides,
    this.joinedAfter,
    this.minRating,
    this.eligibleUserIds = const [],
  });

  final List<String> districtIds;
  final int minCompletedRides;
  final int? maxCompletedRides;
  final DateTime? joinedAfter;
  final double? minRating;
  final List<String> eligibleUserIds;

  factory PromotionEligibility.fromMap(Map<String, dynamic> m) => PromotionEligibility(
        districtIds: _strings(m['districtIds']),
        minCompletedRides: _int(m['minCompletedRides']),
        maxCompletedRides: _optInt(m['maxCompletedRides']),
        joinedAfter: _date(m['joinedAfter']),
        minRating: _optDouble(m['minRating']),
        eligibleUserIds: _strings(m['eligibleUserIds']),
      );

  Map<String, dynamic> toPayload() => {
        'districtIds': districtIds,
        'minCompletedRides': minCompletedRides,
        'maxCompletedRides': maxCompletedRides,
        'joinedAfter': joinedAfter?.toIso8601String(),
        'minRating': minRating,
        'eligibleUserIds': eligibleUserIds,
      };
}

class PromotionStats {
  const PromotionStats({
    this.participants = 0,
    this.beneficiaries = 0,
    this.rewardsCount = 0,
    this.redemptions = 0,
    this.spentIqd = 0,
  });

  final int participants;
  final int beneficiaries;
  final int rewardsCount;
  final int redemptions;
  final int spentIqd;

  factory PromotionStats.fromMap(Map<String, dynamic> m) => PromotionStats(
        participants: _int(m['participants']),
        beneficiaries: _int(m['beneficiaries']),
        rewardsCount: _int(m['rewardsCount']),
        redemptions: _int(m['redemptions']),
        spentIqd: _int(m['spentIqd']),
      );
}

class PromotionHomeAd {
  const PromotionHomeAd({
    this.enabled = false,
    this.titleEn = '',
    this.titleAr = '',
    this.bodyEn = '',
    this.bodyAr = '',
    this.imageUrl = '',
  });

  final bool enabled;
  final String titleEn;
  final String titleAr;
  final String bodyEn;
  final String bodyAr;
  final String imageUrl;

  factory PromotionHomeAd.fromMap(Map<String, dynamic> m) => PromotionHomeAd(
        enabled: m['enabled'] == true,
        titleEn: '${m['titleEn'] ?? ''}',
        titleAr: '${m['titleAr'] ?? ''}',
        bodyEn: '${m['bodyEn'] ?? ''}',
        bodyAr: '${m['bodyAr'] ?? ''}',
        imageUrl: '${m['imageUrl'] ?? ''}',
      );

  Map<String, dynamic> toPayload() => {
        'enabled': enabled,
        'titleEn': titleEn,
        'titleAr': titleAr,
        'bodyEn': bodyEn,
        'bodyAr': bodyAr,
        'imageUrl': imageUrl,
      };
}

class Promotion {
  const Promotion({
    required this.id,
    required this.type,
    required this.titleEn,
    required this.titleAr,
    required this.status,
    required this.config,
    required this.eligibility,
    required this.stats,
    this.startAt,
    this.endAt,
    this.targetMode = 'all_eligible',
    this.targetEntries = const [],
    this.targetIds = const [],
    this.autoApplyNew = false,
    this.budgetIqd,
    this.maxBeneficiaries,
    this.audienceSegment = 'all',
    this.firstRegisteredCount,
    this.maxRewardsPerUser = 1,
    this.notify = true,
    this.budgetExhausted = false,
    this.homeAd = const PromotionHomeAd(),
    this.lastApplyResult,
    this.updatedAt,
  });

  final String id;
  final PromotionType type;
  final String titleEn;
  final String titleAr;
  final PromotionStatus status;
  final Map<String, dynamic> config;
  final PromotionEligibility eligibility;
  final PromotionStats stats;
  final DateTime? startAt;
  final DateTime? endAt;
  final String targetMode;
  final List<String> targetEntries;
  final List<String> targetIds;
  final bool autoApplyNew;
  final int? budgetIqd;
  final int? maxBeneficiaries;
  final String audienceSegment;
  final int? firstRegisteredCount;
  final int maxRewardsPerUser;
  final bool notify;
  final bool budgetExhausted;
  final PromotionHomeAd homeAd;
  final Map<String, dynamic>? lastApplyResult;
  final DateTime? updatedAt;

  PromotionAudience get audience => type.audience;

  String title(bool isAr) => isAr
      ? (titleAr.isNotEmpty ? titleAr : titleEn)
      : (titleEn.isNotEmpty ? titleEn : titleAr);

  bool get isScheduledLater =>
      status == PromotionStatus.active &&
      startAt != null &&
      startAt!.isAfter(DateTime.now());

  bool get isExpired => endAt != null && endAt!.isBefore(DateTime.now());

  static Promotion? fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data();
    if (m == null) return null;
    final type = PromotionType.fromValue(m['type'] as String?);
    if (type == null) return null;
    return Promotion(
      id: doc.id,
      type: type,
      titleEn: '${m['titleEn'] ?? ''}',
      titleAr: '${m['titleAr'] ?? ''}',
      status: promotionStatusFrom(m['status'] as String?),
      config: _map(m['config']),
      eligibility: PromotionEligibility.fromMap(_map(m['eligibility'])),
      stats: PromotionStats.fromMap(_map(m['stats'])),
      startAt: _date(m['startAt']),
      endAt: _date(m['endAt']),
      targetMode: '${m['targetMode'] ?? 'all_eligible'}',
      targetEntries: _strings(m['targetEntries']),
      targetIds: _strings(m['targetIds']),
      autoApplyNew: m['autoApplyNew'] == true,
      budgetIqd: _optInt(m['budgetIqd']),
      maxBeneficiaries: _optInt(m['maxBeneficiaries']),
      audienceSegment: '${m['audienceSegment'] ?? 'all'}',
      firstRegisteredCount: _optInt(m['firstRegisteredCount']),
      maxRewardsPerUser: _optInt(m['maxRewardsPerUser']) ?? 1,
      notify: m['notify'] != false,
      budgetExhausted: m['budgetExhausted'] == true,
      homeAd: PromotionHomeAd.fromMap(_map(m['homeAd'])),
      lastApplyResult: m['lastApplyResult'] is Map ? _map(m['lastApplyResult']) : null,
      updatedAt: _date(m['updatedAt']),
    );
  }

  /// Short, human description of the rule, e.g. "10 paid rides → 1 free ride".
  String summary(bool isAr, String Function(int) iqd) {
    final c = config;
    switch (type) {
      case PromotionType.freeRideEveryN:
        final n = _int(c['ridesRequired']);
        final free = _int(c['freeRides']).clamp(1, 1000);
        return isAr
            ? 'كل $n مشاوير مدفوعة ← $free مشوار مجاني'
            : 'Every $n paid rides → $free free ride${free > 1 ? 's' : ''}';
      case PromotionType.rideCountCash:
      case PromotionType.rideBonus:
        final n = _int(c['ridesRequired']);
        final monthly = c['window'] == 'month';
        return isAr
            ? '$n مشوار${monthly ? ' خلال الشهر' : ''} ← ${iqd(_int(c['amountIqd']))}'
            : '$n rides${monthly ? ' in a month' : ''} → ${iqd(_int(c['amountIqd']))}';
      case PromotionType.discount:
        final rides = _int(c['ridesPerCustomer']);
        final code = '${c['code'] ?? ''}';
        final amount = c['discountKind'] == 'fixed'
            ? iqd(_int(c['maxDiscountIqd']))
            : '${_int(c['discountPercent'])}% (${isAr ? 'حتى' : 'max'} ${iqd(_int(c['maxDiscountIqd']))})';
        return isAr
            ? 'خصم $amount لـ $rides مشوار • الكود $code'
            : '$amount off for $rides ride${rides > 1 ? 's' : ''} • code $code';
      case PromotionType.promoCredit:
        return isAr
            ? 'رصيد ${iqd(_int(c['amountIqd']))} لكل سائق'
            : '${iqd(_int(c['amountIqd']))} credit per driver';
      case PromotionType.commissionDiscount:
        if (c['mode'] == 'trips') {
          final trips = _int(c['trips']);
          return isAr ? 'بدون عمولة لـ $trips مشوار' : 'No commission for $trips trips';
        }
        return isAr
            ? 'خصم ${_int(c['discountPercent'])}% من العمولة لمدة ${_int(c['durationDays'])} يوم'
            : '${_int(c['discountPercent'])}% off commission for ${_int(c['durationDays'])} days';
    }
  }
}

class PromotionGrant {
  const PromotionGrant({
    required this.id,
    required this.promotionId,
    required this.promotionTitleEn,
    required this.promotionTitleAr,
    required this.userId,
    required this.userName,
    required this.userPhone,
    required this.rewardKind,
    required this.status,
    required this.amountIqd,
    required this.valueIqd,
    this.createdAt,
  });

  final String id;
  final String promotionId;
  final String promotionTitleEn;
  final String promotionTitleAr;
  final String userId;
  final String userName;
  final String userPhone;
  final String rewardKind;
  final String status;
  final int amountIqd;
  final int valueIqd;
  final DateTime? createdAt;

  String title(bool isAr) =>
      isAr && promotionTitleAr.isNotEmpty ? promotionTitleAr : promotionTitleEn;

  factory PromotionGrant.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? const {};
    return PromotionGrant(
      id: doc.id,
      promotionId: '${m['promotionId'] ?? ''}',
      promotionTitleEn: '${m['promotionTitleEn'] ?? ''}',
      promotionTitleAr: '${m['promotionTitleAr'] ?? ''}',
      userId: '${m['userId'] ?? ''}',
      userName: '${m['userName'] ?? ''}',
      userPhone: '${m['userPhone'] ?? ''}',
      rewardKind: '${m['rewardKind'] ?? ''}',
      status: '${m['status'] ?? ''}',
      amountIqd: _int(m['amountIqd']),
      valueIqd: _int(m['valueIqd']),
      createdAt: _date(m['createdAt']),
    );
  }
}

class PromotionProgress {
  const PromotionProgress({
    required this.userId,
    required this.userName,
    required this.userPhone,
    required this.rides,
    required this.windowRides,
    required this.target,
    required this.rewardsCount,
    this.updatedAt,
  });

  final String userId;
  final String userName;
  final String userPhone;
  final int rides;
  final int windowRides;
  final int target;
  final int rewardsCount;
  final DateTime? updatedAt;

  factory PromotionProgress.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? const {};
    return PromotionProgress(
      userId: '${m['userId'] ?? ''}',
      userName: '${m['userName'] ?? ''}',
      userPhone: '${m['userPhone'] ?? ''}',
      rides: _int(m['rides']),
      windowRides: _int(m['windowRides']),
      target: _int(m['target']),
      rewardsCount: _int(m['rewardsCount']),
      updatedAt: _date(m['updatedAt']),
    );
  }
}

class PromotionRules {
  const PromotionRules({
    this.enabled = true,
    this.minDistanceKm = 0.3,
    this.minDurationMinutes = 2,
    this.maxQualifyingRidesPerCustomerPerDay = 10,
    this.maxQualifyingRidesPerDriverPerDay = 40,
    this.maxRidesSamePairPerDay = 3,
    this.blockSamePhone = true,
  });

  final bool enabled;
  final double minDistanceKm;
  final double minDurationMinutes;
  final int maxQualifyingRidesPerCustomerPerDay;
  final int maxQualifyingRidesPerDriverPerDay;
  final int maxRidesSamePairPerDay;
  final bool blockSamePhone;

  factory PromotionRules.fromMap(Map<String, dynamic>? m) {
    if (m == null) return const PromotionRules();
    const d = PromotionRules();
    return PromotionRules(
      enabled: m['enabled'] != false,
      minDistanceKm: _optDouble(m['minDistanceKm']) ?? d.minDistanceKm,
      minDurationMinutes: _optDouble(m['minDurationMinutes']) ?? d.minDurationMinutes,
      maxQualifyingRidesPerCustomerPerDay:
          _optInt(m['maxQualifyingRidesPerCustomerPerDay']) ?? d.maxQualifyingRidesPerCustomerPerDay,
      maxQualifyingRidesPerDriverPerDay:
          _optInt(m['maxQualifyingRidesPerDriverPerDay']) ?? d.maxQualifyingRidesPerDriverPerDay,
      maxRidesSamePairPerDay: _optInt(m['maxRidesSamePairPerDay']) ?? d.maxRidesSamePairPerDay,
      blockSamePhone: m['blockSamePhone'] != false,
    );
  }

  Map<String, dynamic> toPayload() => {
        'enabled': enabled,
        'minDistanceKm': minDistanceKm,
        'minDurationMinutes': minDurationMinutes,
        'maxQualifyingRidesPerCustomerPerDay': maxQualifyingRidesPerCustomerPerDay,
        'maxQualifyingRidesPerDriverPerDay': maxQualifyingRidesPerDriverPerDay,
        'maxRidesSamePairPerDay': maxRidesSamePairPerDay,
        'blockSamePhone': blockSamePhone,
      };
}

class FlaggedRide {
  const FlaggedRide({
    required this.rideId,
    required this.rideNumber,
    required this.customerId,
    required this.driverId,
    required this.reasons,
    required this.distanceKm,
    required this.fareAmountIqd,
    this.createdAt,
  });

  final String rideId;
  final String rideNumber;
  final String customerId;
  final String driverId;
  final List<String> reasons;
  final double distanceKm;
  final int fareAmountIqd;
  final DateTime? createdAt;

  factory FlaggedRide.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? const {};
    return FlaggedRide(
      rideId: doc.id,
      rideNumber: '${m['rideNumber'] ?? ''}',
      customerId: '${m['customerId'] ?? ''}',
      driverId: '${m['driverId'] ?? ''}',
      reasons: _strings(m['reasons']),
      distanceKm: _optDouble(m['distanceKm']) ?? 0,
      fareAmountIqd: _int(m['fareAmountIqd']),
      createdAt: _date(m['createdAt']),
    );
  }
}

String fraudReasonLabel(String reason, bool isAr) {
  switch (reason) {
    case 'short_distance':
      return isAr ? 'مسافة قصيرة جداً' : 'Too short';
    case 'short_duration':
      return isAr ? 'مدة قصيرة جداً' : 'Too quick';
    case 'customer_daily_limit':
      return isAr ? 'تجاوز حد الزبون اليومي' : 'Customer daily limit';
    case 'driver_daily_limit':
      return isAr ? 'تجاوز حد السائق اليومي' : 'Driver daily limit';
    case 'same_pair_limit':
      return isAr ? 'نفس الزبون والسائق مراراً' : 'Same customer & driver repeatedly';
    case 'same_phone':
      return isAr ? 'نفس رقم الهاتف' : 'Same phone number';
    case 'self_ride':
      return isAr ? 'السائق هو الزبون' : 'Driver is the customer';
    default:
      return reason;
  }
}

/// Expense totals from promotionStats/{totals | YYYY-MM}.
class PromotionExpenseStats {
  const PromotionExpenseStats(this.raw);
  final Map<String, dynamic> raw;

  int value(String field) => _int(raw[field]);
  int count(String field) => _int(raw['${field}Count']);

  static const helloxFields = [
    'customerFreeRidesIqd',
    'legacyLoyaltyIqd',
    'customerCashIqd',
    'customerDiscountHelloxIqd',
    'welcomeCreditIqd',
    'driverBonusIqd',
    'driverCreditIqd',
    'driverCommissionDiscountIqd',
  ];

  int get helloxTotal => helloxFields.fold(0, (total, f) => total + value(f));
  int get driverFundedDiscounts => value('customerDiscountDriverIqd');
}

String expenseFieldLabel(String field, bool isAr) {
  switch (field) {
    case 'customerFreeRidesIqd':
      return isAr ? 'مشاوير مجانية (عروض)' : 'Free rides (promotions)';
    case 'legacyLoyaltyIqd':
      return isAr ? 'مشاوير مجانية (برنامج الولاء)' : 'Free rides (loyalty program)';
    case 'customerCashIqd':
      return isAr ? 'مكافآت نقدية للزبائن' : 'Customer cash rewards';
    case 'customerDiscountHelloxIqd':
      return isAr ? 'خصومات تدفعها HELLOX' : 'Discounts paid by HELLOX';
    case 'customerDiscountDriverIqd':
      return isAr ? 'خصومات يتحملها السائق' : 'Discounts covered by drivers';
    case 'welcomeCreditIqd':
      return isAr ? 'رصيد ترحيبي للسائقين' : 'Driver welcome credit';
    case 'driverBonusIqd':
      return isAr ? 'مكافآت المشاوير للسائقين' : 'Driver ride bonuses';
    case 'driverCreditIqd':
      return isAr ? 'رصيد ترويجي للسائقين' : 'Driver promotional credit';
    case 'driverCommissionDiscountIqd':
      return isAr ? 'خصومات العمولة' : 'Commission discounts';
    default:
      return field;
  }
}
