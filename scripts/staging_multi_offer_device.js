"use strict";

/**
 * One-phone staging offer waves for Build 219.
 *
 * Refuses production. Does not edit driver documents.
 * Offers are stamped as private-testing rides so only the designated
 * staging driver is notified.
 *
 * Phone setup:
 *   Install HelloTukTuk-1.1.5-219-staging.apk.
 *   Sign in as 7700002154 / Staging215Test!
 *   Go online inside the assigned service area and allow notifications
 *   and overlay.
 *
 * Then, from this repo:
 *   node scripts/staging_multi_offer_device.js --wave 2
 *   node scripts/staging_multi_offer_device.js --wave 3
 *   node scripts/staging_multi_offer_device.js --wave 5
 *   node scripts/staging_multi_offer_device.js --stop
 */
const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";
const API_KEY = "AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os";
const REGION = "us-central1";
const MANAGER_PASSWORD = "Staging209Hilla!";
const PASSWORD = "Staging215Test!";
const CUSTOMER_PHONE = "7700002151";
const DRIVER_PHONE = "7700002154";
const STATE_FILE = path.join(__dirname, "..", "tmp", "staging-wave-219.json");

if (PROJECT === PRODUCTION) throw new Error("refusing production project");

function arg(name) {
  const index = process.argv.indexOf(name);
  return index === -1 ? "" : process.argv[index + 1] || "";
}

function loadAccessToken() {
  const file = path.join(os.homedir(), ".config", "configstore", "firebase-tools.json");
  const raw = JSON.parse(fs.readFileSync(file, "utf8"));
  const token = raw.tokens && raw.tokens.access_token;
  if (!token) throw new Error("firebase access token missing");
  return token;
}

async function signIn(phone) {
  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${API_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: `964${phone}@hello-tiktok.app`,
        password: phone === "7700000209" ? MANAGER_PASSWORD : PASSWORD,
        returnSecureToken: true,
      }),
    },
  );
  const json = await response.json();
  if (!json.idToken) throw new Error(`sign-in ${phone} failed`);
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
  const json = await response.json();
  if (json.error) throw new Error(json.error.message || name);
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
  const text = await response.text();
  if (response.status === 404) return null;
  const json = text ? JSON.parse(text) : {};
  if (response.status >= 300) {
    throw new Error(`${method} ${docPath} ${response.status} ${text.slice(0, 240)}`);
  }
  return json;
}

function readNumber(fields, key) {
  const item = fields && fields[key];
  if (!item) return null;
  const value = Number(item.integerValue || item.doubleValue);
  return Number.isFinite(value) ? value : null;
}

function readString(fields, key) {
  return fields && fields[key] ? fields[key].stringValue || "" : "";
}

function readBool(fields, key) {
  return Boolean(fields && fields[key] && fields[key].booleanValue);
}

function readArray(fields, key) {
  const values = fields && fields[key] && fields[key].arrayValue
    ? fields[key].arrayValue.values || []
    : [];
  return values.map((item) => item.stringValue || "");
}

function readTime(fields, key) {
  const item = fields && fields[key];
  if (!item || !item.timestampValue) return 0;
  return Date.parse(item.timestampValue) || 0;
}

function loadState() {
  try {
    return JSON.parse(fs.readFileSync(STATE_FILE, "utf8"));
  } catch (_) {
    return { rideIds: [] };
  }
}

function saveState(state) {
  fs.mkdirSync(path.dirname(STATE_FILE), { recursive: true });
  fs.writeFileSync(STATE_FILE, JSON.stringify(state, null, 2));
}

async function cancelTracked(customer) {
  const state = loadState();
  for (const rideId of state.rideIds || []) {
    await callFunction("cancelRide", customer.token, {
      rideId,
      cancelledBy: "customer",
    }).catch((error) => console.log("cancel", rideId, error.message));
    await firestore("DELETE", `rides/${rideId}`).catch((error) => {
      console.log("delete", rideId, error.message);
    });
  }
  saveState({ rideIds: [] });
}

function eligibility(fields) {
  const reasons = [];
  if (!readBool(fields, "isOnline")) reasons.push("offline");
  if (readString(fields, "approvalStatus") !== "approved") reasons.push("not_approved");
  if (readBool(fields, "isBlocked")) reasons.push("blocked");
  if (readBool(fields, "isRemoved")) reasons.push("removed");
  if (readBool(fields, "hasActiveRide")) reasons.push("active_ride");
  const wallet = readNumber(fields, "walletBalanceIqd") || 0;
  if (readString(fields, "walletStatus") === "blocked" || wallet < 1000) reasons.push("wallet");
  const lat = readNumber(fields, "latitude");
  const lng = readNumber(fields, "longitude");
  if (lat == null || lng == null) reasons.push("no_coordinates");
  const seen = readTime(fields, "locationUpdatedAt");
  if (!seen) reasons.push("no_gps_timestamp");
  else if (Date.now() - seen > 60 * 60 * 1000) reasons.push("gps_older_than_60_min");
  if (!readString(fields, "assignedSubDistrictId")) reasons.push("no_service_area");
  return { reasons, lat, lng };
}

async function main() {
  const wave = Number(arg("--wave"));
  const stop = process.argv.includes("--stop");
  if (!stop && ![2, 3, 5].includes(wave)) {
    throw new Error("use --wave 2, --wave 3, --wave 5, or --stop");
  }
  const manager = await signIn("7700000209");
  const customer = await signIn(CUSTOMER_PHONE);
  const driver = await signIn(DRIVER_PHONE);
  if (stop) {
    await cancelTracked(customer);
    await callFunction("setPrivateTestingMode", manager.token, { enabled: false });
    console.log(JSON.stringify({ project: PROJECT, stopped: true }));
    return;
  }

  const driverDoc = await firestore("GET", `drivers/${driver.uid}`);
  const fields = driverDoc && driverDoc.fields ? driverDoc.fields : {};
  const check = eligibility(fields);
  console.log(JSON.stringify({
    project: PROJECT,
    driverOnline: readBool(fields, "isOnline"),
    hasFcmToken: readString(fields, "fcmToken").length > 0,
    serviceArea: readString(fields, "assignedSubDistrictId"),
    gpsAgeMin: readTime(fields, "locationUpdatedAt")
      ? Math.round((Date.now() - readTime(fields, "locationUpdatedAt")) / 60000)
      : null,
    excluded: check.reasons,
  }));
  if (check.reasons.length) {
    throw new Error(`driver is not eligible: ${check.reasons.join(",")}`);
  }

  await cancelTracked(customer);
  await callFunction("setPrivateTestingMode", manager.token, {
    enabled: true,
    customerPhone: CUSTOMER_PHONE,
    driverPhone: DRIVER_PHONE,
  });

  const now = Date.now();
  const rideIds = [];
  for (let index = 0; index < wave; index += 1) {
    const rideId = `b219-${now}-${index}`;
    rideIds.push(rideId);
    const createdAt = new Date(now - (wave - index) * 1000).toISOString();
    await firestore("PATCH", `rides/${rideId}`, {
      fields: {
        customerId: { stringValue: customer.uid },
        status: { stringValue: "searching" },
        offeredDriverIds: { arrayValue: { values: [] } },
        districtId: { stringValue: readString(fields, "assignedDistrictId") || "hashimiya" },
        subDistrictId: { stringValue: readString(fields, "assignedSubDistrictId") },
        fareAmountIqd: { integerValue: String(2500 + index * 500) },
        commissionPercent: { integerValue: "10" },
        platformCommissionIqd: { integerValue: "250" },
        driverEarningsIqd: { integerValue: "2250" },
        pickupLabel: { stringValue: `انطلاق ${index + 1}` },
        destinationLabel: { stringValue: `وجهة ${index + 1}` },
        pickupLat: { doubleValue: check.lat + index * 0.008 },
        pickupLng: { doubleValue: check.lng },
        destinationLat: { doubleValue: check.lat + 0.05 },
        destinationLng: { doubleValue: check.lng + 0.02 },
        distanceKm: { doubleValue: 8 },
        paymentMethod: { stringValue: "cash" },
        notifyDrivers: { booleanValue: false },
        privateTesting: { booleanValue: true },
        privateTestingDriverUid: { stringValue: driver.uid },
        privateTestingCustomerUid: { stringValue: customer.uid },
        privateTestingLabel: { stringValue: "اختبار خاص" },
        createdAt: { timestampValue: createdAt },
      },
    });
  }
  saveState({ rideIds });

  const results = [];
  for (let attempt = 0; attempt < 20; attempt += 1) {
    await new Promise((resolve) => setTimeout(resolve, 1000));
    results.length = 0;
    for (const rideId of rideIds) {
      const doc = await firestore("GET", `rides/${rideId}`);
      const rideFields = doc && doc.fields ? doc.fields : {};
      results.push({
        rideId,
        status: readString(rideFields, "status"),
        offered: readArray(rideFields, "offeredDriverIds"),
        pickupLat: readNumber(rideFields, "pickupLat"),
      });
    }
    if (results.every((item) => item.status === "matched")) break;
  }
  const ordered = results.slice().sort((a, b) => a.pickupLat - b.pickupLat);
  console.log(JSON.stringify({
    project: PROJECT,
    wave,
    nearestFirst: ordered.map((item) => item.rideId),
    onlyDesignatedDriver: results.every(
      (item) => item.offered.length === 1 && item.offered[0] === driver.uid,
    ),
    results,
    next: "Look at the phone. Run --wave 3 or --wave 5 next, then --stop.",
  }, null, 2));
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});
