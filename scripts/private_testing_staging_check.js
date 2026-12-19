"use strict";

/**
 * Staging-only isolation check for private testing.
 * Refuses the production project. Disables the session before exiting.
 */
const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";
const API_KEY = "AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os";
const REGION = "us-central1";
const MANAGER_EMAIL = "9647700000209@hello-tiktok.app";
const MANAGER_PASSWORD = "Staging209Hilla!";
const PASSWORD = "Staging215Test!";
const CUSTOMER_PHONE = "7700002151";
const OTHER_CUSTOMER_PHONE = "7700002152";
const DRIVER_PHONE = "7700002154";
const OTHER_DRIVER_PHONE = "7700002153";

if (PROJECT === PRODUCTION) {
  throw new Error("refusing production project");
}

const results = [];

function record(name, ok, detail) {
  results.push({ name, ok, detail });
  console.log(`${ok ? "PASS" : "FAIL"} ${name}: ${detail}`);
}

function loadAccessToken() {
  const file = path.join(os.homedir(), ".config", "configstore", "firebase-tools.json");
  const raw = JSON.parse(fs.readFileSync(file, "utf8"));
  const token = raw.tokens && raw.tokens.access_token;
  if (!token) throw new Error("firebase access token missing");
  return token;
}

async function signIn(phone) {
  const digits = `964${phone}`;
  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${API_KEY}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: `${digits}@hello-tiktok.app`,
        password: phone === "7700000209" ? MANAGER_PASSWORD : PASSWORD,
        returnSecureToken: true,
      }),
    },
  );
  const json = await response.json();
  if (!json.idToken) {
    throw new Error(`sign-in ${phone} failed ${JSON.stringify(json.error || json)}`);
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
    const message = json.error.message || json.error.status || "callable_error";
    const error = new Error(message);
    error.status = json.error.status;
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
  const text = await response.text();
  let json;
  try {
    json = text ? JSON.parse(text) : {};
  } catch (_) {
    throw new Error(`${method} ${docPath} ${response.status} ${text.slice(0, 180)}`);
  }
  if (response.status >= 300) {
    throw new Error(`${method} ${docPath} ${response.status} ${text.slice(0, 400)}`);
  }
  return json;
}

function field(value) {
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") return { integerValue: String(value) };
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(field) } };
  }
  return { stringValue: String(value) };
}

function readNumber(fields, key) {
  const item = fields && fields[key];
  if (!item) return 0;
  return Number(item.integerValue || item.doubleValue || 0);
}

function readString(fields, key) {
  const item = fields && fields[key];
  return item ? item.stringValue || "" : "";
}

function readBool(fields, key) {
  const item = fields && fields[key];
  return item ? item.booleanValue === true : false;
}

async function writeRide(id, data) {
  const fields = {};
  for (const [key, value] of Object.entries(data)) fields[key] = field(value);
  await firestore("PATCH", `rides/${id}`, { fields });
}

async function readDoc(docPath) {
  return firestore("GET", docPath);
}

async function deleteDoc(docPath) {
  await firestore("DELETE", docPath);
}

async function main() {
  const manager = await signIn("7700000209");
  const customer = await signIn(CUSTOMER_PHONE);
  const otherCustomer = await signIn(OTHER_CUSTOMER_PHONE);
  const driver = await signIn(DRIVER_PHONE);
  const otherDriver = await signIn(OTHER_DRIVER_PHONE);
  const created = [];
  const stamp = Date.now();

  async function prepareOtherDriver() {
    await firestore("PATCH", `drivers/${otherDriver.uid}`, {
      fields: {
        approvalStatus: { stringValue: "approved" },
        assignedSubDistrictId: { stringValue: "shumali" },
        assignedDistrictId: { stringValue: "hashimiya" },
        walletBalanceIqd: { integerValue: "50000" },
        walletStatus: { stringValue: "active" },
        isBlocked: { booleanValue: false },
        isRemoved: { booleanValue: false },
        hasActiveRide: { booleanValue: false },
        operationalStatus: { stringValue: "available" },
      },
    });
  }

  async function retireOtherDriver() {
    await firestore("PATCH", `drivers/${otherDriver.uid}`, {
      fields: {
        approvalStatus: { stringValue: "pending" },
        isRemoved: { booleanValue: true },
        walletBalanceIqd: { integerValue: "0" },
        hasActiveRide: { booleanValue: false },
        operationalStatus: { stringValue: "available" },
      },
    });
  }

  try {
    await prepareOtherDriver();
    const enabled = await callFunction("setPrivateTestingMode", manager.token, {
      enabled: true,
      customerPhone: CUSTOMER_PHONE,
      driverPhone: DRIVER_PHONE,
    });
    record(
      "enable by phone",
      enabled.active === true &&
        enabled.customerUid === customer.uid &&
        enabled.driverUid === driver.uid &&
        enabled.durationMs === 2 * 60 * 60 * 1000 &&
        enabled.remainingMs > 60 * 60 * 1000,
      `customer ${enabled.customerUid} driver ${enabled.driverUid} remainingMs ${enabled.remainingMs}`,
    );

    const same = await callFunction("setPrivateTestingMode", manager.token, {
      enabled: true,
      customerPhone: CUSTOMER_PHONE,
      driverPhone: CUSTOMER_PHONE,
    }).then(() => "allowed").catch((error) => error.message);
    record("reject same account", String(same).includes("same_account"), same);

    const privateRide = `pt-${stamp}-private`;
    const ordinaryRide = `pt-${stamp}-ordinary`;
    created.push(privateRide, ordinaryRide);
    await writeRide(privateRide, {
      customerId: customer.uid,
      status: "matched",
      offeredDriverIds: [otherDriver.uid, driver.uid],
      privateTesting: true,
      privateTestingDriverUid: driver.uid,
      privateTestingLabel: "اختبار خاص",
      districtId: "hashimiya",
      subDistrictId: "shumali",
      fareAmountIqd: 1000,
      commissionPercent: 10,
      platformCommissionIqd: 100,
      driverEarningsIqd: 900,
      pickupLabel: "private test pickup",
      destinationLabel: "private test destination",
    });
    await writeRide(ordinaryRide, {
      customerId: otherCustomer.uid,
      status: "matched",
      offeredDriverIds: [driver.uid, otherDriver.uid],
      districtId: "hashimiya",
      subDistrictId: "shumali",
      fareAmountIqd: 1000,
      commissionPercent: 10,
      platformCommissionIqd: 100,
      driverEarningsIqd: 900,
      pickupLabel: "ordinary pickup",
      destinationLabel: "ordinary destination",
    });

    const otherAcceptPrivate = await callFunction("acceptRide", otherDriver.token, {
      rideId: privateRide,
    }).then(() => "accepted").catch((error) => error.message);
    record(
      "other driver cannot accept test ride",
      String(otherAcceptPrivate).includes("ride_unavailable"),
      otherAcceptPrivate,
    );

    const driverAcceptOrdinary = await callFunction("acceptRide", driver.token, {
      rideId: ordinaryRide,
    }).then(() => "accepted").catch((error) => error.message);
    record(
      "test driver cannot accept an ordinary ride during the session",
      String(driverAcceptOrdinary).includes("ride_unavailable"),
      driverAcceptOrdinary,
    );

    const driverAcceptPrivate = await callFunction("acceptRide", driver.token, {
      rideId: privateRide,
    }).then(() => "accepted").catch((error) => error.message);
    const privateAfter = await readDoc(`rides/${privateRide}`);
    record(
      "test driver can accept the test ride",
      driverAcceptPrivate === "accepted" &&
        readString(privateAfter.fields, "driverId") === driver.uid &&
        readString(privateAfter.fields, "status") === "accepted",
      driverAcceptPrivate,
    );

    await callFunction("cancelRide", customer.token, {
      rideId: privateRide,
      cancelledBy: "customer",
    }).catch((error) => record("cancel test ride", false, error.message));
    const driverBefore = await readDoc(`drivers/${driver.uid}`);
    const ridesBefore = readNumber(driverBefore.fields, "completedRidesCount");
    const walletBefore = readNumber(driverBefore.fields, "walletBalanceIqd");

    const privateCash = `pt-${stamp}-cash`;
    const normalCash = `pt-${stamp}-normal-cash`;
    created.push(privateCash, normalCash);
    await writeRide(privateCash, {
      customerId: customer.uid,
      driverId: driver.uid,
      status: "awaitingCashPayment",
      privateTesting: true,
      privateTestingDriverUid: driver.uid,
      fareAmountIqd: 1000,
      commissionPercent: 10,
      platformCommissionIqd: 100,
      driverEarningsIqd: 900,
      earningsApplied: false,
      districtId: "hashimiya",
      subDistrictId: "shumali",
    });
    const privateCashResult = await callFunction("confirmCashCollected", driver.token, {
      rideId: privateCash,
    });
    const privateCashDoc = await readDoc(`rides/${privateCash}`);
    const driverAfterPrivate = await readDoc(`drivers/${driver.uid}`);
    record(
      "private completion skips commercial accounting",
      privateCashResult.commercialAccounting === "excluded" &&
        readString(privateCashDoc.fields, "status") === "completed" &&
        readBool(privateCashDoc.fields, "earningsApplied") &&
        readNumber(driverAfterPrivate.fields, "completedRidesCount") === ridesBefore &&
        readNumber(driverAfterPrivate.fields, "walletBalanceIqd") === walletBefore,
      `status ${readString(privateCashDoc.fields, "status")} rides ${readNumber(driverAfterPrivate.fields, "completedRidesCount")} wallet ${readNumber(driverAfterPrivate.fields, "walletBalanceIqd")}`,
    );

    const disabled = await callFunction("setPrivateTestingMode", manager.token, {
      enabled: false,
    });
    record("immediate disable", disabled.active !== true, `active ${disabled.active}`);

    const oldStamp = `pt-${stamp}-after-stop`;
    created.push(oldStamp);
    await writeRide(oldStamp, {
      customerId: customer.uid,
      status: "searching",
      offeredDriverIds: [otherDriver.uid, driver.uid],
      privateTesting: true,
      privateTestingDriverUid: driver.uid,
      districtId: "hashimiya",
      subDistrictId: "shumali",
      fareAmountIqd: 1000,
    });
    const lateAccept = await callFunction("acceptRide", otherDriver.token, {
      rideId: oldStamp,
    }).then(() => "accepted").catch((error) => error.message);
    record(
      "stamped ride stays isolated after disable",
      String(lateAccept).includes("ride_unavailable"),
      lateAccept,
    );

    await writeRide(normalCash, {
      customerId: otherCustomer.uid,
      driverId: driver.uid,
      status: "awaitingCashPayment",
      fareAmountIqd: 1000,
      commissionPercent: 10,
      platformCommissionIqd: 100,
      driverEarningsIqd: 900,
      earningsApplied: false,
      districtId: "hashimiya",
      subDistrictId: "shumali",
    });
    await callFunction("confirmCashCollected", driver.token, { rideId: normalCash });
    let driverAfterNormal = await readDoc(`drivers/${driver.uid}`);
    for (let attempt = 0; attempt < 8; attempt += 1) {
      const settled =
        readNumber(driverAfterNormal.fields, "completedRidesCount") === ridesBefore + 1 &&
        readNumber(driverAfterNormal.fields, "walletBalanceIqd") === walletBefore - 100;
      if (settled) break;
      await new Promise((resolve) => setTimeout(resolve, 2000));
      driverAfterNormal = await readDoc(`drivers/${driver.uid}`);
    }
    const normalDoc = await readDoc(`rides/${normalCash}`);
    const ridesAfter = readNumber(driverAfterNormal.fields, "completedRidesCount");
    const walletAfter = readNumber(driverAfterNormal.fields, "walletBalanceIqd");
    record(
      "ordinary completion still settles once",
      readString(normalDoc.fields, "status") === "completed" &&
        readBool(normalDoc.fields, "earningsApplied") &&
        ridesAfter === ridesBefore + 1 &&
        walletAfter === walletBefore - 100,
      `rides ${ridesBefore} -> ${ridesAfter}, wallet ${walletBefore} -> ${walletAfter}`,
    );
  } finally {
    await retireOtherDriver().catch((error) => console.log("restore other driver", error.message));
    await callFunction("setPrivateTestingMode", manager.token, { enabled: false })
      .catch((error) => console.log("disable cleanup", error.message));
    for (const id of created) {
      await deleteDoc(`rides/${id}`).catch((error) => console.log("delete", id, error.message));
    }
    await firestore("PATCH", `drivers/${driver.uid}`, {
      fields: {
        hasActiveRide: { booleanValue: false },
        operationalStatus: { stringValue: "available" },
      },
    }).catch((error) => console.log("driver release", error.message));
  }

  const failed = results.filter((item) => !item.ok);
  console.log(JSON.stringify({ project: PROJECT, passed: results.length - failed.length, failed: failed.length, results }, null, 2));
  if (failed.length) process.exitCode = 1;
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
