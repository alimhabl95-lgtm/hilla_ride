import 'package:cloud_functions/cloud_functions.dart';

class ReferralService {
  ReferralService({FirebaseFunctions? functions}) : _functions = functions;

  static const downloadUrl = 'https://hello-tiktok-57dc5.web.app/download.html';
  final FirebaseFunctions? _functions;

  HttpsCallable _call(String name, Duration timeout) =>
      (_functions ?? FirebaseFunctions.instanceFor(region: 'us-central1'))
          .httpsCallable(name, options: HttpsCallableOptions(timeout: timeout));

  Future<ReferralDashboard> getDashboard() async {
    final response = await _call(
      'getReferralDashboard',
      const Duration(seconds: 12),
    ).call({});
    final data = response.data;
    if (data is! Map) throw const FormatException('Invalid referral dashboard');
    return ReferralDashboard.fromMap(data);
  }

  Future<void> registerReferral(String code) async {
    final normalized = code.trim().toUpperCase();
    if (normalized.isEmpty) return;
    // Older app versions issued HT-prefixed wallet referral codes. Keep their
    // existing backend behavior separate from the new ride-discount programme.
    if (RegExp(r'^HT[A-HJ-NP-Z2-9]{6}$').hasMatch(normalized)) {
      await _call('applyReferralCode', const Duration(seconds: 8)).call({
        'referralCode': normalized,
      });
      return;
    }
    await _call(
      'registerReferral',
      const Duration(seconds: 8),
    ).call({'code': normalized});
  }

  Future<ReferralRideQuote?> quoteDiscount({
    required int originalFareIqd,
    required String districtId,
    required String subDistrictId,
  }) async {
    if (originalFareIqd <= 0) return null;
    final response =
        await _call('quoteReferralDiscount', const Duration(seconds: 4)).call({
          'originalFareIqd': originalFareIqd,
          'districtId': districtId,
          'subDistrictId': subDistrictId,
        });
    final data = response.data;
    final quote = data is Map ? ReferralRideQuote.tryFromMap(data) : null;
    return quote?.originalFareIqd == originalFareIqd ? quote : null;
  }
}

enum ReferralRewardStatus { available, reserved, redeemed, expired, unknown }

class ReferralReward {
  const ReferralReward({
    required this.id,
    required this.status,
    required this.isFixed,
    required this.value,
    required this.remainingRides,
    required this.reservedRides,
    required this.discountedRides,
    required this.maxDiscountIqd,
    this.expiresAt,
  });

  factory ReferralReward.fromMap(Map data) => ReferralReward(
    id: data['id'] as String? ?? '',
    status: switch (data['status']) {
      'active' || 'available' || 'issued' =>
        _whole(data['reservedRides']) >= _whole(data['remainingRides'])
            ? ReferralRewardStatus.reserved
            : ReferralRewardStatus.available,
      'reserved' => ReferralRewardStatus.reserved,
      'consumed' || 'redeemed' || 'used' => ReferralRewardStatus.redeemed,
      'expired' => ReferralRewardStatus.expired,
      _ => ReferralRewardStatus.unknown,
    },
    isFixed: data['type'] == 'fixed',
    value: _whole(data['value']),
    remainingRides: _whole(data['remainingRides']),
    reservedRides: _whole(data['reservedRides']),
    discountedRides: _whole(data['discountedRides']),
    maxDiscountIqd: _whole(data['maxDiscountIqd']),
    expiresAt: _date(data['expiresAt']),
  );

  final String id;
  final ReferralRewardStatus status;
  final bool isFixed;
  final int value;
  final int remainingRides;
  final int reservedRides;
  final int discountedRides;
  final int maxDiscountIqd;
  final DateTime? expiresAt;
}

class ReferralDashboard {
  const ReferralDashboard({
    required this.enabled,
    required this.code,
    required this.invitedCount,
    required this.pendingCount,
    required this.successfulCount,
    required this.rewards,
    this.signupProgress,
  });

  factory ReferralDashboard.fromMap(Map data) => ReferralDashboard(
    enabled: data['enabled'] == true,
    code: data['code'] as String? ?? '',
    invitedCount: _whole(data['invitedCount']),
    pendingCount: _whole(data['pendingCount']),
    successfulCount: _whole(data['successfulCount']),
    signupProgress: switch (data['signupReferral']) {
      final Map row when row['status'] == 'pending' => (
        completed: _whole(row['completedRides']),
        required: _whole(row['requiredCompletedRides']),
      ),
      _ => null,
    },
    rewards: [
      if (data['rewards'] case final List rows)
        for (final row in rows)
          if (row is Map) ReferralReward.fromMap(row),
    ],
  );

  final bool enabled;
  final String code;
  final int invitedCount;
  final int pendingCount;
  final int successfulCount;
  final List<ReferralReward> rewards;
  final ({int completed, int required})? signupProgress;
}

class ReferralRideQuote {
  const ReferralRideQuote._({
    required this.rewardId,
    required this.originalFareIqd,
    required this.discountIqd,
    required this.finalFareIqd,
  });

  static ReferralRideQuote? tryFromMap(Map data) {
    final rewardId = data['rewardId'];
    final original = _amount(data['originalFareIqd']);
    final discount = _amount(data['discountIqd']);
    final payable = _amount(data['finalFareIqd']);
    if (rewardId is! String ||
        rewardId.trim().isEmpty ||
        original == null ||
        discount == null ||
        payable == null ||
        discount <= 0 ||
        original - discount != payable) {
      return null;
    }
    return ReferralRideQuote._(
      rewardId: rewardId,
      originalFareIqd: original,
      discountIqd: discount,
      finalFareIqd: payable,
    );
  }

  final String rewardId;
  final int originalFareIqd;
  final int discountIqd;
  final int finalFareIqd;
}

int? _amount(Object? value) =>
    value is num && value.isFinite && value >= 0 && value == value.toInt()
    ? value.toInt()
    : null;

int _whole(Object? value) => _amount(value) ?? 0;

DateTime? _date(Object? value) {
  if (value is String) return DateTime.tryParse(value);
  if (value is int && value > 0) {
    return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
  }
  if (value is Map) {
    final seconds = _amount(value['_seconds'] ?? value['seconds']);
    if (seconds != null) {
      return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
    }
  }
  return null;
}
