/// Remote fare-escalation settings stored on `config/pricing`.
/// A missing document or invalid setting leaves the feature off.
class FareEscalationConfig {
  const FareEscalationConfig({
    required this.enabled,
    required this.minDistanceKm,
    required this.maxDistanceKm,
    required this.stage1Iqd,
    required this.stage2Iqd,
    required this.stage3Iqd,
    required this.maxAdditionalIqd,
    required this.waitSeconds,
    required this.maxSearchSeconds,
    required this.areaIds,
    required this.commissionMode,
  });

  static const driverKeepsExtra = 'driver_keeps_extra';
  static const commissionOnFinal = 'commission_on_final';

  final bool enabled;
  final double minDistanceKm;
  final double maxDistanceKm;
  final int stage1Iqd;
  final int stage2Iqd;
  final int stage3Iqd;
  final int maxAdditionalIqd;
  final int waitSeconds;
  final int maxSearchSeconds;
  final List<String> areaIds;
  final String commissionMode;

  static const disabled = FareEscalationConfig(
    enabled: false,
    minDistanceKm: 8,
    maxDistanceKm: 20,
    stage1Iqd: 500,
    stage2Iqd: 1000,
    stage3Iqd: 1500,
    maxAdditionalIqd: 1500,
    waitSeconds: 60,
    maxSearchSeconds: 240,
    areaIds: [],
    commissionMode: '',
  );

  bool get hasCommissionMode =>
      commissionMode == driverKeepsExtra || commissionMode == commissionOnFinal;

  List<String> get errors {
    final found = <String>[];
    if (maxDistanceKm <= minDistanceKm || maxDistanceKm > 100) {
      found.add('max_distance');
    }
    if (!(stage1Iqd > 0 && stage2Iqd > stage1Iqd && stage3Iqd > stage2Iqd)) {
      found.add('stages');
    }
    if (stage3Iqd > maxAdditionalIqd) found.add('max_additional');
    if (waitSeconds < 15 || waitSeconds > 180) found.add('wait');
    if (maxSearchSeconds < 240 || maxSearchSeconds > 900) {
      found.add('search_duration');
    }
    if (maxSearchSeconds < waitSeconds * 4) found.add('final_stage_time');
    if (commissionMode.isNotEmpty && !hasCommissionMode) {
      found.add('commission_mode');
    }
    return found;
  }

  bool get canOfferToCustomer =>
      enabled && errors.isEmpty && hasCommissionMode && areaIds.isNotEmpty;

  bool offersFor({
    required double distanceKm,
    required String subDistrictId,
    required bool loyaltyOrReferral,
  }) {
    if (!canOfferToCustomer || loyaltyOrReferral) return false;
    if (!areaIds.contains(subDistrictId)) return false;
    return distanceKm > minDistanceKm && distanceKm <= maxDistanceKm;
  }

  int get maximumFareIncreaseIqd => maxAdditionalIqd;

  Map<String, dynamic> toMap() {
    return {
      'enabled': enabled,
      'minDistanceKm': minDistanceKm,
      'maxDistanceKm': maxDistanceKm,
      'stage1Iqd': stage1Iqd,
      'stage2Iqd': stage2Iqd,
      'stage3Iqd': stage3Iqd,
      'maxAdditionalIqd': maxAdditionalIqd,
      'waitSeconds': waitSeconds,
      'maxSearchSeconds': maxSearchSeconds,
      'areaIds': areaIds,
      'commissionMode': commissionMode,
    };
  }

  factory FareEscalationConfig.fromMap(Map<String, dynamic>? data) {
    if (data == null) return disabled;
    int asInt(dynamic value, int fallback) {
      final n = value is num ? value.toInt() : int.tryParse('$value');
      return n ?? fallback;
    }

    double asDouble(dynamic value, double fallback) {
      final n = value is num ? value.toDouble() : double.tryParse('$value');
      return n ?? fallback;
    }

    final areas = data['areaIds'];
    return FareEscalationConfig(
      enabled: data['enabled'] == true,
      minDistanceKm: asDouble(data['minDistanceKm'], 8),
      maxDistanceKm: asDouble(data['maxDistanceKm'], 20),
      stage1Iqd: asInt(data['stage1Iqd'], 500),
      stage2Iqd: asInt(data['stage2Iqd'], 1000),
      stage3Iqd: asInt(data['stage3Iqd'], 1500),
      maxAdditionalIqd: asInt(data['maxAdditionalIqd'], 1500),
      waitSeconds: asInt(data['waitSeconds'], 60),
      maxSearchSeconds: asInt(data['maxSearchSeconds'], 240),
      areaIds: areas is List
          ? areas.map((id) => id.toString().trim()).where((id) => id.isNotEmpty).toList()
          : const [],
      commissionMode: (data['commissionMode'] ?? '').toString().trim(),
    );
  }
}
