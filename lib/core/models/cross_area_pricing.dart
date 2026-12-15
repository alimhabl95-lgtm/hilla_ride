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

/// Directional origin→destination table, then pickup-area override, then
/// the global cross-area default. Missing tables return null so the caller
/// keeps the local pickup price.
PricingConfig? selectCrossAreaPricing({
  PricingConfig? directional,
  PricingConfig? areaOverride,
  PricingConfig? globalDefault,
}) {
  if (directional != null && directional.brackets.isNotEmpty) {
    return directional;
  }
  if (areaOverride != null && areaOverride.brackets.isNotEmpty) {
    return areaOverride;
  }
  if (globalDefault != null && globalDefault.brackets.isNotEmpty) {
    return globalDefault;
  }
  return null;
}

/// Firestore id for an independent A→B table. B→A is a different document.
String crossAreaPairDocId(String originId, String destinationId) {
  final origin = originId.trim();
  final destination = destinationId.trim();
  if (origin.isEmpty || destination.isEmpty || origin == destination) {
    return '';
  }
  return 'cross_area_pricing_${origin}_to_$destination';
}

/// The eight independent Hashimiya directions managed in admin.
const standardDirectionalRoutePairs = <(String, String)>[
  ('shumali', 'madhatiyah'),
  ('madhatiyah', 'shumali'),
  ('madhatiyah', 'hashimiya_center'),
  ('hashimiya_center', 'madhatiyah'),
  ('madhatiyah', 'qasim'),
  ('qasim', 'madhatiyah'),
  ('hashimiya_center', 'qasim'),
  ('qasim', 'hashimiya_center'),
];

/// Where the displayed fare comes from. Does not change quote selection.
enum CrossAreaPriceSource {
  directional,
  originOverride,
  globalDefault,
  localPickup,
}

CrossAreaPriceSource crossAreaPriceSource({
  PricingConfig? directional,
  PricingConfig? originOverride,
  PricingConfig? globalDefault,
}) {
  if (directional != null && directional.brackets.isNotEmpty) {
    return CrossAreaPriceSource.directional;
  }
  if (originOverride != null && originOverride.brackets.isNotEmpty) {
    return CrossAreaPriceSource.originOverride;
  }
  if (globalDefault != null && globalDefault.brackets.isNotEmpty) {
    return CrossAreaPriceSource.globalDefault;
  }
  return CrossAreaPriceSource.localPickup;
}

/// Editor contents for a directional card. Fallback fares are display-only
/// and must not be copied into the independent directional table.
PricingConfig? directionalEditorConfig({
  required CrossAreaPriceSource source,
  PricingConfig? display,
}) {
  if (source != CrossAreaPriceSource.directional) return null;
  if (display == null || display.brackets.isEmpty) return null;
  return display;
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
