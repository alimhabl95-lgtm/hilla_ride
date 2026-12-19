/// Public competition fields for the in-app notification center only.
/// Does not include entries, ranks, or participant data.
class CompetitionPublic {
  const CompetitionPublic({
    required this.id,
    required this.audience,
    this.titleAr = '',
    this.titleEn = '',
    this.bodyAr = '',
    this.bodyEn = '',
    this.rulesAr = '',
    this.rulesEn = '',
    this.prizeAmountsIqd = const [],
    this.winnerCount = 0,
    this.minCompletedPaidRides = 1,
    this.startsAt,
    this.endsAt,
    this.status = '',
  });

  final String id;
  final String audience;
  final String titleAr;
  final String titleEn;
  final String bodyAr;
  final String bodyEn;
  final String rulesAr;
  final String rulesEn;
  final List<int> prizeAmountsIqd;
  final int winnerCount;
  final int minCompletedPaidRides;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String status;

  String localizedTitle(bool isAr) {
    final preferred = isAr ? titleAr : titleEn;
    final fallback = isAr ? titleEn : titleAr;
    if (preferred.trim().isNotEmpty) return preferred.trim();
    return fallback.trim();
  }

  String localizedBody(bool isAr) {
    final preferred = isAr ? bodyAr : bodyEn;
    final fallback = isAr ? bodyEn : bodyAr;
    if (preferred.trim().isNotEmpty) return preferred.trim();
    return fallback.trim();
  }

  String localizedRules(bool isAr) {
    final preferred = isAr ? rulesAr : rulesEn;
    final fallback = isAr ? rulesEn : rulesAr;
    if (preferred.trim().isNotEmpty) return preferred.trim();
    return fallback.trim();
  }

  bool isExpiredAt(DateTime now) {
    if (endsAt != null && now.isAfter(endsAt!)) return true;
    final normalized = status.trim().toLowerCase();
    return normalized == 'closed' || normalized == 'completed';
  }

  bool isUpcomingAt(DateTime now) {
    return startsAt != null && now.isBefore(startsAt!);
  }

  bool isLiveAt(DateTime now) {
    if (isExpiredAt(now) || isUpcomingAt(now)) return false;
    final normalized = status.trim().toLowerCase();
    if (normalized.isNotEmpty && normalized != 'active') return false;
    return true;
  }

  factory CompetitionPublic.fromMap(String id, Map<String, dynamic> data) {
    final prizesRaw = data['prizeAmountsIqd'];
    final prizes = <int>[];
    if (prizesRaw is List) {
      for (final item in prizesRaw) {
        if (item is num) prizes.add(item.toInt());
      }
    }
    return CompetitionPublic(
      id: id,
      audience: '${data['audience'] ?? ''}',
      titleAr: '${data['titleAr'] ?? ''}',
      titleEn: '${data['titleEn'] ?? ''}',
      bodyAr: '${data['bodyAr'] ?? ''}',
      bodyEn: '${data['bodyEn'] ?? ''}',
      rulesAr: '${data['rulesAr'] ?? ''}',
      rulesEn: '${data['rulesEn'] ?? ''}',
      prizeAmountsIqd: prizes,
      winnerCount: (data['winnerCount'] as num?)?.toInt() ?? 0,
      minCompletedPaidRides:
          (data['minCompletedPaidRides'] as num?)?.toInt() ?? 1,
      startsAt: (data['startsAt'] as dynamic)?.toDate() as DateTime?,
      endsAt: (data['endsAt'] as dynamic)?.toDate() as DateTime?,
      status: '${data['status'] ?? ''}',
    );
  }
}