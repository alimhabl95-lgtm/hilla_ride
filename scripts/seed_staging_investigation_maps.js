"use strict";

/**
 * Staging-only QA fixtures for admin investigation maps.
 * Project: hilla-ride-stg-209 — never hello-tiktok-57dc5.
 * Does not read or copy production data.
 */

const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";
const API_KEY = "AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os";

const QA_ADMIN_PHONE = "7700000299";
const QA_ADMIN_PASSWORD = "MapQA209Temp!";
const QA_ADMIN_EMAIL = `964${QA_ADMIN_PHONE}@hello-tiktok.app`;

const PREFIX = "staging_inv_maps_";

if (PROJECT === PRODUCTION) {
  throw new Error("refusing production project");
}

function loadAccessToken() {
  const file = path.join(os.homedir(), ".config", "configstore", "firebase-tools.json");
  const raw = JSON.parse(fs.readFileSync(file, "utf8"));
  const token = raw.tokens && raw.tokens.access_token;
  if (!token) throw new Error("firebase access token missing — run firebase login");
  return token;
}

function encode(value) {
  if (value === null || value === undefined) return { nullValue: null };
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") {
    return Number.isInteger(value)
      ? { integerValue: String(value) }
      : { doubleValue: value };
  }
  if (typeof value === "string") return { stringValue: value };
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(encode) } };
  }
  const fields = {};
  for (const [key, nested] of Object.entries(value)) {
    fields[key] = encode(nested);
  }
  return { mapValue: { fields } };
}

async function patchDoc(docPath, data) {
  const url =
    `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents/${docPath}`;
  const response = await fetch(url, {
    method: "PATCH",
    headers: {
      Authorization: `Bearer ${loadAccessToken()}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ fields: encode(data).mapValue.fields }),
  });
  const text = await response.text();
  if (response.status >= 300) {
    throw new Error(`${docPath} ${response.status} ${text.slice(0, 400)}`);
  }
  console.log("wrote", docPath);
}

async function ensureAuthUser({ email, password }) {
  const signup = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${API_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    },
  );
  const json = await signup.json();
  if (json.localId) return json.localId;
  if (String(json.error && json.error.message).includes("EMAIL_EXISTS")) {
    const response = await fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${API_KEY}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password, returnSecureToken: true }),
      },
    );
    const signIn = await response.json();
    if (signIn.localId) return signIn.localId;
  }
  throw new Error(`auth failed ${JSON.stringify(json)}`);
}

async function main() {
  const now = new Date();
  const adminUid = await ensureAuthUser({
    email: QA_ADMIN_EMAIL,
    password: QA_ADMIN_PASSWORD,
  });

  await patchDoc(`users/${adminUid}`, {
    phone: QA_ADMIN_PHONE,
    role: "manager",
    name: "Staging Map QA (temp)",
    age: 30,
    email: QA_ADMIN_EMAIL,
    isBlocked: false,
    environment: "staging-investigation-maps-qa",
    note: "Temporary QA only — delete after map verification",
  });

  const customerId = `${PREFIX}customer_01`;
  const driverId = `${PREFIX}driver_01`;

  await patchDoc(`users/${customerId}`, {
    phone: "7700000901",
    role: "customer",
    name: "زبون اختبار الخرائط",
    nameEn: "Map QA Customer",
    isBlocked: false,
    environment: "staging-investigation-maps-qa",
  });

  await patchDoc(`users/${driverId}`, {
    phone: "7700000902",
    role: "driver",
    name: "سائق اختبار الخرائط",
    isBlocked: false,
    environment: "staging-investigation-maps-qa",
  });

  await patchDoc(`drivers/${driverId}`, {
    name: "سائق اختبار الخرائط",
    phone: "7700000902",
    vehicleType: "tuktuk",
    vehiclePlate: "MAP-209",
    isOnline: false,
    assignedDistrictId: "hashimiya",
    assignedSubDistrictId: "shumali",
    latitude: 32.329,
    longitude: 44.919,
    environment: "staging-investigation-maps-qa",
  });

  const pickupShumali = { lat: 32.328, lng: 44.918 };
  const destMadhatiyah = { lat: 32.3964, lng: 44.6536 };

  await patchDoc(`bookingFailures/${PREFIX}failure_with_coords`, {
    userId: customerId,
    reason: "outside_area",
    errorCode: "outside_area",
    category: "service_area",
    functionName: "createRide",
    source: "server",
    districtId: "hashimiya",
    subDistrictId: "shumali",
    distanceKm: 12.4,
    pickupLat: pickupShumali.lat,
    pickupLng: pickupShumali.lng,
    destinationLat: destMadhatiyah.lat,
    destinationLng: destMadhatiyah.lng,
    pickupLabel: "اختبار — نقطة انطلاق الشوملي",
    destinationLabel: "اختبار — وجهة المدحتية",
    appPlatform: "android",
    appBuild: 209,
    createdAt: now,
    environment: "staging-investigation-maps-qa",
  });

  await patchDoc(`bookingFailures/${PREFIX}failure_boundary_only`, {
    userId: customerId,
    reason: "[firebase_functions/unavailable] UNAVAILABLE",
    districtId: "hashimiya",
    subDistrictId: "madhatiyah",
    distanceKm: 8.2,
    createdAt: new Date(now.getTime() - 3600_000),
    environment: "staging-investigation-maps-qa",
  });

  await patchDoc(`bookingFailures/${PREFIX}failure_client_stack`, {
    userId: customerId,
    reason:
      "[firebase_functions/failed-precondition] invalid_distance\n\n#0 RideService.bookRide (synthetic stack for QA)",
    districtId: "hashimiya",
    subDistrictId: "shumali",
    distanceKm: 19.8,
    appPlatform: "ios",
    appBuild: 215,
    createdAt: new Date(now.getTime() - 7200_000),
    environment: "staging-investigation-maps-qa",
  });

  const completedRideId = `${PREFIX}ride_completed`;
  await patchDoc(`rides/${completedRideId}`, {
    customerId,
    driverId,
    status: "completed",
    privateTesting: true,
    pickupLabel: "انطلاق اختبار مكتمل",
    destinationLabel: "وجهة اختبار مكتمل",
    pickupLabelAr: "انطلاق اختبار مكتمل",
    destinationLabelAr: "وجهة اختبار مكتمل",
    pickupLat: pickupShumali.lat,
    pickupLng: pickupShumali.lng,
    destinationLat: destMadhatiyah.lat,
    destinationLng: destMadhatiyah.lng,
    districtId: "hashimiya",
    subDistrictId: "shumali",
    distanceKm: 11.5,
    fareAmountIqd: 6500,
    originalFareIqd: 6500,
    paymentMethod: "cash",
    rideNumber: 920901,
    offeredDriverIds: [driverId, `${PREFIX}driver_shadow_02`],
    notifiedDriverIds: [driverId, `${PREFIX}driver_shadow_02`, `${PREFIX}driver_shadow_03`],
    routePoints: [
      { lat: pickupShumali.lat, lng: pickupShumali.lng },
      { lat: 32.35, lng: 44.8 },
      { lat: 32.37, lng: 44.72 },
      { lat: destMadhatiyah.lat, lng: destMadhatiyah.lng },
    ],
    createdAt: new Date(now.getTime() - 86_400_000),
    matchedAt: new Date(now.getTime() - 86_300_000),
    acceptedAt: new Date(now.getTime() - 86_200_000),
    startedAt: new Date(now.getTime() - 86_100_000),
    completedAt: new Date(now.getTime() - 86_000_000),
    cashCollectedByDriver: true,
    environment: "staging-investigation-maps-qa",
  });

  const cancelledRideId = `${PREFIX}ride_cancelled`;
  await patchDoc(`rides/${cancelledRideId}`, {
    customerId,
    driverId,
    status: "cancelled",
    privateTesting: true,
    pickupLabel: "انطلاق اختبار ملغى",
    destinationLabel: "وجهة اختبار ملغى",
    pickupLat: 32.3014,
    pickupLng: 44.6892,
    destinationLat: 32.374,
    destinationLng: 44.665,
    districtId: "hashimiya",
    subDistrictId: "qasim",
    distanceKm: 6.2,
    fareAmountIqd: 5000,
    paymentMethod: "cash",
    rideNumber: 920902,
    offeredDriverIds: [driverId],
    notifiedDriverIds: [driverId],
    cancelledBy: "customer",
    cancelReason: "تغيير الخطة — بيانات اختبار",
    statusBeforeCancel: "matched",
    createdAt: new Date(now.getTime() - 172_800_000),
    matchedAt: new Date(now.getTime() - 172_700_000),
    cancelledAt: new Date(now.getTime() - 172_650_000),
    environment: "staging-investigation-maps-qa",
  });

  const summary = {
    project: PROJECT,
    adminUrl: "https://hilla-ride-stg-209.web.app",
    adminPhone: QA_ADMIN_PHONE,
    adminPassword: QA_ADMIN_PASSWORD,
    adminEmail: QA_ADMIN_EMAIL,
    adminUidTail: adminUid.slice(-8),
    fixturePrefix: PREFIX,
    bookingFailureIds: [
      `${PREFIX}failure_with_coords`,
      `${PREFIX}failure_boundary_only`,
      `${PREFIX}failure_client_stack`,
    ],
    rideIds: [completedRideId, cancelledRideId],
    customerId,
    driverId,
    note: "Synthetic staging data only. Safe to delete documents matching staging_inv_maps_*",
  };

  const outPath = path.join(__dirname, "..", "tmp", "staging_investigation_maps_qa.json");
  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  fs.writeFileSync(outPath, JSON.stringify(summary, null, 2));
  console.log(JSON.stringify(summary, null, 2));
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});