"use strict";

const DRIVER_ACTIONS = ["arrived", "start", "complete", "cash"];

function applyDriverAction(ride, action) {
  const status = String((ride && ride.status) || "");
  const reported = !!(ride && ride.customerReportedTripCompleted);
  const earningsApplied = !!(ride && ride.earningsApplied);
  const next = { ...(ride || {}) };

  if (action === "cash") {
    if (earningsApplied) return { ok: true, noop: true, ride: next };
    if (status === "cancelled" && !reported) {
      return { ok: false, code: "ride_cancelled" };
    }
    const ready =
      status === "awaitingCashPayment" ||
      status === "completed" ||
      status === "inProgress" ||
      (status === "cancelled" && reported);
    if (!ready) return { ok: false, code: "ride_not_ready" };
    next.status = "completed";
    next.cashCollectedByDriver = true;
    next.earningsApplied = true;
    if (!next.startedAt) next.startedAt = true;
    if (!next.endedAt) next.endedAt = true;
    if (!next.driverArrivedAtPickupAt) next.driverArrivedAtPickupAt = true;
    next.cancelledAt = null;
    return { ok: true, ride: next };
  }

  if (status === "completed") return { ok: true, noop: true, ride: next };
  if (status === "cancelled" && !reported) {
    return { ok: false, code: "ride_cancelled" };
  }

  if (action === "arrived") {
    const allowed =
      status === "accepted" ||
      status === "inProgress" ||
      status === "awaitingCashPayment" ||
      (status === "cancelled" && reported);
    if (!allowed) return { ok: false, code: "ride_unavailable" };
    const noop = !!next.driverArrivedAtPickupAt;
    next.driverArrivedAtPickupAt = next.driverArrivedAtPickupAt || true;
    return { ok: true, noop, ride: next };
  }

  if (action === "start") {
    if (status === "inProgress" || status === "awaitingCashPayment") {
      return { ok: true, noop: true, ride: next };
    }
    if (status === "accepted" || (status === "cancelled" && reported)) {
      next.status = "inProgress";
      next.startedAt = next.startedAt || true;
      next.driverArrivedAtPickupAt = next.driverArrivedAtPickupAt || true;
      next.cancelledAt = null;
      return { ok: true, ride: next };
    }
    return { ok: false, code: "ride_unavailable" };
  }

  if (action === "complete") {
    if (status === "awaitingCashPayment") {
      return { ok: true, noop: true, ride: next };
    }
    if (
      status === "inProgress" ||
      status === "accepted" ||
      (status === "cancelled" && reported)
    ) {
      next.status = "awaitingCashPayment";
      next.startedAt = next.startedAt || true;
      next.endedAt = next.endedAt || true;
      next.driverArrivedAtPickupAt = next.driverArrivedAtPickupAt || true;
      next.cancelledAt = null;
      return { ok: true, ride: next };
    }
    return { ok: false, code: "ride_unavailable" };
  }

  return { ok: false, code: "unknown_action" };
}

function applyDriverActions(ride, actions) {
  let current = { ...(ride || {}) };
  const applied = [];
  for (const action of actions) {
    const result = applyDriverAction(current, action);
    if (!result.ok) {
      return { ok: false, code: result.code, ride: current, applied };
    }
    current = result.ride;
    if (!result.noop) applied.push(action);
  }
  return { ok: true, ride: current, applied };
}

function resolveCustomerCancel(ride, { tripCompleted } = {}) {
  const status = String((ride && ride.status) || "");
  if (status === "completed" || status === "cancelled") {
    return { action: "noop" };
  }
  if (tripCompleted) {
    if (status === "searching" || status === "matched") {
      return { action: "cancel" };
    }
    return { action: "report_completed" };
  }
  if (status === "inProgress" || status === "awaitingCashPayment") {
    return { action: "blocked" };
  }
  return { action: "cancel" };
}

module.exports = {
  DRIVER_ACTIONS,
  applyDriverAction,
  applyDriverActions,
  resolveCustomerCancel,
};
