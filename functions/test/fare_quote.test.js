const test = require("node:test");
const assert = require("node:assert/strict");
const { quoteFareFromDistanceKm, quoteDistanceKm, pricingCategory } = require("../fare_quote");

const config = {
  maxDistanceKm: 10,
  brackets: [
    { minKm: 1, maxKm: 2, priceIqd: 1500 },
    { minKm: 2.01, maxKm: 5, priceIqd: 2500 },
  ],
};

test("a ride shorter than 1 km uses the first bracket fare", () => {
  const quote = quoteFareFromDistanceKm(0.4, config);
  assert.equal(quote.ok, true);
  assert.equal(quote.fareIqd, 1500);
});

test("a ride inside a bracket keeps that bracket price", () => {
  assert.equal(quoteFareFromDistanceKm(1.4, config).fareIqd, 1500);
  assert.equal(quoteFareFromDistanceKm(3, config).fareIqd, 2500);
});

test("short measured distance is not inflated into the next bracket", () => {
  const km = quoteDistanceKm({ clientKm: 0.6, straightKm: 0.55 });
  assert.equal(km, 0.6);
});

test("winding Babil roads under the trip cap are accepted", () => {
  // Mgmt sample: ~8.4 km road on ~4.1 km straight (old gate rejected).
  assert.equal(quoteDistanceKm({ clientKm: 8.42, straightKm: 4.14 }), 8.42);
  // Al-Shomali: ~1.675 km road on ~0.55 km straight (old gate rejected).
  assert.equal(quoteDistanceKm({ clientKm: 1.675, straightKm: 0.55 }), 1.675);
  // Shortest Qasim → Madhatiyah after Build 202.
  assert.equal(quoteDistanceKm({ clientKm: 13.51, straightKm: 11.08 }), 13.51);
});

test("extreme highway loops and over-cap distances stay rejected", () => {
  // Default Qasim → Madhatiyah loop (~34 km) exceeds the 20 km trip cap.
  assert.equal(quoteDistanceKm({ clientKm: 34.57, straightKm: 11.08 }), null);
  // Inflated short-trip fraud attempt.
  assert.equal(quoteDistanceKm({ clientKm: 19.5, straightKm: 2.0 }), null);
  assert.equal(
    quoteDistanceKm({ clientKm: 21, straightKm: 15, maxTripKm: 20 }),
    null,
  );
});

const shomali = {
  maxDistanceKm: 15,
  brackets: [
    { minKm: 0, maxKm: 2.5, priceIqd: 1000 },
    { minKm: 2.6, maxKm: 3.5, priceIqd: 1500 },
    { minKm: 3.6, maxKm: 5, priceIqd: 2000 },
    { minKm: 5.1, maxKm: 8, priceIqd: 2500 },
    { minKm: 8.01, maxKm: 12, priceIqd: 3000 },
    { minKm: 12, maxKm: 15, priceIqd: 3500 },
  ],
};

test("a 436 m Shomali trip is inside the 15 km fare limit", () => {
  const quote = quoteFareFromDistanceKm(0.436, shomali);
  assert.equal(quote.ok, true);
  assert.equal(quote.fareIqd, 1000);
  assert.equal(quoteFareFromDistanceKm(15, shomali).ok, true);
  assert.equal(quoteFareFromDistanceKm(15.06, shomali).ok, false);
  assert.equal(quoteFareFromDistanceKm(16, shomali).reason, "out_of_range");
});

const tripMax20 = {
  maxDistanceKm: 20,
  brackets: [{ minKm: 0, maxKm: 20, priceIqd: 5000 }],
};

test("the 20 km trip maximum includes 15, 19.9 and exactly 20 km", () => {
  assert.equal(quoteFareFromDistanceKm(15, tripMax20).ok, true);
  assert.equal(quoteFareFromDistanceKm(19.9, tripMax20).ok, true);
  assert.equal(quoteFareFromDistanceKm(20, tripMax20).ok, true);
  assert.equal(quoteFareFromDistanceKm(20.01, tripMax20).ok, false);
});

test("cross-area is selected only when the active areas differ", () => {
  assert.equal(pricingCategory({ pickupAreaId: "hashimiyah", destinationAreaId: "hashimiyah" }), "local");
  assert.equal(pricingCategory({ pickupAreaId: "hashimiyah", destinationAreaId: "madhatiya" }), "cross_area");
  assert.equal(pricingCategory({ pickupAreaId: "hashimiyah", destinationAreaId: "" }), "local");
});

test("a maximum above the fare brackets is rejected and is not priced", () => {
  const { uncoveredPricingTables } = require("../fare_quote");
  const tables = {
    pricing_hashimiyah: tripMax20.brackets,
    pricing_shomali: [{ minKm: 0, maxKm: 15, priceIqd: 3500 }],
  };
  const tooHigh = uncoveredPricingTables({ maxTripDistanceKm: 25, tables });
  assert.deepEqual(
    tooHigh.map((gap) => gap.tableId).sort(),
    ["pricing_hashimiyah", "pricing_shomali"],
  );
  assert.equal(
    uncoveredPricingTables({ maxTripDistanceKm: 15, tables }).length,
    0,
  );
  const live = { ...tripMax20, maxTripDistanceKm: 25, maxDistanceKm: 20 };
  assert.equal(quoteFareFromDistanceKm(22, live).ok, false);
  assert.equal(quoteFareFromDistanceKm(22, live).reason, "no_bracket");
  const covered = {
    maxDistanceKm: 25,
    maxTripDistanceKm: 25,
    brackets: [{ minKm: 0, maxKm: 25, priceIqd: 6000 }],
  };
  assert.equal(quoteFareFromDistanceKm(22, covered).fareIqd, 6000);
  assert.equal(quoteFareFromDistanceKm(25.01, covered).ok, false);
});
