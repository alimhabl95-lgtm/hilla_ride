const test = require("node:test");
const assert = require("node:assert/strict");
const {
  normalizeInactiveFollowupConfig,
  planInactiveFollowup,
  renderFollowupMessage,
  followupMessageId,
  nextStatusAfterRide,
  isOptOutReply,
  withinSendWindow,
} = require("../inactive_followup");

const now = new Date("2026-12-10T07:05:00.000Z"); // 10:05 Baghdad

function customer(overrides = {}) {
  return {
    uid: "cust-1",
    role: "customer",
    name: "سارة",
    createdAt: new Date("2026-11-01T00:00:00.000Z"),
    lastBookedDistrictId: "hashimiya",
    ...overrides,
  };
}

const config = normalizeInactiveFollowupConfig({
  enabled: true,
  automatic: true,
  inactiveDays: 7,
  frequencyDays: 7,
  sendHourBaghdad: 10,
  sendMinuteBaghdad: 0,
  districtIds: [],
});

test("a customer quiet for seven days is due during the Baghdad send window", () => {
  const decision = planInactiveFollowup({
    now,
    config,
    customer: customer(),
    state: {
      noRidesFound: true,
      activityCheckedAt: now,
    },
    mode: "automatic",
  });
  assert.equal(decision.action, "send");
  assert.equal(decision.messageId, followupMessageId("cust-1", now));
});

test("a ride requested inside the inactivity window is not messaged", () => {
  const decision = planInactiveFollowup({
    now,
    config,
    customer: customer(),
    state: { lastRideRequestedAt: new Date("2026-12-08T07:00:00.000Z") },
    mode: "automatic",
  });
  assert.equal(decision.reason, "recent_activity");
});

test("a second follow-up inside seven days is blocked", () => {
  const decision = planInactiveFollowup({
    now,
    config,
    customer: customer(),
    state: {
      lastRideRequestedAt: new Date("2026-11-20T00:00:00.000Z"),
      lastFollowupAt: new Date("2026-12-06T07:00:00.000Z"),
    },
    mode: "manual",
  });
  assert.equal(decision.reason, "frequency");
});

test("opt-out, other areas, and a disabled feature do not send", () => {
  assert.equal(planInactiveFollowup({
    now,
    config,
    customer: customer(),
    state: { optedOut: true, noRidesFound: true, activityCheckedAt: now },
    mode: "manual",
  }).reason, "opted_out");

  assert.equal(planInactiveFollowup({
    now,
    config: { ...config, districtIds: ["hilla"] },
    customer: customer(),
    state: { noRidesFound: true, activityCheckedAt: now, districtId: "hashimiya" },
    mode: "manual",
  }).reason, "outside_area");

  assert.equal(planInactiveFollowup({
    now,
    config: { ...config, enabled: false },
    customer: customer(),
    state: { noRidesFound: true, activityCheckedAt: now },
    mode: "automatic",
  }).reason, "disabled");
});

test("frequency and inactivity cannot be set below seven days", () => {
  const stored = normalizeInactiveFollowupConfig({ inactiveDays: 1, frequencyDays: 2 });
  assert.equal(stored.inactiveDays, 7);
  assert.equal(stored.frequencyDays, 7);
  assert.equal(stored.enabled, false);
});

test("the message keeps the customer name and a booking clears the reminder", () => {
  assert.equal(renderFollowupMessage("مرحباً {name}", "علي"), "مرحباً علي");
  assert.equal(nextStatusAfterRide({ status: "sent" }), "returned");
  assert.equal(nextStatusAfterRide({ status: "sent", optedOut: true }), "opted_out");
  assert.equal(isOptOutReply("إيقاف"), true);
  assert.equal(isOptOutReply("أريد المساعدة"), false);
});

test("automatic sending only starts in the configured Baghdad quarter-hour", () => {
  assert.equal(withinSendWindow(now, config), true);
  assert.equal(withinSendWindow(new Date("2026-12-10T06:50:00.000Z"), config), false);
  assert.equal(withinSendWindow(new Date("2026-12-10T07:20:00.000Z"), config), false);
});
