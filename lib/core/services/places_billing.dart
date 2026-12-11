/// List-price estimate for the observed Places mix.
///
/// Prices are Google's global first paid tier, USD per 1,000, published on
/// the Maps Platform core services price list (checked December 2026):
/// Autocomplete Requests $2.83, Place Details Essentials $5.00,
/// Text Search Pro $32.00, Nearby Search Pro $32.00.
/// Monthly free caps are per SKU for the billing account, not per API key.
/// Quotas are also project-wide per method unless a key override exists.
class PlacesBilling {
  const PlacesBilling._();

  static const autocompleteUsdPerThousand = 2.83;
  static const detailsEssentialsUsdPerThousand = 5.0;
  static const textSearchProUsdPerThousand = 32.0;
  static const nearbySearchProUsdPerThousand = 32.0;

  /// Peak day reported by Cloud monitoring. Platform counts sum to this,
  /// and Text Search plus Nearby Search also sum to this.
  static const observedTextSearch = 4910;
  static const observedNearbySearch = 1660;

  static int get observedRequests =>
      observedTextSearch + observedNearbySearch;

  static double usd(int requests, double perThousand) =>
      requests * perThousand / 1000;

  /// Gross list price if every observed request was a Pro search.
  /// Ignores the monthly free cap.
  static double get beforePeakDayUsd =>
      usd(observedTextSearch, textSearchProUsdPerThousand) +
      usd(observedNearbySearch, nearbySearchProUsdPerThousand);

  /// Same number of search pauses, no Nearby call, Text Search only for the
  /// share of pauses Autocomplete cannot answer, and Place Details only when
  /// the customer selects a result.
  static PlacesDayEstimate afterPeakDay({
    int searches = observedTextSearch,
    double textFallbackRate = 0.15,
    double selectionRate = 0.30,
  }) {
    final textSearch = (searches * textFallbackRate).round();
    final selections = (searches * selectionRate).round();
    final autocompleteUsd = usd(searches, autocompleteUsdPerThousand);
    final detailsUsd = usd(selections, detailsEssentialsUsdPerThousand);
    final textUsd = usd(textSearch, textSearchProUsdPerThousand);
    return PlacesDayEstimate(
      autocomplete: searches,
      details: selections,
      textSearch: textSearch,
      nearbySearch: 0,
      usd: autocompleteUsd + detailsUsd + textUsd,
    );
  }
}

class PlacesDayEstimate {
  const PlacesDayEstimate({
    required this.autocomplete,
    required this.details,
    required this.textSearch,
    required this.nearbySearch,
    required this.usd,
  });

  final int autocomplete;
  final int details;
  final int textSearch;
  final int nearbySearch;
  final double usd;

  int get requests => autocomplete + details + textSearch + nearbySearch;
}

/// Calls made for one search field, or for both ends of a ride.
class PlacesSearchConsumption {
  const PlacesSearchConsumption({
    required this.autocomplete,
    required this.details,
    required this.textSearch,
  });

  final int autocomplete;
  final int details;
  final int textSearch;

  int get requests => autocomplete + details + textSearch;

  PlacesSearchConsumption operator +(PlacesSearchConsumption other) {
    return PlacesSearchConsumption(
      autocomplete: autocomplete + other.autocomplete,
      details: details + other.details,
      textSearch: textSearch + other.textSearch,
    );
  }

  /// One debounced query is one Autocomplete call. Place Details runs only
  /// when the customer selects a Google suggestion. Text Search runs only
  /// for an explicit empty submit. A map pin or a saved place adds nothing.
  static PlacesSearchConsumption forField({
    required int debouncedQueries,
    bool selectedGooglePlace = false,
    bool textFallback = false,
  }) {
    return PlacesSearchConsumption(
      autocomplete: debouncedQueries < 0 ? 0 : debouncedQueries,
      details: selectedGooglePlace ? 1 : 0,
      textSearch: textFallback ? 1 : 0,
    );
  }
}

/// Suggested project daily caps. These are not applied to Cloud Console.
///
/// On 10 December 2026 the published apps made 5,834 successful Text Search
/// calls and 36 rides were created. Nearby Search is no longer part of
/// opening a place list. Autocomplete at about twice the Text Search count
/// leaves room for a second settled query. Place Details stays far above
/// two lookups per ride, without leaving the cap high enough for an idle key
/// to run all day.
class PlacesQuotaRecommendation {
  const PlacesQuotaRecommendation._();

  static const observedHeavyTextSearchDay = 5834;
  static const observedHeavyNearbySearchDay = 2083;
  static const observedRidesCreated = 36;
  static const autocompletePerDay = 12000;
  static const detailsPerDay = 2000;
}
