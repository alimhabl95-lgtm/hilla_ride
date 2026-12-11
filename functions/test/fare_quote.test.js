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
