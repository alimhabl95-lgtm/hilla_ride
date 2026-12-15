const functions = require("firebase-functions");
const admin = require("firebase-admin");
const bundled = require("./data/five_area_boundaries.json");

function ringArea(ring) {
  let sum = 0;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    sum += (ring[j].lng + ring[i].lng) * (ring[j].lat - ring[i].lat);
  }
  return Math.abs(sum);
}

function asRing(points) {
  if (!Array.isArray(points)) return [];
  return points
    .map((point) => ({
      lat: Number(point.lat),
      lng: Number(point.lng),
    }))
    .filter((point) => Number.isFinite(point.lat) && Number.isFinite(point.lng));
}

function pointInRing(lat, lng, ring) {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const yi = ring[i].lat;
    const xi = ring[i].lng;
    const yj = ring[j].lat;
    const xj = ring[j].lng;
    const crosses = (yi > lat) !== (yj > lat);
    if (!crosses) continue;
    const x = ((xj - xi) * (lat - yi)) / ((yj - yi) || 1e-12) + xi;
    if (lng < x) inside = !inside;
  }
  return inside;
}

function distanceKm(aLat, aLng, bLat, bLng) {
  const toRad = (value) => (value * Math.PI) / 180;
  const earth = 6371;
  const dLat = toRad(bLat - aLat);
  const dLng = toRad(bLng - aLng);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(aLat)) * Math.cos(toRad(bLat)) * Math.sin(dLng / 2) ** 2;
  return earth * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
}

function resolveArea(lat, lng, areas) {
  const polygons = areas.filter((area) => area.ring && area.ring.length >= 3 && pointInRing(lat, lng, area.ring));
  if (polygons.length > 0) {
    polygons.sort((a, b) => (b.priority - a.priority) || (a.area - b.area));
    return polygons[0];
  }
  let nearest = null;
  let best = Infinity;
  for (const area of areas) {
    if (area.ring && area.ring.length >= 3) continue;
    if (!Number.isFinite(area.radiusKm) || !area.center) continue;
    const distance = distanceKm(lat, lng, area.center.lat, area.center.lng);
    if (distance <= area.radiusKm && distance < best) {
      best = distance;
      nearest = area;
    }
  }
  return nearest;
}

async function loadActiveAreas(db) {
  const snap = await db.collection("serviceSubDistricts").get();
  const live = {};
  snap.forEach((doc) => {
    live[doc.id] = doc.data() || {};
  });
  const areas = [];
  const seen = new Set();

  for (const item of bundled.areas || []) {
    const doc = live[item.id];
    if (doc && String(doc.status || "active") !== "active") continue;
    if (doc && doc.supportsRide === false) continue;
    const override = asRing(doc && doc.boundary);
    const ring = override.length >= 3 ? override : asRing(item.ring);
    areas.push({
      id: item.id,
      priority: doc && Number.isFinite(Number(doc.priority)) ? Number(doc.priority) : Number(item.priority) || 1,
      ring,
      area: ringArea(ring),
    });
    seen.add(item.id);
  }

  for (const [id, doc] of Object.entries(live)) {
    if (seen.has(id)) continue;
    if (String(doc.status || "") !== "active") continue;
    if (Array.isArray(doc.services) && !doc.services.includes("ride")) continue;
    const ring = asRing(doc.boundary);
    if (ring.length >= 3) {
      areas.push({
        id,
        priority: Number(doc.priority) || 1,
        ring,
        area: ringArea(ring),
      });
      continue;
    }
    const lat = Number(doc.latitude);
    const lng = Number(doc.longitude);
    const radiusKm = Number(doc.searchRadiusKm);
    if (!Number.isFinite(lat) || !Number.isFinite(lng) || !Number.isFinite(radiusKm)) continue;
    areas.push({
      id,
      priority: 0,
      center: { lat, lng },
      radiusKm,
    });
  }
  return areas;
}

function reject(code) {
  functions.logger.warn("booking rejected", { code });
  throw new functions.https.HttpsError("failed-precondition", code);
}

async function assertCustomerCanBook({
  db,
  customerId,
  data,
  subDistrictId,
  pickup,
  destination,
  referralBooking = false,
}) {
  const lat = Number(data.customerLat);
  const lng = Number(data.customerLng);
  const accuracy = Number(data.customerAccuracyM);
  const at = Number(data.customerLocationAt);
  // Apps already installed do not send a customer GPS fix. Pickup and
  // destination are still checked against the selected service area.
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) {
    if (referralBooking) reject("location_required");
    return { legacyClient: true };
  }
  if (!Number.isFinite(accuracy) || accuracy <= 0 || accuracy > 1000) {
    reject("location_inaccurate");
  }
  const now = Date.now();
  if (!Number.isFinite(at) || at > now + 60000 || now - at > 3 * 60 * 1000) {
    reject("location_stale");
  }

  const areas = await loadActiveAreas(db);
  const here = resolveArea(lat, lng, areas);
  if (!here) reject("outside_area");
  if (here.id !== String(subDistrictId || "")) reject("area_mismatch");
  const pickupArea = resolveArea(pickup.lat, pickup.lng, areas);
  if (!pickupArea || pickupArea.id !== here.id) reject("outside_area");
  const destinationArea = resolveArea(destination.lat, destination.lng, areas);
  if (!destinationArea) reject("outside_area");

  // The referral callable stamps the same throttle in the booking transaction.
  if (referralBooking) return { legacyClient: false };
  const userRef = db.collection("users").doc(customerId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    const last = snap.get("lastRideRequestAt");
    const millis = last && typeof last.toMillis === "function" ? last.toMillis() : 0;
    if (millis && now - millis < 15000) reject("duplicate_request");
    tx.set(userRef, {
      lastRideRequestAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  });
  return { legacyClient: false };
}

async function assertFareRouteAllowed({ db, data, origin, destination }) {
  if (String(data.purpose || "") !== "fare") return;
  const areas = await loadActiveAreas(db);
  // Pickup / destination must be inside an active area. This is the
  // bookable-route check and must not depend on a fresh GPS fix.
  if (!resolveArea(origin.lat, origin.lng, areas)) reject("outside_area");
  if (!resolveArea(destination.lat, destination.lng, areas)) reject("outside_area");

  const lat = Number(data.customerLat);
  const lng = Number(data.customerLng);
  // Fare quotes often omit customer GPS (createRide still enforces it via
  // assertCustomerCanBook). Requiring GPS here forced location_required on
  // every quote, which the client mis-handled as a failed / out-of-area route.
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return;

  const accuracy = Number(data.customerAccuracyM);
  const at = Number(data.customerLocationAt);
  if (!Number.isFinite(accuracy) || accuracy <= 0 || accuracy > 1000) {
    reject("location_inaccurate");
  }
  const now = Date.now();
  if (!Number.isFinite(at) || at > now + 60000 || now - at > 3 * 60 * 1000) {
    reject("location_stale");
  }
  if (!resolveArea(lat, lng, areas)) reject("outside_area");
}

function ringCentroid(ring) {
  let lat = 0;
  let lng = 0;
  for (const point of ring) {
    lat += point.lat;
    lng += point.lng;
  }
  return {
    lat: lat / ring.length,
    lng: lng / ring.length,
  };
}

async function publishBundledBoundaries(db) {
  let updated = 0;
  let created = 0;
  for (const item of bundled.areas || []) {
    const ref = db.collection("serviceSubDistricts").doc(item.id);
    const snap = await ref.get();
    const ring = asRing(item.ring);
    const patch = {
      boundary: ring,
      priority: Number(item.priority) || 1,
      nameAr: item.nameAr,
      nameEn: item.nameEn,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (!snap.exists) {
      const center = ringCentroid(ring);
      await ref.set({
        ...patch,
        districtId: "hashimiya",
        provinceId: "babil",
        countryId: "iq",
        latitude: center.lat,
        longitude: center.lng,
        searchRadiusKm: 12,
        status: "active",
        services: ["ride"],
        useGlobalCommission: true,
        customerVisible: true,
      });
      created += 1;
      continue;
    }
    await ref.set(patch, { merge: true });
    updated += 1;
  }
  return { updated, created };
}

module.exports = {
  loadActiveAreas,
  resolveArea,
  assertCustomerCanBook,
  assertFareRouteAllowed,
  publishBundledBoundaries,
  pointInRing,
};
