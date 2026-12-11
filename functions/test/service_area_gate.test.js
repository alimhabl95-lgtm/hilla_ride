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
