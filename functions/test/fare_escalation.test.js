const test = require("node:test");
const assert = require("node:assert/strict");
const {
  normalizeConfig,
  configErrors,
  consentDecision,
  escalationDecision,
  commissionSettlement,
  COMMISSION_DRIVER_KEEPS_EXTRA,
  COMMISSION_ON_FINAL,
} = require("../fare_escalation");

function commissionFromFare(fareIqd, commissionPercent) {
  const fare = Math.max(0, Math.trunc(Number(fareIqd) || 0));
  const percent = Math.min(100, Math.max(0, Number(commissionPercent) || 0));
  const platformCommissionIqd = Math.round((fare * percent) / 100);
  return {
    commissionPercent: percent,
    platformCommissionIqd,
    driverEarningsIqd: Math.max(0, fare - platformCommissionIqd),
  };
}

const live = normalizeConfig({
  enabled: true,
  minDistanceKm: 8,
  maxDistanceKm: 20,
  stage1Iqd: 500,
  stage2Iqd: 1000,
  stage3Iqd: 1500,
  maxAdditionalIqd: 1500,
  waitSeconds: 60,
  maxSearchSeconds: 240,
  areaIds: ["hashimiya_center"],
  commissionMode: COMMISSION_DRIVER_KEEPS_EXTRA,
});

test("missing config is disabled and the default stages stay valid", () => {
  const config = normalizeConfig(undefined);
  assert.equal(config.enabled, false);
  assert.deepEqual(configErrors(config), []);
});

test("distance gates follow the configured limits", () => {
  const now = 1_000_000;
  for (const km of [7.99, 8, 20.01]) {
    assert.equal(
      consentDecision({
        config: live,
        distanceKm: km,
        subDistrictId: "hashimiya_center",
        baseFareIqd: 3000,
        clientApprovedMaxIqd: 1500,
        nowMs: now,
      }).apply,
      false,
      String(km),
    );
  }
  for (const km of [8.01, 10, 15, 20]) {
    assert.equal(
      consentDecision({
        config: live,
        distanceKm: km,
        subDistrictId: "hashimiya_center",
        baseFareIqd: 3000,
        clientApprovedMaxIqd: 1500,
        nowMs: now,
      }).apply,
      true,
      String(km),
    );
  }
});

test("consent stores the approved maximum and does not change the fare", () => {
  const decision = consentDecision({
    config: live,
    distanceKm: 10,
    subDistrictId: "hashimiya_center",
    baseFareIqd: 3000,
    clientApprovedMaxIqd: 1500,
    nowMs: 5000,
  });
  assert.equal(decision.fields.fareEscalationBaseFareIqd, 3000);
  assert.equal(decision.fields.fareEscalationAmountIqd, 0);
  assert.equal(decision.fields.fareEscalationApprovedMaxIqd, 1500);
  assert.equal(decision.fields.fareAmountIqd, undefined);
});

test("a mismatched approved maximum is rejected", () => {
  const decision = consentDecision({
    config: live,
    distanceKm: 10,
    subDistrictId: "hashimiya_center",
    baseFareIqd: 3000,
    clientApprovedMaxIqd: 2000,
    nowMs: 5000,
  });
  assert.equal(decision.apply, false);
  assert.equal(decision.mismatch, true);
});

test("disabled, loyalty, referral, and missing commission mode do not escalate", () => {
  const now = 5000;
  assert.equal(
    consentDecision({
      config: { ...live, enabled: false },
      distanceKm: 10,
      subDistrictId: "hashimiya_center",
      baseFareIqd: 3000,
      clientApprovedMaxIqd: 1500,
      nowMs: now,
    }).apply,
    false,
  );
  assert.equal(
    consentDecision({
      config: live,
      distanceKm: 10,
      subDistrictId: "hashimiya_center",
      baseFareIqd: 3000,
      clientApprovedMaxIqd: 1500,
      nowMs: now,
      loyaltyFree: true,
    }).apply,
    false,
  );
  assert.equal(
    consentDecision({
      config: { ...live, commissionMode: "" },
      distanceKm: 10,
      subDistrictId: "hashimiya_center",
      baseFareIqd: 3000,
      clientApprovedMaxIqd: 1500,
      nowMs: now,
    }).apply,
    false,
  );
});

function searchingRide(overrides = {}) {
  return {
    status: "searching",
    fareEscalationConsent: true,
    fareEscalationStage: 0,
    fareEscalationAmountIqd: 0,
    fareEscalationBaseFareIqd: 3000,
    fareEscalationApprovedMaxIqd: 1500,
    fareEscalationHadOffers: true,
    fareEscalationNextAtMs: 0,
    fareEscalationCommissionMode: COMMISSION_DRIVER_KEEPS_EXTRA,
    ...overrides,
  };
}

test("stages add to the original fare and stop at the approved maximum", () => {
  const first = escalationDecision({
    ride: searchingRide(),
    config: live,
    nowMs: 1000,
    eligibleDriverCount: 1,
  });
  assert.equal(first.action, "increase");
  assert.equal(first.fareAmountIqd, 3500);
  assert.equal(first.amount, 500);

  const second = escalationDecision({
    ride: searchingRide({ fareEscalationStage: 1, fareEscalationAmountIqd: 500 }),
    config: live,
    nowMs: 1000,
    eligibleDriverCount: 1,
  });
  assert.equal(second.fareAmountIqd, 4000);

  const third = escalationDecision({
    ride: searchingRide({ fareEscalationStage: 2, fareEscalationAmountIqd: 1000 }),
    config: live,
    nowMs: 1000,
    eligibleDriverCount: 1,
  });
  assert.equal(third.fareAmountIqd, 4500);

  const done = escalationDecision({
    ride: searchingRide({ fareEscalationStage: 3, fareEscalationAmountIqd: 1500 }),
    config: live,
    nowMs: 1000,
    eligibleDriverCount: 1,
  });
  assert.equal(done.action, "stop");
});

test("no online drivers and rides that were never offered do not increase", () => {
  assert.equal(
    escalationDecision({
      ride: searchingRide(),
      config: live,
      nowMs: 1000,
      eligibleDriverCount: 0,
    }).action,
    "defer",
  );
  assert.equal(
    escalationDecision({
      ride: searchingRide({ fareEscalationHadOffers: false }),
      config: live,
      nowMs: 1000,
      eligibleDriverCount: 2,
    }).action,
    "wait",
  );
});

test("acceptance, cancellation, and the search deadline stop escalation", () => {
  assert.equal(
    escalationDecision({
      ride: searchingRide({ driverId: "driver" }),
      config: live,
      nowMs: 1000,
      eligibleDriverCount: 1,
    }).action,
    "stop",
  );
  assert.equal(
    escalationDecision({
      ride: searchingRide({ status: "cancelled" }),
      config: live,
      nowMs: 1000,
      eligibleDriverCount: 1,
    }).action,
    "stop",
  );
  assert.equal(
    escalationDecision({
      ride: searchingRide({ fareEscalationDeadlineMs: 500 }),
      config: live,
      nowMs: 1000,
      eligibleDriverCount: 1,
    }).action,
    "stop",
  );
});

test("a later higher admin maximum cannot raise an already approved cap", () => {
  const raised = { ...live, stage1Iqd: 2000, stage2Iqd: 2500, stage3Iqd: 3000, maxAdditionalIqd: 3000 };
  const decision = escalationDecision({
    ride: searchingRide({ fareEscalationApprovedMaxIqd: 1500 }),
    config: raised,
    nowMs: 1000,
    eligibleDriverCount: 1,
  });
  assert.equal(decision.amount, 1500);
  assert.equal(decision.fareAmountIqd, 4500);
});

test("commission options stay separate and an unset mode blocks settlement", () => {
  const extraRide = {
    fareAmountIqd: 4500,
    fareEscalationAmountIqd: 1500,
    fareEscalationBaseFareIqd: 3000,
    fareEscalationCommissionMode: COMMISSION_DRIVER_KEEPS_EXTRA,
  };
  const driverKeeps = commissionSettlement(extraRide, 10, commissionFromFare);
  assert.equal(driverKeeps.platformCommissionIqd, 300);
  assert.equal(driverKeeps.driverEarningsIqd, 4200);

  const onFinal = commissionSettlement(
    { ...extraRide, fareEscalationCommissionMode: COMMISSION_ON_FINAL },
    10,
    commissionFromFare,
  );
  assert.equal(onFinal.platformCommissionIqd, 450);
  assert.equal(onFinal.driverEarningsIqd, 4050);

  assert.equal(
    commissionSettlement(
      { ...extraRide, fareEscalationCommissionMode: "" },
      10,
      commissionFromFare,
    ).blocked,
    true,
  );
  assert.equal(commissionSettlement({ fareEscalationAmountIqd: 0 }, 10, commissionFromFare), null);
});
