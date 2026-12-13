import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/cross_area_pricing.dart';
import 'package:hilla_ride/core/models/pricing_config.dart';

void main() {
  const local = PricingConfig(
    maxDistanceKm: 20,
    brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 4000)],
  );
  const crossArea = PricingConfig(
    maxDistanceKm: 20,
    brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 7000)],
  );

  test('same area uses local pricing and different areas use cross-area', () {
    expect(
      pricingCategoryFor(pickupAreaId: 'hashimiyah', destinationAreaId: 'hashimiyah'),
      RidePricingCategory.local,
    );
    expect(
      pricingCategoryFor(pickupAreaId: 'hashimiyah', destinationAreaId: 'madhatiya'),
      RidePricingCategory.crossArea,
    );

    final localQuote = quoteForCategory(
      category: RidePricingCategory.local,
      distanceKm: 12,
      local: local,
      crossArea: crossArea,
    );
    expect(localQuote.fareIqd, 4000);

    final crossQuote = quoteForCategory(
      category: RidePricingCategory.crossArea,
      distanceKm: 12,
      local: local,
      crossArea: crossArea,
    );
    expect(crossQuote.fareIqd, 7000);
  });

  test('a missing cross-area table keeps the local pickup fare', () {
    expect(selectCrossAreaPricing(areaOverride: null, globalDefault: null), isNull);
    final quote = quoteForCategory(
      category: RidePricingCategory.crossArea,
      distanceKm: 12,
      local: local,
    );
    expect(quote.fareIqd, 4000);
  });

  test('an area override beats the global cross-area table', () {
    const override = PricingConfig(
      maxDistanceKm: 20,
      brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 9000)],
    );
    expect(
      selectCrossAreaPricing(areaOverride: override, globalDefault: crossArea)?.brackets.first.priceIqd,
      9000,
    );
  });

  test('gaps, overlaps and uncovered maximums are rejected', () {
    expect(
      validatePricingBrackets(
        brackets: const [],
        maxDistanceKm: 20,
      ),
      ['missing'],
    );
    expect(
      validatePricingBrackets(
        brackets: const [
          PricingBracket(minKm: 0, maxKm: 10, priceIqd: 2000),
          PricingBracket(minKm: 8, maxKm: 20, priceIqd: 4000),
        ],
        maxDistanceKm: 20,
      ),
      contains('overlap'),
    );
    expect(
      validatePricingBrackets(
        brackets: const [
          PricingBracket(minKm: 0, maxKm: 10, priceIqd: 2000),
          PricingBracket(minKm: 12, maxKm: 20, priceIqd: 4000),
        ],
        maxDistanceKm: 20,
      ),
      contains('gap'),
    );
    expect(
      validatePricingBrackets(
        brackets: const [
          PricingBracket(minKm: 0, maxKm: 15, priceIqd: 4000),
        ],
        maxDistanceKm: 20,
      ),
      contains('uncovered'),
    );
    final uncovered = quoteForDistance(
      18,
      const PricingConfig(
        maxDistanceKm: 20,
        brackets: [PricingBracket(minKm: 0, maxKm: 15, priceIqd: 4000)],
      ),
    );
    expect(uncovered.canBook, isFalse);
  });
}
