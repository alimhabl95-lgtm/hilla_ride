const { isWithinBoundary, distanceKm } = require("./geo");

function pointInsideSub(sub, lat, lng) {
  const centerLat = Number(sub && sub.latitude);
  const centerLng = Number(sub && sub.longitude);
  if (!Number.isFinite(centerLat) || !Number.isFinite(centerLng)) return false;
  const radius = Number(sub.searchRadiusKm) || 18;
  const boundary = Array.isArray(sub.boundary) ? sub.boundary : undefined;
  const center = { lat: centerLat, lng: centerLng };
  const point = { lat: Number(lat), lng: Number(lng) };
  if (!Number.isFinite(point.lat) || !Number.isFinite(point.lng)) return false;
  if (boundary && boundary.length >= 3) {
    return isWithinBoundary(point, center, radius, boundary);
  }
  return distanceKm(center, point) <= radius + 2;
}

function planWorkAreaChange({ driver, sub, lat, lng, hasActiveRide }) {
  if (hasActiveRide) return { ok: false, code: "ride_in_progress" };
  if (!sub || String(sub.status || "") !== "active") {
    return { ok: false, code: "area_inactive" };
  }
  if (!Array.isArray(sub.services) || !sub.services.includes("ride")) {
    return { ok: false, code: "area_inactive" };
  }
  // The selected area is saved immediately. Ride offers still require the
  // driver's live GPS to be inside that area.
  const currentSub = String((driver && driver.assignedSubDistrictId) || "");
  const registeredSub = String((driver && driver.registeredSubDistrictId) || "");
  return {
    ok: true,
    keepRegistered: registeredSub !== "",
    registeredSubDistrictId: registeredSub || currentSub,
    registeredDistrictId:
      String((driver && driver.registeredDistrictId) || "") ||
      String((driver && driver.assignedDistrictId) || ""),
  };
}

module.exports = { pointInsideSub, planWorkAreaChange };
