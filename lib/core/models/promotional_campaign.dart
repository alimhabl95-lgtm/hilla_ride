/// Server-authoritative promotional discount math.
///
/// The maximum discount is a subsidy cap. A higher fare stays eligible and
/// the customer pays the remainder. Nothing here is hardcoded to 2,000 IQD.
const int promotionalMinAppBuild = 197;

enum CampaignDiscountType { fixed, percent, freeRide }

enum CampaignRideScope { local, crossArea, both }

enum CampaignAudience { all, newCustomers, existingCustomers }

enum CampaignStatus { draft, scheduled, active, paused, stopped, completed }

enum CampaignBlockReason {
  none,
  disabled,
  inactive,
  expired,
  notStarted,
  ridesExhausted,
  budgetExhausted,
  customerLimit,
  area,
  scope,
  audience,
  version,
  stacking,
}

class PromotionalCampaign {
  const PromotionalCampaign({
    required this.id,
    required this.name,
    this.descriptionAr = '',
    this.descriptionEn = '',
    this.imageUrl = '',
    this.discountType = CampaignDiscountType.fixed,
    this.percent = 0,
    required this.maxDiscountIqd,
    required this.rideLimit,
    required this.maxRidesPerCustomer,
    required this.budgetIqd,
    this.areaIds = const [],
    this.allAreas = false,
    this.scope = CampaignRideScope.both,
    this.audience = CampaignAudience.all,
    this.status = CampaignStatus.draft,
    this.allowStacking = false,
    this.notifyCustomers = false,
    this.enabled = false,
    this.reservedRides = 0,
    this.completedRides = 0,
    this.cancelledRides = 0,
    this.reservedBudgetIqd = 0,
    this.spentBudgetIqd = 0,
    this.startAt,
    this.endAt,
  });

  final String id;
  final String name;
  final String descriptionAr;
  final String descriptionEn;
  final String imageUrl;
  final CampaignDiscountType discountType;
  final int percent;
  final int maxDiscountIqd;
  final int rideLimit;
  final int maxRidesPerCustomer;
  final int budgetIqd;
  final List<String> areaIds;
  final bool allAreas;
  final CampaignRideScope scope;
  final CampaignAudience audience;
  final CampaignStatus status;
  final bool allowStacking;
  final bool notifyCustomers;
  /// Master switch. A campaign document alone does not change fares.
  final bool enabled;
  final int reservedRides;
  final int completedRides;
  final int cancelledRides;
  final int reservedBudgetIqd;
  final int spentBudgetIqd;
  final DateTime? startAt;
  final DateTime? endAt;

  int get remainingRides =>
      (rideLimit - reservedRides - completedRides).clamp(0, rideLimit);

  int get remainingBudgetIqd =>
      (budgetIqd - reservedBudgetIqd - spentBudgetIqd).clamp(0, budgetIqd);
}

class PromotionalFareQuote {
  const PromotionalFareQuote({
    required this.originalFareIqd,
    required this.discountIqd,
    required this.customerPaysIqd,
    required this.companyCompensationIqd,
    this.campaignId = '',
    this.campaignName = '',
  });

  final int originalFareIqd;
  final int discountIqd;
  final int customerPaysIqd;
  final int companyCompensationIqd;
  final String campaignId;
  final String campaignName;

  bool get isFree => customerPaysIqd == 0 && discountIqd > 0;
}

class DriverPromotionalSettlement {
  const DriverPromotionalSettlement({
    required this.originalFareIqd,
    required this.customerPaymentIqd,
    required this.companyCompensationIqd,
    required this.commissionIqd,
    required this.netEarningsIqd,
  });

  final int originalFareIqd;
  final int customerPaymentIqd;
  final int companyCompensationIqd;
  final int commissionIqd;
  final int netEarningsIqd;
}

class CampaignReservationResult {
  const CampaignReservationResult({
    required this.accepted,
    this.reason = CampaignBlockReason.none,
    this.reservedRides = 0,
    this.reservedBudgetIqd = 0,
  });

  final bool accepted;
  final CampaignBlockReason reason;
  final int reservedRides;
  final int reservedBudgetIqd;
}

int promotionalDiscountIqd({
  required int originalFareIqd,
  required int maxDiscountIqd,
  CampaignDiscountType type = CampaignDiscountType.fixed,
  int percent = 0,
}) {
  final fare = originalFareIqd < 0 ? 0 : originalFareIqd;
  final cap = maxDiscountIqd < 0 ? 0 : maxDiscountIqd;
  if (fare == 0) return 0;
  if (type == CampaignDiscountType.percent) {
    final rate = percent.clamp(0, 100);
    final raw = (fare * rate / 100).round();
    final limited = cap > 0 ? (raw < cap ? raw : cap) : raw;
    return limited < fare ? limited : fare;
  }
  if (cap == 0) return 0;
  return cap < fare ? cap : fare;
}

PromotionalFareQuote quotePromotionalFare({
  required int originalFareIqd,
  required int maxDiscountIqd,
  CampaignDiscountType type = CampaignDiscountType.fixed,
  int percent = 0,
  String campaignId = '',
  String campaignName = '',
}) {
  final discount = promotionalDiscountIqd(
    originalFareIqd: originalFareIqd,
    maxDiscountIqd: maxDiscountIqd,
    type: type,
    percent: percent,
  );
  final pays = originalFareIqd - discount;
  return PromotionalFareQuote(
    originalFareIqd: originalFareIqd,
    discountIqd: discount,
    customerPaysIqd: pays < 0 ? 0 : pays,
    companyCompensationIqd: discount,
    campaignId: campaignId,
    campaignName: campaignName,
  );
}

DriverPromotionalSettlement settleDriverPromotionalRide({
  required int originalFareIqd,
  required int discountIqd,
  required num commissionPercent,
}) {
  final original = originalFareIqd < 0 ? 0 : originalFareIqd;
  final discount = discountIqd.clamp(0, original);
  final percent = commissionPercent < 0
      ? 0
      : (commissionPercent > 100 ? 100 : commissionPercent);
  final commission = (original * percent / 100).round();
  return DriverPromotionalSettlement(
    originalFareIqd: original,
    customerPaymentIqd: original - discount,
    companyCompensationIqd: discount,
    commissionIqd: commission,
    netEarningsIqd: original - commission,
  );
}

CampaignBlockReason campaignEligibility({
  required PromotionalCampaign campaign,
  required int appBuild,
  required String pickupAreaId,
  required String destinationAreaId,
  required int customerCompletedRides,
  required int customerReservedOrCompleted,
  required bool otherDiscountApplied,
  DateTime? now,
}) {
  if (!campaign.enabled) return CampaignBlockReason.disabled;
  if (appBuild < promotionalMinAppBuild) return CampaignBlockReason.version;
  if (otherDiscountApplied && !campaign.allowStacking) {
    return CampaignBlockReason.stacking;
  }
  if (campaign.status == CampaignStatus.paused ||
      campaign.status == CampaignStatus.stopped ||
      campaign.status == CampaignStatus.draft ||
      campaign.status == CampaignStatus.completed) {
    return CampaignBlockReason.inactive;
  }
  final moment = now ?? DateTime.now().toUtc();
  if (campaign.startAt != null && moment.isBefore(campaign.startAt!)) {
    return CampaignBlockReason.notStarted;
  }
  if (campaign.endAt != null && !moment.isBefore(campaign.endAt!)) {
    return CampaignBlockReason.expired;
  }
  if (campaign.status != CampaignStatus.active &&
      campaign.status != CampaignStatus.scheduled) {
    return CampaignBlockReason.inactive;
  }
  if (campaign.status == CampaignStatus.scheduled &&
      campaign.startAt != null &&
      moment.isBefore(campaign.startAt!)) {
    return CampaignBlockReason.notStarted;
  }
  if (!campaign.allAreas && !campaign.areaIds.contains(pickupAreaId)) {
    return CampaignBlockReason.area;
  }
  final crossArea =
      destinationAreaId.isNotEmpty && destinationAreaId != pickupAreaId;
  if (campaign.scope == CampaignRideScope.local && crossArea) {
    return CampaignBlockReason.scope;
  }
  if (campaign.scope == CampaignRideScope.crossArea && !crossArea) {
    return CampaignBlockReason.scope;
  }
  if (campaign.audience == CampaignAudience.newCustomers &&
      customerCompletedRides > 0) {
    return CampaignBlockReason.audience;
  }
  if (campaign.audience == CampaignAudience.existingCustomers &&
      customerCompletedRides <= 0) {
    return CampaignBlockReason.audience;
  }
  if (customerReservedOrCompleted >= campaign.maxRidesPerCustomer) {
    return CampaignBlockReason.customerLimit;
  }
  if (campaign.remainingRides < 1) return CampaignBlockReason.ridesExhausted;
  return CampaignBlockReason.none;
}

CampaignReservationResult reservePromotionalAllowance({
  required int rideLimit,
  required int budgetIqd,
  required int reservedRides,
  required int completedRides,
  required int reservedBudgetIqd,
  required int spentBudgetIqd,
  required int discountIqd,
}) {
  final discount = discountIqd < 0 ? 0 : discountIqd;
  final ridesLeft = rideLimit - reservedRides - completedRides;
  final budgetLeft = budgetIqd - reservedBudgetIqd - spentBudgetIqd;
  if (ridesLeft < 1) {
    return const CampaignReservationResult(
      accepted: false,
      reason: CampaignBlockReason.ridesExhausted,
    );
  }
  if (discount <= 0 || budgetLeft < discount) {
    return const CampaignReservationResult(
      accepted: false,
      reason: CampaignBlockReason.budgetExhausted,
    );
  }
  return CampaignReservationResult(
    accepted: true,
    reservedRides: reservedRides + 1,
    reservedBudgetIqd: reservedBudgetIqd + discount,
  );
}

/// Releases a pending hold. Completed usage is left untouched.
({int reservedRides, int reservedBudgetIqd, int cancelledRides})
releasePromotionalReservation({
  required int reservedRides,
  required int reservedBudgetIqd,
  required int cancelledRides,
  required int discountIqd,
}) {
  final discount = discountIqd < 0 ? 0 : discountIqd;
  return (
    reservedRides: (reservedRides - 1).clamp(0, reservedRides),
    reservedBudgetIqd: (reservedBudgetIqd - discount).clamp(0, reservedBudgetIqd),
    cancelledRides: cancelledRides + 1,
  );
}

/// Moves a hold into spent. A second call must not be made for the same ride.
({int reservedRides, int completedRides, int reservedBudgetIqd, int spentBudgetIqd})
consumePromotionalReservation({
  required int reservedRides,
  required int completedRides,
  required int reservedBudgetIqd,
  required int spentBudgetIqd,
  required int discountIqd,
}) {
  final discount = discountIqd < 0 ? 0 : discountIqd;
  return (
    reservedRides: (reservedRides - 1).clamp(0, reservedRides),
    completedRides: completedRides + 1,
    reservedBudgetIqd: (reservedBudgetIqd - discount).clamp(0, reservedBudgetIqd),
    spentBudgetIqd: spentBudgetIqd + discount,
  );
}

/// Flags for manual review. These never ban an account by themselves.
List<String> promotionalAbuseFlags({
  required int accountAgeMinutes,
  required int customerCampaignRides,
  required int pairCampaignRides,
  required int cancelledCampaignRides,
  required int rideDurationSeconds,
}) {
  final flags = <String>[];
  if (accountAgeMinutes >= 0 && accountAgeMinutes < 60) {
    flags.add('new_account');
  }
  if (customerCampaignRides >= 3) flags.add('repeated_customer');
  if (pairCampaignRides >= 3) flags.add('repeated_customer_driver_pair');
  if (cancelledCampaignRides >= 3) flags.add('repeated_cancellation');
  if (rideDurationSeconds >= 0 && rideDurationSeconds < 60) {
    flags.add('very_short_ride');
  }
  return flags;
}
