const test = require("node:test");
const assert = require("node:assert/strict");
const bundled = require("../data/five_area_boundaries.json");
const { resolveArea } = require("../service_area_gate");

const areas = bundled.areas.map((item) => ({
  id: item.id,
  priority: item.priority,
  ring: item.ring,
  area: item.area,
}));

test("baghdad is outside every active polygon", () => {
  assert.equal(resolveArea(33.3152, 44.3661, areas), null);
});

test("a qasim sample stays in qasim", () => {
  assert.equal(resolveArea(32.3014, 44.6892, areas).id, "qasim");
});

test("al siyahi wins where its polygon overlaps another area", () => {
  const point = resolveArea(32.4, 44.55, areas);
  assert.equal(point && point.id, "siyahi");
});

test("the hashimiya centre polygon is not swallowed by a neighbour", () => {
  const point = resolveArea(32.365, 44.655, areas);
  assert.equal(point && point.id, "hashimiya_center");
});

test("Saida Street and Al Nuhud School are both inside Shomali", () => {
  const saida = resolveArea(32.323333080134, 44.91332687348492, areas);
  const school = resolveArea(32.3257538, 44.9174277, areas);
  assert.equal(saida && saida.id, "shumali");
  assert.equal(school && school.id, "shumali");
});

test("a published app that omits the GPS fix is not rejected", async () => {
  const { assertCustomerCanBook } = require("../service_area_gate");
  const result = await assertCustomerCanBook({
    db: { collection() { throw new Error("legacy clients must not be blocked here"); } },
    customerId: "customer",
    data: {},
    subDistrictId: "qasim",
    pickup: { lat: 32.3, lng: 44.68 },
    destination: { lat: 32.31, lng: 44.69 },
  });
  assert.equal(result.legacyClient, true);
});

test("fare quotes without customer GPS still validate pickup and destination areas", async () => {
  const { assertFareRouteAllowed } = require("../service_area_gate");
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
