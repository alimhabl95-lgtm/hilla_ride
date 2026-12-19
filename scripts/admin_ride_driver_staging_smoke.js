"use strict";

/**
 * Staging-only smoke for admin ride/driver management callables.
 * Refuses production. Cleans up synthetic docs it creates.
 */
const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";
const API_KEY = "AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os";
const REGION = "us-central1";
const MANAGER_PASSWORD = "Staging209Hilla!";
const DRIVER_PHONE = "7700002154";
const PASSWORD = "Staging215Test!";

if (PROJECT === PRODUCTION) {
  throw new Error("refusing production project");
}

const results = [];
function record(name, ok, detail) {
  results.push({ name, ok, detail: String(detail || "") });
  console.log(`${ok ? "PASS" : "FAIL"} ${name}: ${detail}`);
}

function loadAccessToken() {
  const file = path.join(os.homedir(), ".config", "configstore", "firebase-tools.json");
  const raw = JSON.parse(fs.readFileSync(file, "utf8"));
  const token = raw.tokens && raw.tokens.access_token;
  if (!token) throw new Error("firebase access token missing");
  return token;
}

async function signIn(phone, password) {
  const digits = `964${phone}`;
  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${API_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: `${digits}@hello-tiktok.app`,
        password,
        returnSecureToken: true,
      }),
    },
  );
  const json = await response.json();
  if (!json.idToken) {
    throw new Error(`sign-in failed for ${phone}`);
  }
  return { token: json.idToken, uid: json.localId };
}

async function callFunction(name, token, data) {
  const response = await fetch(
    `https://${REGION}-${PROJECT}.cloudfunctions.net/${name}`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ data: data || {} }),
    },
  );
  const raw = await response.text();
  let json;
  try {
    json = raw ? JSON.parse(raw) : {};
  } catch (_) {
    throw new Error(`${name} ${response.status} ${raw.slice(0, 180)}`);
  }
  if (json.error) {
    const error = new Error(json.error.message || json.error.status || "callable_error");
    error.status = json.error.status;
    error.code = json.error.status;
    throw error;
  }
  return json.result || {};
}

async function firestore(method, docPath, body) {
  const url =
    `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents/${docPath}`;
  const response = await fetch(url, {
    method,
    headers: {
      Authorization: `Bearer ${loadAccessToken()}`,
      "Content-Type": "application/json",
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const json = await response.json().catch(() => ({}));
  return { status: response.status, body: json };
}

function boolValue(v) {
  return { booleanValue: Boolean(v) };
}
function stringValue(v) {
  return { stringValue: String(v) };
}

async function main() {
  const manager = await signIn("7700000209", MANAGER_PASSWORD);
  const driver = await signIn(DRIVER_PHONE, PASSWORD);
  const smokeRideId = `adminSmokeCancel_${Date.now()}`;
  const smokeDriverPatch = { hadActive: false };

  try {
    // Reachability: missing ride is a safe noop.
    const missing = await callFunction("adminCancelActiveRide", manager.token, {
      rideId: "adminSmokeMissingRide",
      reason: "staging reachability probe",
    });
    record(
      "adminCancelActiveRide_missing",
      missing.ok === true && missing.cancelled === false,
      JSON.stringify(missing),
    );

    // Seed a synthetic stuck ride (no wallet/settlement fields).
    const createRide = await firestore("PATCH", `rides/${smokeRideId}?currentDocument.exists=false`, {
      fields: {
        status: stringValue("accepted"),
        driverId: stringValue(driver.uid),
        customerId: stringValue("adminSmokeCustomer"),
        cancelReason: stringValue(""),
        privateTesting: boolValue(true),
      },
    });
    record("seed_stuck_ride", createRide.status === 200, `http=${createRide.status}`);

    const cancel = await callFunction("adminCancelActiveRide", manager.token, {
      rideId: smokeRideId,
      reason: "staging stuck-ride closeout smoke",
    });
    record(
      "adminCancelActiveRide_stuck",
      cancel.ok === true && cancel.cancelled === true,
      JSON.stringify(cancel),
    );

    const afterRide = await firestore("GET", `rides/${smokeRideId}`);
    const afterStatus =
      afterRide.body &&
      afterRide.body.fields &&
      afterRide.body.fields.status &&
      afterRide.body.fields.status.stringValue;
    record("stuck_ride_status_cancelled", afterStatus === "cancelled", `status=${afterStatus}`);

    // Driver cancellation actions: warn works; suspend blocked while active.
    const warn = await callFunction("adminDriverCancellationAction", manager.token, {
      action: "warn",
      driverId: driver.uid,
      reason: "staging warn smoke",
    });
    record("adminDriverCancellationAction_warn", warn.ok === true, JSON.stringify(warn));

    const beforeDriver = await firestore("GET", `drivers/${driver.uid}`);
    const beforeActive =
      beforeDriver.body &&
      beforeDriver.body.fields &&
      beforeDriver.body.fields.hasActiveRide &&
      beforeDriver.body.fields.hasActiveRide.booleanValue === true;
    smokeDriverPatch.hadActive = beforeActive;

    await firestore("PATCH", `drivers/${driver.uid}?updateMask.fieldPaths=hasActiveRide`, {
      fields: { hasActiveRide: boolValue(true) },
    });

    let suspendBlocked = false;
    try {
      await callFunction("adminDriverCancellationAction", manager.token, {
        action: "suspend",
        driverId: driver.uid,
        reason: "staging suspend blocked smoke",
      });
    } catch (error) {
      suspendBlocked = String(error.message || "").includes("driver_has_active_ride");
    }
    record(
      "suspend_blocked_with_active_ride",
      suspendBlocked,
      suspendBlocked ? "driver_has_active_ride" : "suspend unexpectedly allowed",
    );

    await firestore("PATCH", `drivers/${driver.uid}?updateMask.fieldPaths=hasActiveRide`, {
      fields: { hasActiveRide: boolValue(Boolean(smokeDriverPatch.hadActive)) },
    });

    // Penalty config must remain readable and auto-off unless an admin explicitly saves.
    const config = await firestore("GET", "config/driverCancellationPenalty");
    const enabled =
      config.body &&
      config.body.fields &&
      config.body.fields.enabled &&
      config.body.fields.enabled.booleanValue === true;
    record("automatic_penalties_still_off", !enabled, `enabled=${Boolean(enabled)}`);
  } finally {
    await firestore("DELETE", `rides/${smokeRideId}`).catch(() => {});
    await firestore("PATCH", `drivers/${driver.uid}?updateMask.fieldPaths=hasActiveRide`, {
      fields: { hasActiveRide: boolValue(Boolean(smokeDriverPatch.hadActive)) },
    }).catch(() => {});
  }

  const failed = results.filter((row) => !row.ok);
  const out = path.join(__dirname, "..", "tmp", "admin_ride_driver_staging_smoke_result.json");
  fs.mkdirSync(path.dirname(out), { recursive: true });
  fs.writeFileSync(
    out,
    JSON.stringify(
      {
        project: PROJECT,
        at: new Date().toISOString(),
        pass: failed.length === 0,
        results,
      },
      null,
      2,
    ),
  );
  console.log(`wrote ${out}`);
  if (failed.length) process.exit(1);
}

main().catch((error) => {
  console.error(error && error.message ? error.message : error);
  process.exit(1);
});
