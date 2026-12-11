import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/services/places_billing.dart';

void main() {
  test('peak day before optimization is priced as Pro search', () {
    expect(PlacesBilling.observedRequests, 6570);
    expect(PlacesBilling.beforePeakDayUsd, closeTo(210.24, 0.01));
  });

  test('autocomplete plus details is cheaper than the observed Pro mix', () {
    final after = PlacesBilling.afterPeakDay();
    expect(after.nearbySearch, 0);
    expect(after.textSearch, 737);
    expect(after.details, 1473);
    expect(after.usd, lessThan(PlacesBilling.beforePeakDayUsd * 0.3));
    expect(
      after.textSearch + after.nearbySearch,
      lessThan(PlacesBilling.observedTextSearch),
    );
  });

  test('a completed ride counts both ends and skips a map pin', () {
    final pickup = PlacesSearchConsumption.forField(
      debouncedQueries: 3,
      selectedGooglePlace: true,
    );
    final destination = PlacesSearchConsumption.forField(
      debouncedQueries: 0,
    );
    final ride = pickup + destination;
    expect(pickup.requests, 4);
    expect(destination.requests, 0);
    expect(ride.autocomplete, 3);
    expect(ride.details, 1);
    expect(ride.textSearch, 0);
    expect(PlacesQuotaRecommendation.autocompletePerDay, 12000);
    expect(
      PlacesQuotaRecommendation.autocompletePerDay,
      greaterThan(PlacesQuotaRecommendation.observedHeavyTextSearchDay),
    );
    expect(
      PlacesQuotaRecommendation.detailsPerDay,
      greaterThan(PlacesQuotaRecommendation.observedRidesCreated * 2),
    );
    expect(PlacesQuotaRecommendation.detailsPerDay, 2000);
  });
}
