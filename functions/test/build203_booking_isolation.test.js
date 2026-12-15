/**
 * Isolated Build 203 booking checks.
 * Exercises the same modules createRide / getDrivingRoute fare-guard use.
 * Does not contact hello-tiktok-57dc5 or Google Directions.
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const {
  quoteDistanceKm,
  quoteFareFromDistanceKm,
  resolveMaxTripDistanceKm,
} = require("../fare_quote");
const {
  resolveArea,
  assertFareRouteAllowed,
  pointInRing,
} = require("../service_area_gate");
const { selectShortestDrivingRoute } = require("../driving_route_select");
const bundled = require("../data/five_area_boundaries.json");

const areas = (bundled.areas || []).map((item) => ({
  id: item.id,
  priority: item.priority,
  ring: item.ring,
  area: item.area,
}));

const BRACKETS_20 = {
  maxDistanceKm: 20,
  maxTripDistanceKm: 20,
  brackets: [
    { minKm: 0, maxKm: 2.5, priceIqd: 1000 },
    { minKm: 2.6, maxKm: 5, priceIqd: 1500 },
    { minKm: 5.1, maxKm: 8, priceIqd: 2000 },
    { minKm: 8.01, maxKm: 12, priceIqd: 3000 },
    { minKm: 12, maxKm: 15, priceIqd: 3500 },
    { minKm: 15.01, maxKm: 20, priceIqd: 4000 },
  ],
};

/** Mirror createRide fare acceptance without Firestore or network. */
function acceptBookingDistance({ clientKm, straightKm, pricing = BRACKETS_20 }) {
  const maxTripKm = resolveMaxTripDistanceKm({
    areaMaxDistanceKm: pricing.maxDistanceKm,
    globalMaxTripDistanceKm: pricing.maxTripDistanceKm,
  });
  const quoteKm = quoteDistanceKm({ clientKm, straightKm, maxTripKm });
  if (quoteKm == null) return { ok: false, reason: "invalid_distance" };
  const fare = quoteFareFromDistanceKm(quoteKm, pricing);
  if (!fare.ok) return { ok: false, reason: fare.reason, quoteKm };
  return { ok: true, quoteKm, fareIqd: fare.fareIqd };
}

test("area validation: Qasim and Madhatiyah centers are inside active polygons", () => {
  assert.equal(resolveArea(32.3014, 44.6892, areas)?.id, "qasim");
  assert.equal(resolveArea(32.3964, 44.6536, areas)?.id, "madhatiyah");
  assert.equal(resolveArea(33.3152, 44.3661, areas), null);
});

test("fare route guard allows quotes without GPS and blocks Baghdad origin", async () => {
  const db = {
    collection() {
      return {
        async get() {
          return { forEach() {} };
        },
      };
    },
  };
  await assertFareRouteAllowed({
    db,
    data: { purpose: "fare" },
    origin: { lat: 32.3014, lng: 44.6892 },
    destination: { lat: 32.3964, lng: 44.6536 },
  });
  await assert.rejects(
    () =>
      assertFareRouteAllowed({
        db,
        data: { purpose: "fare" },
        origin: { lat: 33.3152, lng: 44.3661 },
        destination: { lat: 32.3964, lng: 44.6536 },
      }),
    (err) => err && err.message === "outside_area",
  );
});

test("shortest driving selection prefers 13.51 over 34.57 (fixture)", () => {
  const fixturePath = path.join(
    __dirname,
    "../../tmp/routing_investigation_201.json",
  );
  if (!fs.existsSync(fixturePath)) {
    // Fixture optional when tmp cleaned; keep a minimal inline body.
    const body = {
      status: "OK",
      routes: [
        {
          legs: [{ distance: { value: 34570 }, duration: { value: 2400 } }],
          overview_polyline: { points: "abc" },
        },
        {
          legs: [{ distance: { value: 13510 }, duration: { value: 1080 } }],
          overview_polyline: { points: "def" },
        },
      ],
    };
    const picked = selectShortestDrivingRoute(body);
    assert.equal(picked.distanceMeters, 13510);
    return;
  }
  const report = JSON.parse(fs.readFileSync(fixturePath, "utf8")).report[0];
  const body = {
    status: "OK",
    routes: (report.allAlternatives || []).map((alt) => ({
      legs: [
        {
          distance: { value: Math.round(alt.distanceKm * 1000) },
          duration: { value: (alt.durationMin || 1) * 60 },
        },
      ],
      overview_polyline: { points: "x" },
      summary: alt.summary,
    })),
  };
  const picked = selectShortestDrivingRoute(body);
  assert.ok(picked);
  assert.equal(Math.round(picked.distanceMeters / 10) * 10, 13510);
});

test("booking distance+fare: winding roads book; highway loop and over-cap fail", () => {
  assert.deepEqual(acceptBookingDistance({ clientKm: 8.42, straightKm: 4.14 }), {
    ok: true,
    quoteKm: 8.42,
    fareIqd: 3000,
  });
  assert.deepEqual(acceptBookingDistance({ clientKm: 1.675, straightKm: 0.55 }), {
    ok: true,
    quoteKm: 1.675,
    fareIqd: 1000,
  });
  assert.deepEqual(acceptBookingDistance({ clientKm: 13.51, straightKm: 11.08 }), {
    ok: true,
    quoteKm: 13.51,
    fareIqd: 3500,
  });
  assert.equal(
    acceptBookingDistance({ clientKm: 34.57, straightKm: 11.08 }).reason,
    "invalid_distance",
  );
  assert.equal(
    acceptBookingDistance({ clientKm: 42.69, straightKm: 21.7 }).reason,
    "invalid_distance",
  );
});

test("bundled polygon rings are closed enough for point-in-ring", () => {
  const qasim = areas.find((a) => a.id === "qasim");
  assert.ok(qasim && qasim.ring.length >= 3);
  assert.equal(pointInRing(32.3014, 44.6892, qasim.ring), true);
});
