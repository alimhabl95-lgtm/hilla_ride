const test = require("node:test");
const assert = require("node:assert/strict");
const { planWorkAreaChange } = require("../driver_work_area");

const sub = {
  status: "active",
  services: ["ride"],
  latitude: 32.37,
  longitude: 44.65,
  searchRadiusKm: 10,
};

test("rejects a switch during an active ride", () => {
  const plan = planWorkAreaChange({
    driver: { assignedSubDistrictId: "shumali", assignedDistrictId: "hashimiya" },
    sub,
    lat: 32.37,
    lng: 44.65,
    hasActiveRide: true,
  });
  assert.equal(plan.ok, false);
  assert.equal(plan.code, "ride_in_progress");
});

test("keeps the original registered area and allows a GPS match", () => {
  const plan = planWorkAreaChange({
    driver: {
      assignedSubDistrictId: "shumali",
      assignedDistrictId: "hashimiya",
      registeredSubDistrictId: "shumali",
      registeredDistrictId: "hashimiya",
    },
    sub,
    lat: 32.37,
    lng: 44.65,
    hasActiveRide: false,
  });
  assert.equal(plan.ok, true);
  assert.equal(plan.keepRegistered, true);
  assert.equal(plan.registeredSubDistrictId, "shumali");
});

test("rejects a GPS point outside the selected area", () => {
  const plan = planWorkAreaChange({
    driver: { assignedSubDistrictId: "shumali" },
    sub,
    lat: 33.5,
    lng: 45.5,
    hasActiveRide: false,
  });
  assert.equal(plan.code, "outside_area");
});
