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

  test('origin and destination selectors use independent directional tables', () {
    expect(crossAreaPairDocId('qasim', 'madhatiyah'), 'cross_area_pricing_qasim_to_madhatiyah');
    expect(
      crossAreaPairDocId('madhatiyah', 'qasim'),
      'cross_area_pricing_madhatiyah_to_qasim',
    );
    expect(crossAreaPairDocId('qasim', 'qasim'), '');
    expect(crossAreaPairDocId('', 'qasim'), '');

    const qasimToMadhatiyah = PricingConfig(
      maxDistanceKm: 20,
      brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 8000)],
    );
    const pickupOverride = PricingConfig(
      maxDistanceKm: 20,
      brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 9000)],
    );
    expect(
      selectCrossAreaPricing(
        directional: qasimToMadhatiyah,
        areaOverride: pickupOverride,
        globalDefault: crossArea,
      )?.brackets.first.priceIqd,
      8000,
    );
    expect(
      quoteForCategory(
        category: RidePricingCategory.crossArea,
        distanceKm: 12,
        local: local,
        crossArea: qasimToMadhatiyah,
      ).fareIqd,
      8000,
    );
    expect(
      quoteForCategory(
        category: RidePricingCategory.crossArea,
        distanceKm: 12,
        local: local,
        crossArea: pickupOverride,
      ).fareIqd,
      9000,
    );
  });

  test('the eight directional routes are independent and reverse fares differ', () {
    expect(standardDirectionalRoutePairs, hasLength(8));
    final ids = [
      for (final pair in standardDirectionalRoutePairs)
        crossAreaPairDocId(pair.$1, pair.$2),
    ];
    expect(ids.toSet(), hasLength(8));
    expect(ids[0], 'cross_area_pricing_shumali_to_madhatiyah');
    expect(ids[1], 'cross_area_pricing_madhatiyah_to_shumali');
    const originFallback = PricingConfig(
      maxDistanceKm: 20,
      brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 9000)],
    );
    expect(
      crossAreaPriceSource(
        directional: const PricingConfig(
          maxDistanceKm: 20,
          brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 7100)],
        ),
        originOverride: originFallback,
        globalDefault: crossArea,
      ),
      CrossAreaPriceSource.directional,
    );
    expect(
      crossAreaPriceSource(originOverride: originFallback, globalDefault: crossArea),
      CrossAreaPriceSource.originOverride,
    );
    expect(
      crossAreaPriceSource(globalDefault: crossArea),
      CrossAreaPriceSource.globalDefault,
    );
    expect(crossAreaPriceSource(), CrossAreaPriceSource.localPickup);
  });

  test('the directional editor does not copy fallback pickup prices', () {
    const fallback = PricingConfig(
      maxDistanceKm: 20,
      brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 3500)],
    );
    const saved = PricingConfig(
      maxDistanceKm: 20,
      brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: 7100)],
    );
    expect(
      directionalEditorConfig(
        source: CrossAreaPriceSource.localPickup,
        display: fallback,
      ),
      isNull,
    );
    expect(
      directionalEditorConfig(
        source: CrossAreaPriceSource.originOverride,
        display: fallback,
      ),
      isNull,
    );
    expect(
      directionalEditorConfig(
        source: CrossAreaPriceSource.directional,
        display: saved,
      )?.brackets.first.priceIqd,
      7100,
    );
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
