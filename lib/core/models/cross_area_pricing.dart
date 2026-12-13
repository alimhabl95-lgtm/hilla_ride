import 'package:hilla_ride/core/models/pricing_config.dart';

enum RidePricingCategory { local, crossArea }

/// Pickup and destination areas decide the table. Missing area ids stay
/// local so an unresolved point is not given a cross-area fare.
RidePricingCategory pricingCategoryFor({
  required String? pickupAreaId,
  required String? destinationAreaId,
}) {
  final pickup = pickupAreaId?.trim() ?? '';
  final destination = destinationAreaId?.trim() ?? '';
  if (pickup.isEmpty || destination.isEmpty || pickup == destination) {
    return RidePricingCategory.local;
  }
  return RidePricingCategory.crossArea;
}

/// Problems that must block a save. Distances are kilometres.
List<String> validatePricingBrackets({
  required List<PricingBracket> brackets,
  required double maxDistanceKm,
}) {
  final issues = <String>[];
  if (brackets.isEmpty) {
    issues.add('missing');
    return issues;
  }
  final ordered = [...brackets]..sort((a, b) => a.minKm.compareTo(b.minKm));
  for (final bracket in ordered) {
    if (bracket.maxKm + 1e-9 < bracket.minKm || bracket.priceIqd <= 0) {
      issues.add('invalid');
    }
  }
  for (var i = 1; i < ordered.length; i++) {
    final previous = ordered[i - 1];
    final current = ordered[i];
    if (current.minKm <= previous.maxKm + 1e-9) {
      issues.add('overlap');
    } else if (current.minKm > previous.maxKm + 0.05) {
      issues.add('gap');
    }
  }
  if (maxDistanceKm > fareBracketCoverageKm(ordered) + 1e-6) {
    issues.add('uncovered');
  }
  return issues;
}

/// Area override wins. A missing cross-area table returns null so the
/// caller keeps the existing local pickup price.
PricingConfig? selectCrossAreaPricing({
  PricingConfig? areaOverride,
  PricingConfig? globalDefault,
}) {
  if (areaOverride != null && areaOverride.brackets.isNotEmpty) {
    return areaOverride;
  }
  if (globalDefault != null && globalDefault.brackets.isNotEmpty) {
    return globalDefault;
  }
  return null;
}

RideQuote quoteForCategory({
  required RidePricingCategory category,
  required double distanceKm,
  required PricingConfig local,
  PricingConfig? crossArea,
}) {
  final table = category == RidePricingCategory.crossArea
      ? (crossArea ?? local)
      : local;
  return quoteForDistance(distanceKm, table);
}
