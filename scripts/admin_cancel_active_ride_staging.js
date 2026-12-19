"use strict";

/**
 * Staging-only check for adminCancelActiveRide.
 * Confirms an active ride is cancelled, the driver is released, and
 * completed or financially settled rides are left unchanged.
 * Refuses production. Deletes the synthetic rides it creates.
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

if (PROJECT === PRODUCTION) throw new Error("refusing production project");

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
  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${API_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: `964${phone}@hello-tiktok.app`,
        password,
        returnSecureToken: true,
      }),
    },
  );
  const json = await response.json();
  if (!json.idToken) throw new Error(`sign-in failed for ${phone}`);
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
  let json = {};
  try {
    json = raw ? JSON.parse(raw) : {};
  } catch (_) {
    throw new Error(`${name} ${response.status}`);
  }
  if (json.error) {
    const error = new Error(json.error.message || json.error.status || "callable_error");
    error.status = json.error.status;
    throw error;
  }
  return json.result || {};
}

async function firestore(method, docPath, body) {
  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents/${docPath}`,
    {
      method,
      headers: {
        Authorization: `Bearer ${loadAccessToken()}`,
        "Content-Type": "application/json",
      },
      body: body ? JSON.stringify(body) : undefined,
    },
  );
  const json = await response.json().catch(() => ({}));
  return { status: response.status, body: json };
}

function str(v) {
  return { stringValue: String(v) };
}
function bool(v) {
  return { booleanValue: Boolean(v) };
}
function field(doc, name) {
  const value = doc.body && doc.body.fields && doc.body.fields[name];
  if (!value) return undefined;
  if (Object.prototype.hasOwnProperty.call(value, "stringValue")) return value.stringValue;
  if (Object.prototype.hasOwnProperty.call(value, "booleanValue")) return value.booleanValue;
  if (Object.prototype.hasOwnProperty.call(value, "integerValue")) return value.integerValue;
  return value;
}

async function main() {
  const manager = await signIn("7700000209", MANAGER_PASSWORD);
  const driver = await signIn(DRIVER_PHONE, PASSWORD);
  const stamp = Date.now();
  const activeId = `adminUiCancel_${stamp}`;
  const settledId = `adminUiSettled_${stamp}`;
  const completedId = `adminUiCompleted_${stamp}`;
  const beforeDriver = await firestore("GET", `drivers/${driver.uid}`);
  const beforeActive = field(beforeDriver, "hasActiveRide") === true;
  const beforeStatus = field(beforeDriver, "operationalStatus") || "available";
  const beforeWallet = field(beforeDriver, "walletBalanceIqd");

  try {
    const seeded = await firestore(
      "PATCH",
      `rides/${activeId}?currentDocument.exists=false`,
      {
        fields: {
          status: str("accepted"),
          driverId: str(driver.uid),
          customerId: str("adminUiSmokeCustomer"),
          privateTesting: bool(true),
          earningsApplied: bool(false),
          cashCollectedByDriver: bool(false),
          notifyCustomer: bool(false),
          notifyDrivers: bool(false),
        },
      },
    );
    record("seed_active_ride", seeded.status === 200, `http=${seeded.status}`);

    await firestore(
      "PATCH",
      `drivers/${driver.uid}?updateMask.fieldPaths=hasActiveRide&updateMask.fieldPaths=operationalStatus`,
      {
        fields: {
          hasActiveRide: bool(true),
          operationalStatus: str("on_trip"),
        },
      },
    );

    const cancel = await callFunction("adminCancelActiveRide", manager.token, {
      rideId: activeId,
      reason: "staging admin button closeout",
      confirmed: true,
    });
    record(
      "cancel_active",
      cancel.ok === true && cancel.cancelled === true,
      JSON.stringify(cancel),
    );

    const ride = await firestore("GET", `rides/${activeId}`);
    record(
      "customer_ride_cancelled",
      field(ride, "status") === "cancelled" &&
        field(ride, "cancelledBy") === "admin" &&
        field(ride, "notifyCustomer") === true,
      `status=${field(ride, "status")} by=${field(ride, "cancelledBy")} notifyCustomer=${field(ride, "notifyCustomer")}`,
    );
    record(
      "driver_notified_flag",
      field(ride, "notifyDrivers") === true,
      `notifyDrivers=${field(ride, "notifyDrivers")}`,
    );

    const afterDriver = await firestore("GET", `drivers/${driver.uid}`);
    const online = field(afterDriver, "isOnline") === true;
    const releasedStatus = field(afterDriver, "operationalStatus");
    const releasedSafely = field(afterDriver, "hasActiveRide") === false &&
      (online ? releasedStatus === "available" : releasedStatus === "offline");
    record(
      "driver_released",
      releasedSafely,
      `online=${online} active=${field(afterDriver, "hasActiveRide")} status=${releasedStatus}`,
    );
    record(
      "wallet_unchanged",
      field(afterDriver, "walletBalanceIqd") === beforeWallet,
      "balance unchanged",
    );

    await firestore("PATCH", `rides/${settledId}?currentDocument.exists=false`, {
      fields: {
        status: str("inProgress"),
        driverId: str(driver.uid),
        customerId: str("adminUiSmokeCustomer"),
        privateTesting: bool(true),
        earningsApplied: bool(true),
      },
    });
    let settledBlocked = false;
    try {
      await callFunction("adminCancelActiveRide", manager.token, {
        rideId: settledId,
        reason: "must not cancel settled ride",
        confirmed: true,
      });
    } catch (error) {
      settledBlocked = /settled/i.test(String(error.message || ""));
    }
    const settledRide = await firestore("GET", `rides/${settledId}`);
    record(
      "settled_ride_protected",
      settledBlocked && field(settledRide, "status") === "inProgress",
      `blocked=${settledBlocked} status=${field(settledRide, "status")}`,
    );

    await firestore("PATCH", `rides/${completedId}?currentDocument.exists=false`, {
      fields: {
        status: str("completed"),
        driverId: str(driver.uid),
        customerId: str("adminUiSmokeCustomer"),
        privateTesting: bool(true),
      },
    });
    const completed = await callFunction("adminCancelActiveRide", manager.token, {
      rideId: completedId,
      reason: "must not cancel completed ride",
      confirmed: true,
    });
    const completedRide = await firestore("GET", `rides/${completedId}`);
    record(
      "completed_ride_unchanged",
      completed.cancelled === false && field(completedRide, "status") === "completed",
      `cancelled=${completed.cancelled} status=${field(completedRide, "status")}`,
    );
  } finally {
    await firestore("DELETE", `rides/${activeId}`).catch(() => {});
    await firestore("DELETE", `rides/${settledId}`).catch(() => {});
    await firestore("DELETE", `rides/${completedId}`).catch(() => {});
    await firestore(
      "PATCH",
      `drivers/${driver.uid}?updateMask.fieldPaths=hasActiveRide&updateMask.fieldPaths=operationalStatus`,
      {
        fields: {
          hasActiveRide: bool(beforeActive),
          operationalStatus: str(beforeStatus),
        },
      },
    ).catch(() => {});
  }

  const failed = results.filter((row) => !row.ok);
  const out = path.join(__dirname, "..", "tmp", "admin_cancel_active_ride_staging_result.json");
  fs.mkdirSync(path.dirname(out), { recursive: true });
  fs.writeFileSync(
    out,
    JSON.stringify({ project: PROJECT, at: new Date().toISOString(), pass: failed.length === 0, results }, null, 2),
  );
  if (failed.length) process.exit(1);
}

main().catch((error) => {
  console.error(error && error.message ? error.message : error);
  process.exit(1);
});
