class Announcement {
  const Announcement({
    required this.id,
    required this.audience,
    required this.title,
    required this.body,
    this.createdAt,
    this.showAsBanner = false,
    this.showOnDriverDashboard = false,
    this.isActive = true,
    this.startsAt,
    this.expiresAt,
    this.imageUrl,
    this.iconKey,
    this.promotionId,
    this.ridesRequired = 0,
    this.titleAr = '',
    this.titleEn = '',
    this.bodyAr = '',
    this.bodyEn = '',
    this.audienceSegment = 'all',
    this.firstRegisteredCount,
    this.registrationCutoffAt,
    this.rewardValueAr = '',
    this.rewardValueEn = '',
    this.promotionType = '',
    this.competitionId = '',
  });

  final String id;
  final String audience;
  final String title;
  final String body;
  final DateTime? createdAt;
  final bool showAsBanner;
  final bool showOnDriverDashboard;
  final bool isActive;
  final DateTime? startsAt;
  final DateTime? expiresAt;
  final String? imageUrl;
  final String? iconKey;
  final String? promotionId;
  final int ridesRequired;
  final String titleAr;
  final String titleEn;
  final String bodyAr;
  final String bodyEn;
  final String audienceSegment;
  final int? firstRegisteredCount;
  final DateTime? registrationCutoffAt;
  final String rewardValueAr;
  final String rewardValueEn;
  final String promotionType;
  final String competitionId;

  String localizedTitle(bool isAr) {
    final preferred = isAr ? titleAr : titleEn;
    final fallback = isAr ? titleEn : titleAr;
    if (preferred.trim().isNotEmpty) return preferred.trim();
    if (fallback.trim().isNotEmpty) return fallback.trim();
    return title.trim();
  }

  String localizedBody(bool isAr) {
    final preferred = isAr ? bodyAr : bodyEn;
    final fallback = isAr ? bodyEn : bodyAr;
    if (preferred.trim().isNotEmpty) return preferred.trim();
    if (fallback.trim().isNotEmpty) return fallback.trim();
    return body.trim();
  }

  String localizedReward(bool isAr) {
    final preferred = isAr ? rewardValueAr : rewardValueEn;
    final fallback = isAr ? rewardValueEn : rewardValueAr;
    if (preferred.trim().isNotEmpty) return preferred.trim();
    return fallback.trim();
  }

  bool visibleToCustomer(DateTime? createdAt, int completedRides) {
    switch (audienceSegment) {
      case 'existing':
        final beforeStart = startsAt != null &&
            createdAt != null &&
            createdAt.isBefore(startsAt!);
        return completedRides > 0 || beforeStart;
      case 'new':
        if (startsAt != null) {
          return createdAt != null && !createdAt.isBefore(startsAt!);
        }
        return completedRides == 0;
      case 'first_registered':
        if (registrationCutoffAt == null) return true;
        return createdAt != null && !createdAt.isAfter(registrationCutoffAt!);
      default:
        return true;
    }
  }

  bool isLiveAt(DateTime now) {
    if (!isActive) return false;
    if (startsAt != null && now.isBefore(startsAt!)) return false;
    if (expiresAt != null && now.isAfter(expiresAt!)) return false;
    return hasDisplayTitle;
  }

  bool get hasDisplayTitle =>
      title.trim().isNotEmpty ||
      titleAr.trim().isNotEmpty ||
      titleEn.trim().isNotEmpty;

  bool isExpiredAt(DateTime now) =>
      !isActive || (expiresAt != null && now.isAfter(expiresAt!));

  bool isUpcomingAt(DateTime now) =>
      isActive && startsAt != null && now.isBefore(startsAt!);

  factory Announcement.fromMap(String id, Map<String, dynamic> data) {
    final showAsBanner = data['showAsBanner'];
    final showOnDriverDashboard = data['showOnDriverDashboard'];
    final isActiveRaw = data['isActive'];
    return Announcement(
      id: id,
      audience: data['audience'] as String? ?? '',
      title: data['title'] as String? ?? '',
      body: data['body'] as String? ?? '',
      createdAt: (data['createdAt'] as dynamic)?.toDate() as DateTime?,
      showAsBanner: showAsBanner == true ||
          showAsBanner == 1 ||
          '$showAsBanner'.toLowerCase() == 'true',
      showOnDriverDashboard: showOnDriverDashboard == true ||
          showOnDriverDashboard == 1 ||
          '$showOnDriverDashboard'.toLowerCase() == 'true',
      isActive: isActiveRaw == null ||
          isActiveRaw == true ||
          isActiveRaw == 1 ||
          '$isActiveRaw'.toLowerCase() == 'true',
      startsAt: (data['startsAt'] as dynamic)?.toDate() as DateTime?,
      expiresAt: (data['expiresAt'] as dynamic)?.toDate() as DateTime?,
      imageUrl: data['imageUrl'] as String?,
      iconKey: data['iconKey'] as String?,
      promotionId: data['promotionId'] as String?,
      ridesRequired: (data['ridesRequired'] as num?)?.toInt() ??
          (data['target'] as num?)?.toInt() ??
          0,
      titleAr: '${data['titleAr'] ?? ''}',
      titleEn: '${data['titleEn'] ?? ''}',
      bodyAr: '${data['bodyAr'] ?? ''}',
      bodyEn: '${data['bodyEn'] ?? ''}',
      audienceSegment: '${data['audienceSegment'] ?? 'all'}',
      firstRegisteredCount: (data['firstRegisteredCount'] as num?)?.toInt(),
      registrationCutoffAt:
          (data['registrationCutoffAt'] as dynamic)?.toDate() as DateTime?,
      rewardValueAr: '${data['rewardValueAr'] ?? ''}',
      rewardValueEn: '${data['rewardValueEn'] ?? ''}',
      promotionType: '${data['promotionType'] ?? ''}',
      competitionId: '${data['competitionId'] ?? ''}'.trim(),
    );
  }
}
