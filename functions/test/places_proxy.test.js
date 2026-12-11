const test = require("node:test");
const assert = require("node:assert/strict");
const {
  DETAILS_FIELD_MASK,
  TEXT_SEARCH_FIELD_MASK,
  consumePlacesQuota,
  validateAutocompleteRequest,
  validateDetailsRequest,
  validateTextSearchRequest,
  autocompleteBody,
  textSearchBody,
  parseAutocompleteSuggestions,
  parseDetails,
  shouldRetryGoogleStatus,
} = require("../places_proxy");

const now = Date.parse("2026-12-10T12:00:00Z");
const token = "11111111-1111-4111-8111-111111111111";

test("details field mask stays on the Essentials SKU", () => {
  assert.equal(DETAILS_FIELD_MASK.includes("displayName"), false);
  assert.equal(DETAILS_FIELD_MASK.includes("location"), true);
  assert.equal(TEXT_SEARCH_FIELD_MASK.includes("places.location"), true);
  assert.equal(TEXT_SEARCH_FIELD_MASK.includes("reviews"), false);
  assert.equal(shouldRetryGoogleStatus(), false);
  const circleBody = autocompleteBody({
    query: "restaurant",
    sessionToken: token,
    languageCode: "en",
    latitude: 32.48,
    longitude: 44.43,
    radiusMeters: 20000,
    useCircle: true,
    rectangle: { south: 32.3, west: 44.2, north: 32.6, east: 44.7 },
  });
  assert.deepEqual(circleBody.includedRegionCodes, ["iq"]);
  assert.equal(circleBody.locationBias, undefined);
  assert.equal(circleBody.locationRestriction.circle.radius, 20000);
  const textBody = textSearchBody({
    query: "restaurant",
    languageCode: "en",
    latitude: 32.48,
    longitude: 44.43,
    radiusMeters: 20000,
    rectangle: { south: 32.3, west: 44.2, north: 32.6, east: 44.7 },
  });
  assert.equal(textBody.locationBias, undefined);
  assert.equal(textBody.locationRestriction.rectangle.low.latitude, 32.3);
  assert.equal(textBody.locationRestriction.circle, undefined);
});

test("a service-area rectangle is required to stay small", () => {
  assert.equal(
    validateAutocompleteRequest({
      query: "مدرسة",
      sessionToken: token,
      latitude: 32.37,
      longitude: 44.65,
      radiusMeters: 22000,
      restriction: "rectangle",
      south: 32.2,
      west: 44.4,
      north: 32.5,
      east: 44.9,
    }).ok,
    true,
  );
  assert.equal(
    validateAutocompleteRequest({
      query: "مدرسة",
      sessionToken: token,
      latitude: 32.37,
      longitude: 44.65,
      restriction: "rectangle",
      south: 30,
      west: 40,
      north: 35,
      east: 48,
    }).ok,
    false,
  );
  assert.equal(
    validateTextSearchRequest({
      query: "مدرسة",
      latitude: 32.37,
      longitude: 44.65,
      reason: "autocomplete_empty",
      restriction: "circle",
      radiusMeters: 22000,
    }).rectangle.south < 32.37,
    true,
  );
});

test("autocomplete requires a session token and a short query", () => {
  assert.equal(
    validateAutocompleteRequest({
      query: "م",
      sessionToken: token,
      latitude: 32.4,
      longitude: 44.4,
    }).ok,
    false,
  );
  const ok = validateAutocompleteRequest({
    query: "مدرسة",
    sessionToken: token,
    latitude: 32.4,
    longitude: 44.4,
    languageCode: "ar",
  });
  assert.equal(ok.ok, true);
  assert.equal(ok.languageCode, "ar");
});

test("text search is rejected unless autocomplete was empty", () => {
  const rejected = validateTextSearchRequest({
    query: "school",
    latitude: 32.4,
    longitude: 44.4,
    reason: "user_typed",
  });
  assert.equal(rejected.ok, false);
  const allowed = validateTextSearchRequest({
    query: "school",
    latitude: 32.4,
    longitude: 44.4,
    reason: "autocomplete_empty",
  });
  assert.equal(allowed.ok, true);
});

test("place details keeps the suggestion label and the returned coordinate", () => {
  const place = parseDetails(
    {
      id: "ChIJexample",
      formattedAddress: "English street",
      location: { latitude: 32.37, longitude: 44.65 },
    },
    "مدرسة السياحي",
  );
  assert.equal(place.label, "مدرسة السياحي");
  assert.equal(place.latitude, 32.37);
  assert.equal(place.coordinatesPending, false);
});

test("a user cannot exceed the per-minute autocomplete limit", () => {
  let state = {};
  for (let i = 0; i < 20; i += 1) {
    const decision = consumePlacesQuota(state, "autocomplete", now);
    assert.equal(decision.ok, true);
    state = decision.state;
  }
  const blocked = consumePlacesQuota(state, "autocomplete", now);
  assert.equal(blocked.ok, false);
  assert.equal(blocked.reason, "minute");
  const nextMinute = consumePlacesQuota(state, "autocomplete", now + 60000);
  assert.equal(nextMinute.ok, true);
  assert.equal(nextMinute.state.dayCounts.autocomplete, 21);
});

test("autocomplete suggestions do not invent coordinates", () => {
  const results = parseAutocompleteSuggestions(
    {
      suggestions: [
        {
          placePrediction: {
            placeId: "ChIJshop",
            text: { text: "دكان الأمين" },
            structuredFormat: {
              mainText: { text: "دكان الأمين" },
              secondaryText: { text: "الهاشمية" },
            },
          },
        },
      ],
    },
    token,
  );
  assert.equal(results.length, 1);
  assert.equal(results[0].coordinatesPending, true);
  assert.equal(results[0].latitude, undefined);
  assert.equal(results[0].label, "دكان الأمين — الهاشمية");
});

test("details rejects a malformed place id", () => {
  assert.equal(
    validateDetailsRequest({ placeId: "bad id", sessionToken: token }).ok,
    false,
  );
});
