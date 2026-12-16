import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/cross_area_pricing.dart';
import 'package:hilla_ride/core/services/pricing_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('known pricing table ids stay inside readable pricing docs', () {
    final ids = PricingService.buildKnownPricingTableIds(
      catalog: ServiceAreaCatalog.instance,
    );

    expect(ids.contains('pricing'), isTrue);
    expect(ids.contains('cross_area_pricing'), isTrue);
    expect(ids.any((id) => id.startsWith('pricing_')), isTrue);

    for (final pair in standardDirectionalRoutePairs) {
      expect(
        ids.contains(crossAreaPairDocId(pair.$1, pair.$2)),
        isTrue,
      );
    }

    for (final id in ids) {
      final ok = id == 'pricing' ||
          id.startsWith('pricing_') ||
          id == 'cross_area_pricing' ||
          id.startsWith('cross_area_pricing_');
      expect(ok, isTrue, reason: 'unexpected config id $id');
      expect(id.contains('rideCounter'), isFalse);
      expect(id.contains('wallet'), isFalse);
      expect(id.contains('loyalty'), isFalse);
    }
  });
}
