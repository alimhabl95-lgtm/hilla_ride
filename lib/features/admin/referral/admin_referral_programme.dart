import 'package:cloud_functions/cloud_functions.dart';

enum ReferralRewardType { percent, fixed }

class ReferralRewardConfig {
  const ReferralRewardConfig({
    required this.type,
    required this.value,
    required this.discountedRides,
    required this.maxDiscountIqd,
    required this.validDays,
  });

  factory ReferralRewardConfig.fromWire(Object? data) {
    final map = _object(data, 'reward');
    final type = switch (map['type']) {
      'percent' => ReferralRewardType.percent,
      'fixed' => ReferralRewardType.fixed,
      _ => throw const FormatException('Unknown reward type'),
    };
    return ReferralRewardConfig(
      type: type,
      value: _integer(map, 'value'),
      discountedRides: _integer(map, 'discountedRides'),
      maxDiscountIqd: _nullableInteger(map, 'maxDiscountIqd'),
      validDays: _integer(map, 'validDays'),
    );
  }

  final ReferralRewardType type;
  final int value;
  final int discountedRides;
  final int? maxDiscountIqd;
  final int validDays;

  Map<String, Object?> toWire() => {
    'type': type.name,
    'value': value,
    'discountedRides': discountedRides,
    'maxDiscountIqd': maxDiscountIqd,
    'validDays': validDays,
  };
}

class ReferralProgrammeConfig {
  const ReferralProgrammeConfig({
    required this.enabled,
    required this.requiredCompletedRides,
    required this.referrerReward,
    required this.referredReward,
    required this.eligibleDistrictIds,
    required this.eligibleSubDistrictIds,
    required this.maxRewardedReferrals,
    required this.dailyBudgetIqd,
    required this.weeklyBudgetIqd,
    required this.monthlyBudgetIqd,
  });

  factory ReferralProgrammeConfig.fromWire(Object? data) {
    final map = _object(data, 'config');
    final enabled = map['enabled'];
    if (enabled is! bool) throw const FormatException('Missing enabled flag');
    return ReferralProgrammeConfig(
      enabled: enabled,
      requiredCompletedRides: _integer(map, 'requiredCompletedRides'),
      referrerReward: ReferralRewardConfig.fromWire(map['referrerReward']),
      referredReward: ReferralRewardConfig.fromWire(map['referredReward']),
      eligibleDistrictIds: _ids(map, 'eligibleDistrictIds'),
      eligibleSubDistrictIds: _ids(map, 'eligibleSubDistrictIds'),
      maxRewardedReferrals: _integer(map, 'maxRewardedReferrals'),
      dailyBudgetIqd: _nullableInteger(map, 'dailyBudgetIqd'),
      weeklyBudgetIqd: _nullableInteger(map, 'weeklyBudgetIqd'),
      monthlyBudgetIqd: _nullableInteger(map, 'monthlyBudgetIqd'),
    );
  }

  final bool enabled;
  final int requiredCompletedRides;
  final ReferralRewardConfig referrerReward;
  final ReferralRewardConfig referredReward;
  final List<String> eligibleDistrictIds;
  final List<String> eligibleSubDistrictIds;
  final int maxRewardedReferrals;
  final int? dailyBudgetIqd;
  final int? weeklyBudgetIqd;
  final int? monthlyBudgetIqd;

  Map<String, Object?> toWire() => {
    'enabled': enabled,
    'requiredCompletedRides': requiredCompletedRides,
    'referrerReward': referrerReward.toWire(),
    'referredReward': referredReward.toWire(),
    'eligibleDistrictIds': eligibleDistrictIds,
    'eligibleSubDistrictIds': eligibleSubDistrictIds,
    'maxRewardedReferrals': maxRewardedReferrals,
    'dailyBudgetIqd': dailyBudgetIqd,
    'weeklyBudgetIqd': weeklyBudgetIqd,
    'monthlyBudgetIqd': monthlyBudgetIqd,
  };
}

typedef ReferralReportRow = Map<String, Object?>;

class ReferralReportSection {
  const ReferralReportSection(this.id, this.rows);

  final String id;

  /// Null means not supplied, unlike an explicitly empty result.
  final List<ReferralReportRow>? rows;

  List<String> get columns =>
      <String>{for (final row in rows ?? const []) ...row.keys}.toList();
}

class ReferralSettlement {
  const ReferralSettlement(this.sections);

  factory ReferralSettlement.fromWire(Object? stats, Object? transactions) {
    final sections = <ReferralReportSection>[];
    final summary = stats is Map ? _object(stats, 'stats') : null;
    const counters = {
      'invitedCount',
      'pendingCount',
      'successfulCount',
      'cappedCount',
    };
    bool isLiability(String key) =>
        key.toLowerCase().contains('liability') ||
        key.toLowerCase().contains('liabilities');
    final flatTotals = {
      if (summary != null)
        for (final entry in summary.entries)
          if (counters.contains(entry.key) ||
              (entry.key != 'liabilities' && isLiability(entry.key)))
            entry.key: entry.value,
    };
    final totals = _reportRows(
      'totals',
      summary?['totals'] ?? (flatTotals.isEmpty ? null : flatTotals),
    );
    sections.add(ReferralReportSection('totals', totals));
    if (summary?['liabilities'] != null ||
        !(totals?.any(
              (row) => row.entries.any(
                (entry) => isLiability(entry.key) && entry.value is num,
              ),
            ) ??
            false)) {
      sections.add(
        ReferralReportSection(
          'liabilities',
          _reportRows('totals', summary?['liabilities']),
        ),
      );
    }
    for (final (id, value) in [
      ('periods', summary?['periods'] ?? summary?['budgets']),
      ('serviceAreas', summary?['serviceAreas']),
      ('transactions', transactions),
    ]) {
      sections.add(ReferralReportSection(id, _reportRows(id, value)));
    }
    if (summary != null) {
      final other = {...summary}
        ..remove('totals')
        ..remove('liabilities')
        ..remove('periods')
        ..remove('budgets')
        ..remove('serviceAreas')
        ..removeWhere((key, _) => flatTotals.containsKey(key));
      if (other.isNotEmpty) {
        sections.add(ReferralReportSection('details', [_flatten(other)]));
      }
    }
    return ReferralSettlement(List.unmodifiable(sections));
  }

  final List<ReferralReportSection> sections;

  bool get hasExportableRows =>
      sections.any((section) => section.rows?.isNotEmpty ?? false);

  ReferralSettlement appendTransactions(ReferralSettlement page) {
    final incoming = page.sections
        .where((section) => section.id == 'transactions')
        .firstOrNull
        ?.rows;
    if (incoming == null || incoming.isEmpty) return this;
    return ReferralSettlement([
      for (final section in sections)
        if (section.id == 'transactions')
          ReferralReportSection(section.id, [
            ...{
              for (final row in [...?section.rows, ...incoming]) row['id']: row,
            }.values,
          ])
        else
          section,
    ]);
  }
}

class ReferralProgrammeResponse {
  const ReferralProgrammeResponse({
    required this.config,
    required this.settlement,
    this.preview,
    this.nextTransactionId,
  });

  factory ReferralProgrammeResponse.fromWire(Object? data) {
    final map = _object(data, 'response');
    return ReferralProgrammeResponse(
      config: ReferralProgrammeConfig.fromWire(map['config']),
      preview: map['preview'] is Map
          ? ReferralProgrammePreview.fromWire(
              _object(map['preview'], 'preview'),
            )
          : null,
      settlement: ReferralSettlement.fromWire(
        map['stats'],
        map['transactions'],
      ),
      nextTransactionId: map['nextTransactionId'] as String?,
    );
  }

  final ReferralProgrammeConfig config;
  final ReferralProgrammePreview? preview;
  final ReferralSettlement settlement;
  final String? nextTransactionId;
}

class ReferralProgrammePreview {
  ReferralProgrammePreview.fromWire(ReferralReportRow data)
    : summary = _flatten({...data}..remove('budgets')),
      budgets = _reportRows('periods', data['budgets']);

  final ReferralReportRow summary;
  final List<ReferralReportRow>? budgets;

  bool get isEmpty => summary.isEmpty && (budgets?.isEmpty ?? true);
}

class AdminReferralProgrammeApi {
  const AdminReferralProgrammeApi();

  FirebaseFunctions get _functions =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<ReferralProgrammeResponse> getProgramme() async {
    final result = await _functions
        .httpsCallable('adminGetReferralProgramme')
        .call<Object?>(<String, Object>{});
    return ReferralProgrammeResponse.fromWire(result.data);
  }

  Future<ReferralProgrammeResponse> getTransactionPage(String afterId) async {
    final result = await _functions
        .httpsCallable('adminGetReferralProgramme')
        .call<Object?>({'afterId': afterId});
    return ReferralProgrammeResponse.fromWire(result.data);
  }

  Future<ReferralProgrammeResponse> saveProgramme(
    ReferralProgrammeConfig config, {
    required bool previewOnly,
  }) async {
    final result = await _functions
        .httpsCallable('adminSaveReferralProgramme')
        .call<Object?>({'config': config.toWire(), 'previewOnly': previewOnly});
    return ReferralProgrammeResponse.fromWire(result.data);
  }
}

ReferralReportRow _object(Object? value, String name) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw FormatException('Expected an object for $name');
  }
  return Map<String, Object?>.from(value);
}

int _integer(ReferralReportRow row, String key) {
  final value = row[key];
  if (value is! num ||
      !value.isFinite ||
      value < 0 ||
      value > 9007199254740991 ||
      value % 1 != 0) {
    throw FormatException('Invalid integer for $key');
  }
  return value.toInt();
}

int? _nullableInteger(ReferralReportRow row, String key) =>
    row.containsKey(key) && row[key] == null ? null : _integer(row, key);

List<String> _ids(ReferralReportRow row, String key) {
  final value = row[key];
  if (value is! List || value.any((id) => id is! String || id.trim().isEmpty)) {
    throw FormatException('Invalid list for $key');
  }
  return List.unmodifiable(value.cast<String>());
}

List<ReferralReportRow>? _reportRows(String id, Object? value) {
  if (value is List && value.every((row) => row is Map)) {
    return [for (final row in value) _flatten(_object(row, id))];
  }
  if (value is Map && id != 'transactions') {
    final map = _object(value, id);
    if (map.isEmpty) return [];
    if (id == 'totals') return [_flatten(map)];
    if (map.values.every((row) => row is Map)) {
      final groupKey = id == 'periods' ? 'period' : 'serviceArea';
      return [
        for (final entry in map.entries)
          {groupKey: entry.key, ..._flatten(_object(entry.value, id))},
      ];
    }
  }
  return null;
}

ReferralReportRow _flatten(ReferralReportRow row, [String prefix = '']) => {
  for (final entry in row.entries)
    if (entry.value is Map && (entry.value as Map).isNotEmpty)
      ..._flatten(_object(entry.value, entry.key), '$prefix${entry.key}.')
    else
      '$prefix${entry.key}': entry.value,
};
