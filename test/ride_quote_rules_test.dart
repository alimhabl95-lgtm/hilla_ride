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

    final over = quoteForDistance(15.06, shomali);
    expect(over.canBook, isFalse);
    expect(over.block, RideQuoteBlock.distanceLimit);

    final far = quoteForDistance(16, shomali);
    expect(far.block, RideQuoteBlock.distanceLimit);
  });
}
