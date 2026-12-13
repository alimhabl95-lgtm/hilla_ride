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

test("raising the remote maximum to 25 km prices a 22 km trip", () => {
  const live = { ...tripMax20, maxTripDistanceKm: 25, maxDistanceKm: 20 };
  assert.equal(quoteFareFromDistanceKm(22, tripMax20).ok, false);
  const quote = quoteFareFromDistanceKm(22, live);
  assert.equal(quote.ok, true);
  assert.equal(quote.fareIqd, 5000);
  assert.equal(quoteFareFromDistanceKm(25, live).ok, true);
  assert.equal(quoteFareFromDistanceKm(25.01, live).ok, false);
});
