/** Driver cancel before the trip starts returns the same ride to searching. */

const REDISTRIBUTABLE = new Set(["matched", "accepted"]);
const STARTED = new Set(["inProgress", "awaitingCashPayment", "completed"]);

function planDriverCancel(ride, driverId) {
  const status = String((ride && ride.status) || "");
  const assigned = String((ride && ride.driverId) || "");
  if (STARTED.has(status)) {
    return { action: "reject", code: "ride_started" };
  }
  if (status === "cancelled" || status === "completed") {
    return { action: "noop" };
  }
  if (assigned === driverId && REDISTRIBUTABLE.has(status)) {
    const rejected = new Set(
      Array.isArray(ride.rejectedDriverIds)
        ? ride.rejectedDriverIds.map(String)
        : [],
    );
    rejected.add(String(driverId));
    return {
      action: "redistribute",
      rejectedDriverIds: Array.from(rejected),
    };
  }
  return { action: "cancel" };
}

module.exports = {
  planDriverCancel,
};
