import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/pricing_config.dart';

void main() {
  const shomali = PricingConfig(
    maxDistanceKm: 15,
    brackets: [
      PricingBracket(minKm: 0, maxKm: 2.5, priceIqd: 1000),
      PricingBracket(minKm: 2.6, maxKm: 3.5, priceIqd: 1500),
      PricingBracket(minKm: 12, maxKm: 15, priceIqd: 3500),
    ],
  );

  test('a 436 m trip is priced and a trip over 15 km is the distance limit', () {
    final inside = quoteForDistance(0.436, shomali);
    expect(inside.canBook, isTrue);
    expect(inside.fareIqd, 1000);
    expect(inside.block, RideQuoteBlock.none);

    final atLimit = quoteForDistance(15, shomali);
    expect(atLimit.canBook, isTrue);
    expect(atLimit.fareIqd, 3500);

    final over = quoteForDistance(15.01, shomali);
    expect(over.canBook, isFalse);
    expect(over.block, RideQuoteBlock.distanceLimit);

    final far = quoteForDistance(16, shomali);
    expect(far.block, RideQuoteBlock.distanceLimit);
  });

  test('default brackets price every distance under the 20 km trip cap', () {
    const config = PricingConfig.defaults;
    expect(quoteForDistance(0.4, config).fareIqd, 1000);
    expect(quoteForDistance(1.25, config).fareIqd, 1000);
    expect(quoteForDistance(1.31, config).fareIqd, 2000);
    expect(quoteForDistance(2.0, config).fareIqd, 2000);
    expect(quoteForDistance(3.5, config).fareIqd, 3000);
    expect(quoteForDistance(5.0, config).fareIqd, 5000);
    expect(quoteForDistance(5.06, config).block, RideQuoteBlock.distanceLimit);
    expect(quoteForDistance(21, config).block, RideQuoteBlock.distanceLimit);
  });

  test('live-style 20 km tables keep winding in-area trips bookable', () {
    const live = PricingConfig(
      maxDistanceKm: 20,
      brackets: [
        PricingBracket(minKm: 0, maxKm: 2.5, priceIqd: 1000),
        PricingBracket(minKm: 2.6, maxKm: 5, priceIqd: 1500),
        PricingBracket(minKm: 5.1, maxKm: 10, priceIqd: 2500),
        PricingBracket(minKm: 10.1, maxKm: 15, priceIqd: 3500),
        PricingBracket(minKm: 15.1, maxKm: 20, priceIqd: 5000),
      ],
    );
    expect(quoteForDistance(0.436, live).fareIqd, 1000);
    expect(quoteForDistance(1.675, live).fareIqd, 1000);
    expect(quoteForDistance(8.42, live).fareIqd, 2500);
    expect(quoteForDistance(13.51, live).fareIqd, 3500);
    expect(quoteForDistance(20, live).fareIqd, 5000);
    expect(quoteForDistance(20.2, live).block, RideQuoteBlock.distanceLimit);
  });
}
