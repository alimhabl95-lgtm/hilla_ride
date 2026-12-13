class PricingBracket {
  const PricingBracket({
    required this.minKm,
    required this.maxKm,
    required this.priceIqd,
  });

  final double minKm;
  final double maxKm;
  final int priceIqd;

  Map<String, dynamic> toMap() => {
        'minKm': minKm,
        'maxKm': maxKm,
        'priceIqd': priceIqd,
      };

  factory PricingBracket.fromMap(Map<String, dynamic> map) {
    return PricingBracket(
      minKm: (map['minKm'] as num).toDouble(),
      maxKm: (map['maxKm'] as num).toDouble(),
      priceIqd: (map['priceIqd'] as num).toInt(),
    );
  }

  PricingBracket copyWith({
    double? minKm,
    double? maxKm,
    int? priceIqd,
  }) {
    return PricingBracket(
      minKm: minKm ?? this.minKm,
      maxKm: maxKm ?? this.maxKm,
      priceIqd: priceIqd ?? this.priceIqd,
    );
  }
}

class PricingConfig {
  const PricingConfig({
    required this.maxDistanceKm,
    required this.brackets,
  });

  final double maxDistanceKm;
  final List<PricingBracket> brackets;

  static const defaultMaxDistanceKm = 20.0;

  static const defaultBrackets = [
    PricingBracket(minKm: 0, maxKm: 1.25, priceIqd: 1000),
    PricingBracket(minKm: 1.26, maxKm: 2.0, priceIqd: 2000),
    PricingBracket(minKm: 2.01, maxKm: 3.5, priceIqd: 3000),
    PricingBracket(minKm: 3.51, maxKm: 5.0, priceIqd: 5000),
  ];

  static const defaults = PricingConfig(
    maxDistanceKm: defaultMaxDistanceKm,
    brackets: defaultBrackets,
  );

  Map<String, dynamic> toMap() => {
        'maxDistanceKm': maxDistanceKm,
        'brackets': brackets.map((b) => b.toMap()).toList(),
      };

  String get fingerprint {
    final bracketKey = brackets
        .map(
          (b) =>
              '${b.minKm.toStringAsFixed(2)}|${b.maxKm.toStringAsFixed(2)}|${b.priceIqd}',
        )
        .join(';');
    return '${maxDistanceKm.toStringAsFixed(2)}#$bracketKey';
  }

  factory PricingConfig.fromMap(Map<String, dynamic> map) {
    final rawBrackets = map['brackets'] as List<dynamic>? ?? const [];
    final globalMax = (map['maxTripDistanceKm'] as num?)?.toDouble();
    final areaMax = (map['maxDistanceKm'] as num?)?.toDouble();
    return PricingConfig(
      maxDistanceKm: resolveMaxTripDistanceKm(
        areaMaxDistanceKm: areaMax,
        globalMaxTripDistanceKm: globalMax,
      ),
      brackets: rawBrackets
          .map((item) => PricingBracket.fromMap(item as Map<String, dynamic>))
          .toList(),
    );
  }

  PricingConfig copyWith({
    double? maxDistanceKm,
    List<PricingBracket>? brackets,
  }) {
    return PricingConfig(
      maxDistanceKm: maxDistanceKm ?? this.maxDistanceKm,
      brackets: brackets ?? this.brackets,
    );
  }
}

enum RideQuoteBlock {
  none,
  distanceLimit,
  outsideArea,
  areaUnavailable,
}

class RideQuote {
  const RideQuote({
    required this.distanceKm,
    required this.durationMinutes,
    this.fareIqd,
    this.outOfService = false,
    this.isEstimatedDistance = false,
    this.block = RideQuoteBlock.none,
  });

  final double distanceKm;
  final int durationMinutes;
  final int? fareIqd;
  final bool outOfService;
  final bool isEstimatedDistance;
  final RideQuoteBlock block;

  bool get canBook => !outOfService && fareIqd != null;
}

/// Prices one distance against the admin brackets.
///
/// A trip at or under the maximum is not rejected for a missing bracket
/// when it is shorter than the first bracket: that bracket is the minimum
/// fare. Distances are kilometres.
RideQuote quoteForDistance(
  double distanceKm,
  PricingConfig config, {
  int durationMinutes = 0,
  bool isEstimatedDistance = false,
}) {
  if (distanceKm > config.maxDistanceKm + 1e-6) {
    return RideQuote(
      distanceKm: distanceKm,
      durationMinutes: durationMinutes,
      outOfService: true,
      isEstimatedDistance: isEstimatedDistance,
      block: RideQuoteBlock.distanceLimit,
    );
  }

  final brackets = [...config.brackets]
    ..sort((a, b) => a.minKm.compareTo(b.minKm));
  for (final bracket in brackets) {
    if (distanceKm >= bracket.minKm && distanceKm <= bracket.maxKm + 0.05) {
      return RideQuote(
        distanceKm: distanceKm,
        durationMinutes: durationMinutes,
        fareIqd: bracket.priceIqd,
        isEstimatedDistance: isEstimatedDistance,
      );
    }
  }

  if (brackets.isNotEmpty && distanceKm < brackets.first.minKm) {
    return RideQuote(
      distanceKm: distanceKm,
      durationMinutes: durationMinutes,
      fareIqd: brackets.first.priceIqd,
      isEstimatedDistance: isEstimatedDistance,
    );
  }

  return RideQuote(
    distanceKm: distanceKm,
    durationMinutes: durationMinutes,
    outOfService: true,
    isEstimatedDistance: isEstimatedDistance,
    block: RideQuoteBlock.distanceLimit,
  );
}

/// Booking, quotation and backend validation share this remote maximum.
double resolveMaxTripDistanceKm({
  double? areaMaxDistanceKm,
  double? globalMaxTripDistanceKm,
  double fallback = PricingConfig.defaultMaxDistanceKm,
}) {
  final global = globalMaxTripDistanceKm;
  if (global != null && global > 0) return global;
  final area = areaMaxDistanceKm;
  if (area != null && area > 0) return area;
  return fallback;
}

/// Highest kilometre priced by a fare table.
double fareBracketCoverageKm(Iterable<PricingBracket> brackets) {
  var covered = 0.0;
  for (final bracket in brackets) {
    if (bracket.maxKm > covered) covered = bracket.maxKm;
  }
  return covered;
}

class PricingCoverageGap {
  const PricingCoverageGap({required this.tableId, required this.coveredKm});

  final String tableId;
  final double coveredKm;
}

/// Tables whose brackets stop before [maxTripDistanceKm].
/// An empty set of tables is itself a gap: the cap cannot be raised
/// until at least one pricing table can be checked.
List<PricingCoverageGap> uncoveredPricingTables({
  required double maxTripDistanceKm,
  required Map<String, List<PricingBracket>> tables,
}) {
  if (tables.isEmpty) {
    return const [PricingCoverageGap(tableId: '', coveredKm: 0)];
  }
  final gaps = <PricingCoverageGap>[];
  for (final entry in tables.entries) {
    final covered = fareBracketCoverageKm(entry.value);
    if (maxTripDistanceKm > covered + 1e-6) {
      gaps.add(PricingCoverageGap(tableId: entry.key, coveredKm: covered));
    }
  }
  return gaps;
}

class TripDistanceNotCovered implements Exception {
  const TripDistanceNotCovered(this.gaps);

  final List<PricingCoverageGap> gaps;

  @override
  String toString() =>
      'TripDistanceNotCovered(${gaps.map((gap) => gap.tableId).join(',')})';
}

PricingConfig applyEffectiveMaxTripDistance(
  PricingConfig config, {
  double? globalMaxTripDistanceKm,
}) {
  final max = resolveMaxTripDistanceKm(
    areaMaxDistanceKm: config.maxDistanceKm,
    globalMaxTripDistanceKm: globalMaxTripDistanceKm,
  );
  if (max == config.maxDistanceKm) return config;
  return config.copyWith(maxDistanceKm: max);
}
