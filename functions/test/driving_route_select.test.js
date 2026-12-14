const test = require("node:test");
const assert = require("node:assert/strict");
const { selectShortestDrivingRoute } = require("../driving_route_select");

test("selects shortest route by summed leg distance", () => {
  const body = {
    status: "OK",
    routes: [
      {
        summary: "highway",
        legs: [{ distance: { value: 34570 }, duration: { value: 2400 } }],
        overview_polyline: { points: "abc" },
      },
      {
        summary: "local",
        legs: [{ distance: { value: 13510 }, duration: { value: 1080 } }],
        overview_polyline: { points: "def" },
      },
    ],
  };
  const picked = selectShortestDrivingRoute(body);
  assert.equal(picked.distanceMeters, 13510);
  assert.equal(picked.route.summary, "local");
  assert.equal(picked.leg.distance.value, 13510);
});

test("returns null when no routes", () => {
  assert.equal(selectShortestDrivingRoute({ status: "OK", routes: [] }), null);
  assert.equal(selectShortestDrivingRoute({ status: "ZERO_RESULTS" }), null);
});