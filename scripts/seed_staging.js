"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";
const API_KEY = "AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os";
const MANAGER_EMAIL = "9647700000209@hello-tiktok.app";
const MANAGER_PASSWORD = "Staging209Hilla!";
const MANAGER_PHONE = "7700000209";

if (PROJECT === PRODUCTION) {
  throw new Error("refusing production project");
}

function loadAccessToken() {
  const file = path.join(os.homedir(), ".config", "configstore", "firebase-tools.json");
  const raw = JSON.parse(fs.readFileSync(file, "utf8"));
  const token = raw.tokens && raw.tokens.access_token;
  if (!token) throw new Error("firebase access token missing");
  return token;
}

function encode(value) {
  if (value === null || value === undefined) return { nullValue: null };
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

async function request(method, url, body, extraHeaders = {}) {
  const headers = {
    Authorization: `Bearer ${loadAccessToken()}`,
    "Content-Type": "application/json",
    ...extraHeaders,
  };
  const response = await fetch(url, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch (_) {
    json = { raw: text.slice(0, 500) };
  }
  return { status: response.status, json };
}

async function putDoc(docPath, data) {
  const url =
    `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents/${docPath}`;
  const result = await request("PATCH", url, { fields: encode(data).mapValue.fields });
  if (result.status >= 300) {
    throw new Error(`${docPath} ${result.status} ${JSON.stringify(result.json)}`);
  }
  console.log("wrote", docPath);
}

async function enableEmailPassword() {
  const url =
    `https://identitytoolkit.googleapis.com/admin/v2/projects/${PROJECT}/config?updateMask=signIn.email`;
  const result = await request("PATCH", url, {
    signIn: { email: { enabled: true, passwordRequired: true } },
  });
  console.log("auth email", result.status, result.json && result.json.error
    ? result.json.error.message
    : "ok");
}

async function ensureManager() {
  const signup = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${API_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: MANAGER_EMAIL,
        password: MANAGER_PASSWORD,
        returnSecureToken: true,
      }),
    },
  );
  const json = await signup.json();
  if (json.localId) return json.localId;
  if (String(json.error && json.error.message).includes("EMAIL_EXISTS")) {
    const lookup = await request(
      "POST",
      `https://identitytoolkit.googleapis.com/v1/projects/${PROJECT}/accounts:lookup`,
      { email: [MANAGER_EMAIL] },
    );
    const user = lookup.json && lookup.json.users && lookup.json.users[0];
    if (user && user.localId) return user.localId;
  }
  throw new Error(`manager auth failed ${JSON.stringify(json)}`);
}

async function main() {
  const pairs = [
    ["shumali", "madhatiyah", 7100],
    ["madhatiyah", "shumali", 7200],
    ["madhatiyah", "hashimiya_center", 7300],
    ["hashimiya_center", "madhatiyah", 7400],
    ["madhatiyah", "qasim", 7500],
    ["qasim", "madhatiyah", 7600],
    ["hashimiya_center", "qasim", 7700],
    ["qasim", "hashimiya_center", 7800],
  ];
  const areas = [
    ["shumali", "Al-Shumali", "ناحية الشوملي", 32.328, 44.918],
    ["madhatiyah", "Al-Madhatiyah", "ناحية المدحتية", 32.3964, 44.6536],
    ["hashimiya_center", "Hashimiya Center", "ناحية مركز الهاشمية", 32.374, 44.665],
    ["qasim", "Al-Qasim", "ناحية القاسم", 32.3014, 44.6892],
  ];

  let uid = "";
  try {
    await enableEmailPassword();
    uid = await ensureManager();
    await putDoc(`users/${uid}`, {
      phone: MANAGER_PHONE,
      role: "manager",
      name: "Staging Manager",
      age: 40,
      email: MANAGER_EMAIL,
      isBlocked: false,
      environment: "staging-209",
    });
  } catch (error) {
    console.log("auth seed skipped:", error.message);
  }

  await putDoc("config/promotionalCampaigns", {
    enabled: false,
    environment: "staging-209",
    note: "Master switch stays off until a separate approval.",
  });
  await putDoc("config/app", {
    androidUpdateMode: "off",
    iosUpdateMode: "off",
    androidStoreConfirmed: false,
    iosStoreConfirmed: false,
    minAndroidBuild: 0,
    minIosBuild: 0,
    environment: "staging-209",
  });
  await putDoc("serviceDistricts/hashimiya", {
    nameEn: "Al-Hashimiya District",
    nameAr: "قضاء الهاشمية",
    provinceId: "babil",
    countryId: "iq",
    status: "active",
  });
  for (const [id, nameEn, nameAr, lat, lng] of areas) {
    await putDoc(`serviceSubDistricts/${id}`, {
      districtId: "hashimiya",
      provinceId: "babil",
      countryId: "iq",
      nameEn,
      nameAr,
      latitude: lat,
      longitude: lng,
      searchRadiusKm: 25,
      status: "active",
      services: ["ride"],
      useGlobalCommission: true,
      environment: "staging-209",
    });
  }
  for (const [origin, destination, fare] of pairs) {
    await putDoc(`config/cross_area_pricing_${origin}_to_${destination}`, {
      kind: "cross_area",
      originSubDistrictId: origin,
      destinationSubDistrictId: destination,
      subDistrictId: origin,
      maxDistanceKm: 20,
      environment: "staging-209",
      brackets: [{ minKm: 0, maxKm: 20, priceIqd: fare }],
    });
  }
  console.log("staging seed complete");
  console.log(`manager phone ${MANAGER_PHONE}`);
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});
