const test = require("node:test");
const assert = require("node:assert/strict");
const { quoteFareFromDistanceKm, quoteDistanceKm } = require("../fare_quote");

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
