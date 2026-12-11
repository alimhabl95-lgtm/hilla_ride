/**
 * Places proxy rules. Google content is not stored.
 * Place IDs and coordinates are returned to the signed-in client only.
 *
 * Maps Platform quotas are per project and per method, shared by every key
 * on the project, unless Cloud Console has a quota override on one key.
 * The limits below are per signed-in user, to keep one account from using
 * the whole project quota. They are not a second Google quota.
 */

const LIMITS = {
  autocomplete: { perMinute: 20, perDay: 200 },
  details: { perMinute: 8, perDay: 60 },
  textSearch: { perMinute: 4, perDay: 20 },
};

const DETAILS_FIELD_MASK =
  "formattedAddress,location,shortFormattedAddress,types";
const TEXT_SEARCH_FIELD_MASK =
  "places.id,places.displayName,places.formattedAddress,places.location";
const AUTOCOMPLETE_FIELD_MASK =
  "suggestions.placePrediction.placeId,suggestions.placePrediction.text,suggestions.placePrediction.structuredFormat";

const SESSION_TOKEN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const PLACE_ID = /^[A-Za-z0-9_-]{8,300}$/;

function baghdadDayKey(nowMs) {
  return new Date(nowMs + 3 * 60 * 60 * 1000).toISOString().slice(0, 10);
}

function minuteBucket(nowMs) {
  return Math.floor(nowMs / 60000);
}

function emptyCounts() {
  return { autocomplete: 0, details: 0, textSearch: 0 };
}

function consumePlacesQuota(state, action, nowMs) {
  const limits = LIMITS[action];
  if (!limits) return { ok: false, reason: "unknown_action" };

  const day = baghdadDayKey(nowMs);
  const minute = minuteBucket(nowMs);
  const sameDay = state && state.day === day;
  const sameMinute = state && state.minute === minute;
  const dayCounts = {
    ...emptyCounts(),
    ...(sameDay && state.dayCounts ? state.dayCounts : {}),
  };
  const minuteCounts = {
    ...emptyCounts(),
    ...(sameMinute && state.minuteCounts ? state.minuteCounts : {}),
  };

  if ((minuteCounts[action] || 0) >= limits.perMinute) {
    return { ok: false, reason: "minute" };
  }
  if ((dayCounts[action] || 0) >= limits.perDay) {
    return { ok: false, reason: "day" };
  }

  dayCounts[action] = (dayCounts[action] || 0) + 1;
  minuteCounts[action] = (minuteCounts[action] || 0) + 1;
  return {
    ok: true,
    state: { day, minute, dayCounts, minuteCounts },
  };
}

function cleanLanguage(value) {
  return String(value || "").toLowerCase().startsWith("en") ? "en" : "ar";
}

function cleanQuery(value) {
  const text = String(value || "").replace(/[\u0000-\u001F]/g, "").trim();
  if (text.length < 2 || text.length > 80) return null;
  return text;
}

function cleanCoordinate(value, maxAbs) {
  const num = Number(value);
  if (!Number.isFinite(num) || Math.abs(num) > maxAbs) return null;
  return num;
}

function readRectangle(data) {
  const south = cleanCoordinate(data?.south, 90);
  const north = cleanCoordinate(data?.north, 90);
  const west = cleanCoordinate(data?.west, 180);
  const east = cleanCoordinate(data?.east, 180);
  if (south == null || north == null || west == null || east == null) return null;
  if (!(south < north && west < east)) return null;
  if (north - south > 2 || east - west > 2) return null;
  return { south, west, north, east };
}

function circleRectangle(latitude, longitude, radiusMeters) {
  const radiusKm = radiusMeters / 1000;
  const latDelta = radiusKm / 110.574;
  const cosLat = Math.abs(Math.cos((latitude * Math.PI) / 180));
  const lngDelta = radiusKm / (111.32 * (cosLat < 0.01 ? 0.01 : cosLat));
  return {
    south: latitude - latDelta,
    west: longitude - lngDelta,
    north: latitude + latDelta,
    east: longitude + lngDelta,
  };
}

function cleanRadiusMeters(value) {
  const num = Number(value);
  if (!Number.isFinite(num)) return 5000;
  return Math.max(1000, Math.min(50000, num));
}

function validateAutocompleteRequest(data) {
  const query = cleanQuery(data?.query);
  const sessionToken = String(data?.sessionToken || "");
  const latitude = cleanCoordinate(data?.latitude, 90);
  const longitude = cleanCoordinate(data?.longitude, 180);
  if (!query || !SESSION_TOKEN.test(sessionToken) || latitude == null || longitude == null) {
    return { ok: false };
  }
  const area = readSearchArea(data, latitude, longitude);
  if (!area) return { ok: false };
  return {
    ok: true,
    query,
    sessionToken,
    latitude,
    longitude,
    radiusMeters: cleanRadiusMeters(data?.radiusMeters),
    languageCode: cleanLanguage(data?.languageCode),
    ...area,
  };
}

function validateDetailsRequest(data) {
  const placeId = String(data?.placeId || "");
  const sessionToken = String(data?.sessionToken || "");
  if (!PLACE_ID.test(placeId) || !SESSION_TOKEN.test(sessionToken)) {
    return { ok: false };
  }
  return {
    ok: true,
    placeId,
    sessionToken,
    languageCode: cleanLanguage(data?.languageCode),
  };
}

function validateTextSearchRequest(data) {
  const query = cleanQuery(data?.query);
  const latitude = cleanCoordinate(data?.latitude, 90);
  const longitude = cleanCoordinate(data?.longitude, 180);
  if (!query || latitude == null || longitude == null) return { ok: false };
  if (data?.reason !== "autocomplete_empty") return { ok: false, reason: "not_fallback" };
  const area = readSearchArea(data, latitude, longitude);
  if (!area) return { ok: false };
  return {
    ok: true,
    query,
    latitude,
    longitude,
    radiusMeters: cleanRadiusMeters(data?.radiusMeters),
    languageCode: cleanLanguage(data?.languageCode),
    ...area,
  };
}

function readSearchArea(data, latitude, longitude) {
  const wantsRectangle = data?.restriction === "rectangle";
  const rectangle = readRectangle(data);
  if (wantsRectangle) {
    return rectangle ? { useCircle: false, rectangle } : null;
  }
  const radiusMeters = cleanRadiusMeters(data?.radiusMeters);
  return {
    useCircle: true,
    rectangle: rectangle || circleRectangle(latitude, longitude, radiusMeters),
  };
}

function autocompleteBody(input) {
  return {
    input: input.query,
    sessionToken: input.sessionToken,
    languageCode: input.languageCode,
    regionCode: "iq",
    includedRegionCodes: ["iq"],
    includeQueryPredictions: false,
    locationRestriction: input.useCircle
      ? {
          circle: {
            center: { latitude: input.latitude, longitude: input.longitude },
            radius: input.radiusMeters,
          },
        }
      : {
          rectangle: {
            low: { latitude: input.rectangle.south, longitude: input.rectangle.west },
            high: { latitude: input.rectangle.north, longitude: input.rectangle.east },
          },
        },
  };
}

function textSearchBody(input) {
  return {
    textQuery: input.query,
    languageCode: input.languageCode,
    regionCode: "iq",
    pageSize: 8,
    locationRestriction: {
      rectangle: {
        low: { latitude: input.rectangle.south, longitude: input.rectangle.west },
        high: { latitude: input.rectangle.north, longitude: input.rectangle.east },
      },
    },
  };
}

function predictionLabel(prediction) {
  const main = prediction?.structuredFormat?.mainText?.text || "";
  const secondary = prediction?.structuredFormat?.secondaryText?.text || "";
  const full = prediction?.text?.text || "";
  if (main && secondary) return `${main} — ${secondary}`;
  return full || main;
}

function parseAutocompleteSuggestions(body, sessionToken) {
  const suggestions = Array.isArray(body?.suggestions) ? body.suggestions : [];
  const results = [];
  for (const row of suggestions) {
    const prediction = row?.placePrediction;
    const placeId = prediction?.placeId;
    const label = predictionLabel(prediction);
    if (!placeId || !label) continue;
    results.push({
      label,
      placeId,
      sessionToken,
      coordinatesPending: true,
    });
  }
  return results.slice(0, 8);
}

function parseDetails(body, fallbackLabel) {
  const location = body?.location;
  const lat = Number(location?.latitude);
  const lng = Number(location?.longitude);
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  const suggestion = String(fallbackLabel || "").trim();
  const formatted = String(body?.formattedAddress || "").trim();
  const shortFormatted = String(body?.shortFormattedAddress || "").trim();
  const label = suggestion || formatted || shortFormatted;
  if (!label) return null;
  return {
    label,
    latitude: lat,
    longitude: lng,
    placeId: String(body?.id || ""),
    coordinatesPending: false,
  };
}

function parseTextSearch(body) {
  const places = Array.isArray(body?.places) ? body.places : [];
  const results = [];
  for (const place of places) {
    const lat = Number(place?.location?.latitude);
    const lng = Number(place?.location?.longitude);
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) continue;
    const name = place?.displayName?.text || "";
    const address = place?.formattedAddress || "";
    const label = name && address ? `${name}, ${address}` : name || address;
    if (!label) continue;
    results.push({
      label,
      latitude: lat,
      longitude: lng,
      placeId: String(place?.id || ""),
      coordinatesPending: false,
    });
  }
  return results.slice(0, 8);
}

function shouldRetryGoogleStatus() {
  return false;
}

module.exports = {
  LIMITS,
  DETAILS_FIELD_MASK,
  TEXT_SEARCH_FIELD_MASK,
  AUTOCOMPLETE_FIELD_MASK,
  consumePlacesQuota,
  validateAutocompleteRequest,
  validateDetailsRequest,
  validateTextSearchRequest,
  autocompleteBody,
  textSearchBody,
  readRectangle,
  parseAutocompleteSuggestions,
  parseDetails,
  parseTextSearch,
  shouldRetryGoogleStatus,
};
