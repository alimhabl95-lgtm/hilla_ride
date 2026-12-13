import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/fare_escalation_config.dart';

void main() {
  const config = FareEscalationConfig(
    enabled: true,
    minDistanceKm: 8,
    maxDistanceKm: 20,
    stage1Iqd: 500,
    stage2Iqd: 1000,
    stage3Iqd: 1500,
    maxAdditionalIqd: 1500,
    waitSeconds: 60,
    maxSearchSeconds: 240,
    areaIds: ['hashimiya_center'],
    commissionMode: FareEscalationConfig.driverKeepsExtra,
  );

  test('escalation is offered only inside the distance and area limits', () {
    expect(
      config.offersFor(
        distanceKm: 7.99,
        subDistrictId: 'hashimiya_center',
        loyaltyOrReferral: false,
      ),
      isFalse,
    );
    expect(
      config.offersFor(
        distanceKm: 8,
        subDistrictId: 'hashimiya_center',
        loyaltyOrReferral: false,
      ),
      isFalse,
    );
    expect(
      config.offersFor(
        distanceKm: 8.01,
        subDistrictId: 'hashimiya_center',
        loyaltyOrReferral: false,
      ),
      isTrue,
    );
    expect(
      config.offersFor(
        distanceKm: 20,
        subDistrictId: 'hashimiya_center',
        loyaltyOrReferral: false,
      ),
      isTrue,
    );
    expect(
      config.offersFor(
        distanceKm: 20.01,
        subDistrictId: 'hashimiya_center',
        loyaltyOrReferral: false,
      ),
      isFalse,
    );
    expect(
      config.offersFor(
        distanceKm: 10,
        subDistrictId: 'other',
        loyaltyOrReferral: false,
      ),
      isFalse,
    );
  });

  test('a disabled or incomplete setting is not offered', () {
    expect(FareEscalationConfig.disabled.canOfferToCustomer, isFalse);
    expect(FareEscalationConfig.fromMap(null).enabled, isFalse);
  });
}
