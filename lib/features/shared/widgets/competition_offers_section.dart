import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';

/// Live competitions inside the existing Offers & Rewards screen.
/// Reads only the signed-in user's own entry. Other participants stay private.
class CompetitionOffersSection extends StatelessWidget {
  const CompetitionOffersSection({
    super.key,
    required this.audience,
    required this.userId,
    required this.provinceId,
    required this.districtId,
    required this.subDistrictId,
  });

  final String audience;
  final String userId;
  final String provinceId;
  final String districtId;
  final String subDistrictId;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('competitions')
          .where('audienceKey', isEqualTo: '${audience}_visible')
          .limit(20)
          .snapshots(),
      builder: (context, snapshot) {
        final docs = (snapshot.data?.docs ?? const [])
            .where((doc) => _areaMatches(doc.data()))
            .toList();
        if (docs.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isAr ? 'المسابقات' : 'Competitions',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppBrandAssets.brandNavy,
                  ),
            ),
            const SizedBox(height: 8),
            for (final doc in docs) ...[
              _CompetitionOfferCard(
                competitionId: doc.id,
                data: doc.data(),
                userId: userId,
              ),
              const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }

  bool _areaMatches(Map<String, dynamic> data) {
    final sub = '${data['subDistrictId'] ?? ''}'.trim();
    final district = '${data['districtId'] ?? ''}'.trim();
    final province = '${data['provinceId'] ?? ''}'.trim();
    if (sub.isNotEmpty) return subDistrictId == sub;
    if (district.isNotEmpty) return districtId == district;
    if (province.isNotEmpty) return provinceId == province;
    return true;
  }
}

class _CompetitionOfferCard extends StatelessWidget {
  const _CompetitionOfferCard({
    required this.competitionId,
    required this.data,
    required this.userId,
  });

  final String competitionId;
  final Map<String, dynamic> data;
  final String userId;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('competitions')
          .doc(competitionId)
          .collection('entries')
          .doc(userId)
          .snapshots(),
      builder: (context, snapshot) {
        final entry = snapshot.data?.data();
        return AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _text(data, isAr ? 'titleAr' : 'titleEn'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppBrandAssets.brandNavy,
                    ),
              ),
              if (_text(data, isAr ? 'bodyAr' : 'bodyEn').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(_text(data, isAr ? 'bodyAr' : 'bodyEn')),
              ],
              const SizedBox(height: 8),
              Text('${isAr ? 'البداية' : 'Starts'}: ${_date(data['startsAt'])}'),
              Text('${isAr ? 'النهاية' : 'Ends'}: ${_date(data['endsAt'])}'),
              Text('${isAr ? 'الوقت المتبقي' : 'Time remaining'}: ${_remaining(data['endsAt'], isAr)}'),
              Text(
                '${isAr ? 'عدد الفائزين' : 'Winners'}: ${data['winnerCount'] ?? 0}',
              ),
              Text(_prizes(data['prizeAmountsIqd'], isAr)),
              Text(
                '${isAr ? 'الحد الأدنى للمشاوير المدفوعة' : 'Minimum completed paid rides'}: ${data['minCompletedPaidRides'] ?? 0}',
              ),
              Text(
                '${isAr ? 'مشاويرك المؤهلة' : 'Your eligible rides'}: ${(entry?['paidRideCount'] as num?)?.toInt() ?? 0}',
              ),
              Text(
                '${isAr ? 'ترتيبك' : 'Your ranking'}: ${_rank(entry, isAr)}',
              ),
              Text(
                '${isAr ? 'الأهلية' : 'Eligibility'}: ${_eligibility(data, entry, isAr)}',
              ),
              const SizedBox(height: 8),
              Text(
                isAr ? 'الشروط' : 'Rules',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(_rules(data, isAr)),
              if (_finished(data)) ...[
                const SizedBox(height: 8),
                Text(
                  '${isAr ? 'النتيجة' : 'Final result'}: ${_result(data, entry, isAr)}',
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  String _text(Map<String, dynamic> source, String key) =>
      '${source[key] ?? ''}'.trim();

  String _date(dynamic value) {
    if (value is! Timestamp) return '—';
    final date = value.toDate().toLocal();
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  String _remaining(dynamic value, bool isAr) {
    if (value is! Timestamp) return '—';
    final left = value.toDate().difference(DateTime.now());
    if (left.isNegative) return isAr ? 'انتهت' : 'Ended';
    final days = left.inDays;
    final hours = left.inHours.remainder(24);
    if (days > 0) return isAr ? '$days يوم و $hours ساعة' : '$days d $hours h';
    return isAr ? '${left.inHours} ساعة' : '${left.inHours} h';
  }

  String _prizes(dynamic raw, bool isAr) {
    final prizes = raw is List ? raw : const [];
    if (prizes.isEmpty) return isAr ? 'الجوائز: —' : 'Prizes: —';
    final lines = <String>[
      for (var i = 0; i < prizes.length; i++)
        '${isAr ? 'المركز' : 'Rank'} ${i + 1}: $prizes[i] ${isAr ? 'د.ع' : 'IQD'}',
    ];
    return lines.join('\n');
  }

  String _rank(Map<String, dynamic>? entry, bool isAr) {
    final count = (entry?['paidRideCount'] as num?)?.toInt() ?? 0;
    final rank = (entry?['rank'] as num?)?.toInt();
    if (count <= 0 || rank == null || rank <= 0) {
      return isAr ? 'لا يوجد ترتيب بعد' : 'No ranking yet';
    }
    return '$rank';
  }

  String _eligibility(
    Map<String, dynamic> competition,
    Map<String, dynamic>? entry,
    bool isAr,
  ) {
    final minRides = (competition['minCompletedPaidRides'] as num?)?.toInt() ?? 1;
    final count = (entry?['paidRideCount'] as num?)?.toInt() ?? 0;
    if (count >= minRides) return isAr ? 'مؤهل' : 'Eligible';
    final left = minRides - count;
    return isAr ? 'ينقصك $left مشاوير' : '$left more paid rides needed';
  }

  String _rules(Map<String, dynamic> competition, bool isAr) {
    final custom = _text(competition, isAr ? 'rulesAr' : 'rulesEn');
    final area = [
      _text(competition, isAr ? 'provinceNameAr' : 'provinceNameEn'),
      _text(competition, isAr ? 'districtNameAr' : 'districtNameEn'),
      _text(competition, isAr ? 'subNameAr' : 'subNameEn'),
    ].where((part) => part.isNotEmpty).join(' • ');
    final generated = isAr
        ? 'تُحتسب المشاوير المدفوعة المكتملة فقط. الحد الأدنى ${competition['minCompletedPaidRides'] ?? 1}. الفائزون ${competition['winnerCount'] ?? 0}.${area.isEmpty ? '' : ' المنطقة: $area.'}'
        : 'Only completed paid rides count. Minimum ${competition['minCompletedPaidRides'] ?? 1}. Winners ${competition['winnerCount'] ?? 0}.${area.isEmpty ? '' : ' Area: $area.'}';
    if (custom.isEmpty) return generated;
    return '$custom\n$generated';
  }

  bool _finished(Map<String, dynamic> competition) {
    final status = '${competition['status'] ?? ''}';
    return status == 'pending_approval' || status == 'approved';
  }

  String _result(
    Map<String, dynamic> competition,
    Map<String, dynamic>? entry,
    bool isAr,
  ) {
    final status = '${entry?['rewardStatus'] ?? entry?['paymentStatus'] ?? ''}';
    final prize = (entry?['prizeIqd'] as num?)?.toInt() ?? 0;
    final rank = (entry?['rank'] as num?)?.toInt();
    final label = switch (status) {
      'pending_approval' => isAr ? 'بانتظار الموافقة' : 'Pending approval',
      'approved' => isAr ? 'تمت الموافقة' : 'Approved',
      'paid' => competition['audience'] == 'driver'
          ? (isAr ? 'أضيفت إلى المحفظة' : 'Credited to wallet')
          : (isAr ? 'مدفوعة' : 'Paid'),
      'rejected' => isAr ? 'مرفوضة' : 'Rejected',
      _ => isAr ? 'لم تفز' : 'Not a winner',
    };
    if (prize <= 0) return label;
    return '${isAr ? 'المركز' : 'Rank'} ${rank ?? '—'} • $prize ${isAr ? 'د.ع' : 'IQD'} • $label';
  }
}
