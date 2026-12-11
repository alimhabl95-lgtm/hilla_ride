const {
  DETAILS_FIELD_MASK,
  TEXT_SEARCH_FIELD_MASK,
  AUTOCOMPLETE_FIELD_MASK,
  consumePlacesQuota,
  validateAutocompleteRequest,
  validateDetailsRequest,
  validateTextSearchRequest,
  autocompleteBody,
  textSearchBody,
  parseAutocompleteSuggestions,
  parseDetails,
  parseTextSearch,
} = require("./places_proxy");

function createPlacesProxyModule({ admin, functions, fetchImpl, serverKey }) {
  const httpFetch = fetchImpl || fetch;

  function placesKey() {
    return process.env.GOOGLE_PLACES_SERVER_KEY || serverKey || "";
  }

  async function charge(uid, action) {
    const ref = admin.firestore().collection("placesRateLimits").doc(uid);
    return admin.firestore().runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const decision = consumePlacesQuota(
        snap.exists ? snap.data() : {},
        action,
        Date.now(),
      );
      if (!decision.ok) return decision;
      tx.set(
        ref,
        {
          ...decision.state,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      return decision;
    });
  }

  async function googleRequest(url, { method, body, fieldMask }) {
    const key = placesKey();
    if (!key) {
      throw new functions.https.HttpsError("failed-precondition", "places_unconfigured");
    }
    const response = await httpFetch(url, {
      method,
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": key,
        "X-Goog-FieldMask": fieldMask,
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    const payload = await response.json().catch(() => ({}));
    if (response.status === 401 || response.status === 403) {
      throw new functions.https.HttpsError("failed-precondition", "places_denied");
    }
    if (response.status === 429) {
      throw new functions.https.HttpsError("resource-exhausted", "places_quota");
    }
    if (!response.ok) {
      throw new functions.https.HttpsError("internal", "places_failed");
    }
    return payload;
  }

  function guarded(action, handler) {
    return functions
      .runWith({
        enforceAppCheck: true,
        consumeAppCheckToken: true,
        timeoutSeconds: 20,
        memory: "256MB",
        secrets: ["GOOGLE_PLACES_SERVER_KEY"],
      })
      .https.onCall(async (data, context) => {
        if (!context.auth || !context.auth.uid) {
          throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
        }
        if (!context.app) {
          throw new functions.https.HttpsError("failed-precondition", "App Check required.");
        }
        const decision = await charge(context.auth.uid, action);
        if (!decision.ok) {
          throw new functions.https.HttpsError("resource-exhausted", decision.reason || "limited");
        }
        return handler(data || {}, context);
      });
  }

  return {
    placesAutocomplete: guarded("autocomplete", async (data) => {
      const input = validateAutocompleteRequest(data);
      if (!input.ok) {
        throw new functions.https.HttpsError("invalid-argument", "invalid_autocomplete");
      }
      const body = await googleRequest(
        "https://places.googleapis.com/v1/places:autocomplete",
        {
          method: "POST",
          body: autocompleteBody(input),
          fieldMask: AUTOCOMPLETE_FIELD_MASK,
        },
      );
      return { results: parseAutocompleteSuggestions(body, input.sessionToken) };
    }),
    placesDetails: guarded("details", async (data) => {
      const input = validateDetailsRequest(data);
      if (!input.ok) {
        throw new functions.https.HttpsError("invalid-argument", "invalid_details");
      }
      const params = new URLSearchParams({
        sessionToken: input.sessionToken,
        languageCode: input.languageCode,
      });
      const body = await googleRequest(
        `https://places.googleapis.com/v1/places/${encodeURIComponent(input.placeId)}?${params}`,
        { method: "GET", fieldMask: DETAILS_FIELD_MASK },
      );
      const place = parseDetails(body, data.fallbackLabel);
      if (!place) {
        throw new functions.https.HttpsError("not-found", "place_location_missing");
      }
      return { place };
    }),
    placesTextSearch: guarded("textSearch", async (data) => {
      const input = validateTextSearchRequest(data);
      if (!input.ok) {
        throw new functions.https.HttpsError(
          "invalid-argument",
          input.reason || "invalid_text_search",
        );
      }
      const body = await googleRequest(
        "https://places.googleapis.com/v1/places:searchText",
        {
          method: "POST",
          body: textSearchBody(input),
          fieldMask: TEXT_SEARCH_FIELD_MASK,
        },
      );
      return { results: parseTextSearch(body) };
    }),
  };
}

module.exports = { createPlacesProxyModule };
