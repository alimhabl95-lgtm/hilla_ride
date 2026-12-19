"use strict";

/**
 * Staging-only campaign checks. Refuses production.
 * Creates isolated staging campaigns, demonstrates published-client
 * preview/createRide redemption, then turns the staging master switch off.
 */
const fs = require("fs");
const os = require("os");
const path = require("path");
const {
  discountForFare,
  customerPays,
} = require("../functions/promotional_campaigns");
const {
  quoteDistanceKm,
  quoteFareFromDistanceKm,
} = require("../functions/fare_quote");

const PROJECT = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";
const API_KEY = "AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os";
const REGION = "us-central1";
const MANAGER_PHONE = "7700000209";
const MANAGER_PASSWORD = "Staging209Hilla!";
const CUSTOMER_A = "7700002151";
const CUSTOMER_B = "7700002152";
const CUSTOMER_PASSWORD = "Staging215Test!";

if (PROJECT === PRODUCTION) throw new Error("refusing production project");

const results = [];
function record(name, ok, detail) {
  results.push({ name, ok: Boolean(ok), detail: String(detail || "") });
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

async function ensureCustomer(phone) {
  try {
    return await signIn(phone, CUSTOMER_PASSWORD);
  } catch (_) {
    const signup = await fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${API_KEY}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: `964${phone}@hello-tiktok.app`,
          password: CUSTOMER_PASSWORD,
          returnSecureToken: true,
        }),
      },
    );
    const json = await signup.json();
    if (!json.idToken) throw new Error(`customer create failed for ${phone}`);
    await firestore("PATCH", `users/${json.localId}`, {
      fields: encode({
        phone,
        role: "customer",
        name: "Staging campaign customer",
        completedRidesCount: 0,
        isBlocked: false,
        environment: "staging-209",
        appBuild: 222,
      }).mapValue.fields,
    });
    return { token: json.idToken, uid: json.localId };
  }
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
  if (Array.isArray(value)) return { arrayValue: { values: value.map(encode) } };
  const fields = {};
  for (const [key, nested] of Object.entries(value)) fields[key] = encode(nested);
  return { mapValue: { fields } };
}

function decode(fields) {
  if (!fields) return {};
  const out = {};
  for (const [key, item] of Object.entries(fields)) {
    if (item.stringValue != null) out[key] = item.stringValue;
    else if (item.integerValue != null) out[key] = Number(item.integerValue);
    else if (item.doubleValue != null) out[key] = Number(item.doubleValue);
    else if (item.booleanValue != null) out[key] = item.booleanValue;
    else if (item.timestampValue != null) out[key] = item.timestampValue;
    else if (item.arrayValue) {
      out[key] = (item.arrayValue.values || []).map((entry) => decode({ v: entry }).v);
    } else if (item.mapValue) out[key] = decode(item.mapValue.fields);
  }
  return out;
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
  if (json.error) {
    const error = new Error(json.error.message || name);
    error.status = json.error.status;
    throw error;
  }
  return json.result || {};
}

function haversineKm(aLat, aLng, bLat, bLng) {
  const toRad = (value) => (value * Math.PI) / 180;
  const dLat = toRad(bLat - aLat);
  const dLng = toRad(bLng - aLng);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(aLat)) * Math.cos(toRad(bLat)) * Math.sin(dLng / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
}

async function readDoc(docPath) {
  const snap = await firestore("GET", docPath);
  return snap && snap.fields ? decode(snap.fields) : null;
}

async function resolveAreaId(lat, lng) {
  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents/serviceSubDistricts`,
    { headers: { Authorization: `Bearer ${loadAccessToken()}` } },
  );
  const json = await response.json();
  for (const doc of json.documents || []) {
    const data = decode(doc.fields);
    if (data.status !== "active") continue;
    const radius = Number(data.searchRadiusKm) || 18;
    if (haversineKm(lat, lng, Number(data.latitude), Number(data.longitude)) <= radius + 2) {
      return doc.name.split("/").pop();
    }
  }
  return "";
}

async function localFare() {
  const pickup = { lat: 32.3964, lng: 44.6536 };
  const destination = { lat: 32.3972, lng: 44.6544 };
  const straight = haversineKm(pickup.lat, pickup.lng, destination.lat, destination.lng);
  const distanceKm = Math.max(straight * 1.3, 0.4);
  const destinationAreaId = await resolveAreaId(destination.lat, destination.lng);
  const pricingDoc = destinationAreaId && destinationAreaId !== "madhatiyah"
    ? ((await readDoc(`config/cross_area_pricing_madhatiyah_to_${destinationAreaId}`)) ||
      (await readDoc("config/cross_area_pricing_madhatiyah")) ||
      (await readDoc("config/pricing")))
    : ((await readDoc("config/pricing_hashimiya_madhatiyah")) ||
      (await readDoc("config/pricing_hashimiya")) ||
      (await readDoc("config/pricing")));
  const quoteKm = quoteDistanceKm({
    clientKm: distanceKm,
    straightKm: straight,
    maxTripKm: Number(pricingDoc.maxDistanceKm) || 10,
  });
  const quote = quoteFareFromDistanceKm(quoteKm, pricingDoc);
  if (!quote.ok) throw new Error(`fare quote failed ${quote.reason}`);
  return {
    pickup,
    destination,
    distanceKm: quoteKm,
    fareIqd: quote.fareIqd,
    destinationAreaId: destinationAreaId || "madhatiyah",
  };
}

function bookingPayload(route, build, platform, extra) {
  const now = Date.now();
  return {
    pickupLabel: "Madhatiyah staging pickup",
    destinationLabel: "Madhatiyah staging dropoff",
    pickupLat: route.pickup.lat,
    pickupLng: route.pickup.lng,
    destinationLat: route.destination.lat,
    destinationLng: route.destination.lng,
    districtId: "hashimiya",
    subDistrictId: "madhatiyah",
    fareAmountIqd: route.fareIqd,
    distanceKm: route.distanceKm,
    customerLat: route.pickup.lat,
    customerLng: route.pickup.lng,
    customerAccuracyM: 12,
    customerLocationAt: now,
    appBuild: build,
    appPlatform: platform,
    ...extra,
  };
}

async function cancelOpenRide(customer, rideId) {
  if (!rideId) return;
  try {
    await callFunction("cancelRide", customer.token, {
      rideId,
      cancelledBy: "customer",
    });
  } catch (_) {}
}

async function wait(ms) {
  await new Promise((resolve) => setTimeout(resolve, ms));
}

function campaignConfig(overrides) {
  const now = Date.now();
  return {
    name: "staging-config-check",
    descriptionAr: "staging",
    discountType: "fixed",
    maxDiscountIqd: 1000,
    minEligibleFareIqd: 0,
    maxEligibleFareIqd: 0,
    rideLimit: 3,
    maxRidesPerCustomer: 1,
    budgetIqd: 3000,
    requiredCompletedPaidRides: 0,
    qualificationPeriodDays: 0,
    allAreas: true,
    areaIds: [],
    scope: "both",
    audience: "all",
    status: "draft",
    notifyCustomers: false,
    allowStacking: false,
    startAtMs: now - 60 * 1000,
    endAtMs: now + 2 * 60 * 60 * 1000,
    ...overrides,
  };
}

async function ensureStagingParents() {
  const parents = [
    ["serviceCountries/iq", { status: "active", nameEn: "Iraq", nameAr: "العراق", environment: "staging-209" }],
    ["serviceProvinces/babil", { status: "active", countryId: "iq", nameEn: "Babil", nameAr: "بابل", environment: "staging-209" }],
  ];
  for (const [docPath, data] of parents) {
    const existing = await readDoc(docPath);
    if (existing && existing.status === "active") continue;
    await firestore("PATCH", docPath, { fields: encode(data).mapValue.fields });
  }
}

async function main() {
  const created = [];
  const rides = [];
  await ensureStagingParents();
  const manager = await signIn(MANAGER_PHONE, MANAGER_PASSWORD);
  const customerA = await ensureCustomer(CUSTOMER_A);
  const customerB = await ensureCustomer(CUSTOMER_B);
  const route = await localFare();
  record("local_fare", route.fareIqd > 0, `fare=${route.fareIqd}`);

  const masterBefore = await readDoc("config/promotionalCampaigns");
  record(
    "staging_master_starts_readable",
    true,
    `enabled=${masterBefore && masterBefore.enabled === true}`,
  );

  try {
    await callFunction("setPromotionalCampaignsEnabled", manager.token, { enabled: false });
    const previewOff = await callFunction("previewPromotionalCampaign", customerA.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      otherDiscount: false,
      appBuild: 222,
      appPlatform: "android",
    });
    record("master_off_blocks_preview", previewOff.applied !== true, JSON.stringify(previewOff));

    const createdCampaign = await callFunction(
      "savePromotionalCampaign",
      manager.token,
      campaignConfig({ name: "staging-redeem-222" }),
    );
    created.push(createdCampaign.id);
    const draft = await readDoc(`promotionalCampaigns/${createdCampaign.id}`);
    record(
      "create_stays_draft_without_hardcoded_activation",
      draft && draft.status === "draft" && Number(draft.reservedRides || 0) === 0,
      `status=${draft && draft.status}`,
    );

    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: createdCampaign.id,
      status: "scheduled",
    });
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: createdCampaign.id,
      status: "active",
    });
    await callFunction("setPromotionalCampaignsEnabled", manager.token, { enabled: true });

    const preview222 = await callFunction("previewPromotionalCampaign", customerA.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      otherDiscount: false,
      appBuild: 222,
      appPlatform: "android",
    });
    const expectedDiscount = discountForFare(route.fareIqd, {
      maxDiscountIqd: 1000,
      discountType: "fixed",
    });
    record(
      "android_222_preview",
      preview222.applied === true && preview222.discountIqd === expectedDiscount,
      `applied=${preview222.applied} discount=${preview222.discountIqd}`,
    );

    const preview221 = await callFunction("previewPromotionalCampaign", customerB.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      otherDiscount: false,
      appBuild: 221,
      appPlatform: "ios",
    });
    record(
      "ios_221_preview",
      preview221.applied === true && preview221.discountIqd === expectedDiscount,
      `applied=${preview221.applied} discount=${preview221.discountIqd}`,
    );

    const preview190 = await callFunction("previewPromotionalCampaign", customerA.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      otherDiscount: false,
      appBuild: 190,
      appPlatform: "android",
    });
    record("old_build_excluded", preview190.applied !== true, JSON.stringify(preview190));

    await wait(16000);
    const booked = await callFunction(
      "createRide",
      customerA.token,
      bookingPayload(route, 222, "android", {
        originalFareIqd: route.fareIqd,
        fareAmountIqd: customerPays(route.fareIqd, expectedDiscount),
        campaignId: preview222.campaignId,
        campaignDiscountIqd: preview222.discountIqd,
      }),
    );
    const rideId = booked.rideId || booked.id;
    rides.push({ customer: customerA, rideId });
    const ride = rideId ? await readDoc(`rides/${rideId}`) : null;
    record(
      "android_222_redemption",
      Boolean(ride && ride.campaignId === createdCampaign.id && Number(ride.campaignDiscountIqd) === expectedDiscount),
      `ride=${rideId || "none"} discount=${ride && ride.campaignDiscountIqd} pays=${ride && ride.fareAmountIqd}`,
    );

    const afterReserve = await readDoc(`promotionalCampaigns/${createdCampaign.id}`);
    record(
      "reservation_counters",
      Number(afterReserve.reservedRides) === 1 &&
        Number(afterReserve.reservedBudgetIqd) === expectedDiscount,
      `reservedRides=${afterReserve.reservedRides} reservedBudget=${afterReserve.reservedBudgetIqd}`,
    );

    await callFunction("savePromotionalCampaign", manager.token, {
      id: createdCampaign.id,
      ...campaignConfig({
        name: "staging-redeem-222-edited",
        rideLimit: 3,
        budgetIqd: 3000,
        maxDiscountIqd: 1000,
      }),
    });
    const afterEdit = await readDoc(`promotionalCampaigns/${createdCampaign.id}`);
    const rideAfterEdit = await readDoc(`rides/${rideId}`);
    record(
      "edit_keeps_usage_and_reservation",
      Number(afterEdit.reservedRides) === 1 &&
        afterEdit.status === "active" &&
        rideAfterEdit.campaignSettlement === "reserved",
      `reserved=${afterEdit.reservedRides} status=${afterEdit.status} settlement=${rideAfterEdit.campaignSettlement}`,
    );

    await cancelOpenRide(customerA, rideId);
    await wait(1000);
    const afterCancel = await readDoc(`promotionalCampaigns/${createdCampaign.id}`);
    const releasedRide = await readDoc(`rides/${rideId}`);
    record(
      "cancellation_releases_hold",
      Number(afterCancel.reservedRides) === 0 &&
        releasedRide.campaignSettlement === "released",
      `reserved=${afterCancel.reservedRides} settlement=${releasedRide.campaignSettlement}`,
    );

    await wait(16000);
    const booked221 = await callFunction(
      "createRide",
      customerB.token,
      bookingPayload(route, 221, "ios", {
        originalFareIqd: route.fareIqd,
        fareAmountIqd: customerPays(route.fareIqd, expectedDiscount),
        campaignId: preview221.campaignId,
        campaignDiscountIqd: preview221.discountIqd,
      }),
    );
    const ride221 = booked221.rideId || booked221.id;
    rides.push({ customer: customerB, rideId: ride221 });
    const ride221Doc = ride221 ? await readDoc(`rides/${ride221}`) : null;
    record(
      "ios_221_redemption",
      Boolean(ride221Doc && ride221Doc.campaignId === createdCampaign.id),
      `ride=${ride221 || "none"} discount=${ride221Doc && ride221Doc.campaignDiscountIqd}`,
    );
    await cancelOpenRide(customerB, ride221);

    const fareGate = await callFunction(
      "savePromotionalCampaign",
      manager.token,
      campaignConfig({
        name: "staging-fare-gate",
        maxEligibleFareIqd: Math.max(1, route.fareIqd - 1),
        maxDiscountIqd: 500,
        rideLimit: 2,
        budgetIqd: 1000,
      }),
    );
    created.push(fareGate.id);
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: fareGate.id,
      status: "active",
    });
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: createdCampaign.id,
      status: "paused",
    });
    const farePreview = await callFunction("previewPromotionalCampaign", customerA.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      appBuild: 222,
      appPlatform: "android",
    });
    record(
      "max_eligible_fare_blocks",
      farePreview.applied !== true,
      JSON.stringify(farePreview),
    );

    const paidGate = await callFunction(
      "savePromotionalCampaign",
      manager.token,
      campaignConfig({
        name: "staging-paid-rides",
        requiredCompletedPaidRides: 2,
        qualificationPeriodDays: 7,
        maxDiscountIqd: 500,
        rideLimit: 2,
        budgetIqd: 1000,
      }),
    );
    created.push(paidGate.id);
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: fareGate.id,
      status: "paused",
    });
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: paidGate.id,
      status: "active",
    });
    const paidPreview = await callFunction("previewPromotionalCampaign", customerA.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      appBuild: 221,
      appPlatform: "ios",
    });
    record(
      "required_paid_rides_block",
      paidPreview.applied !== true,
      JSON.stringify(paidPreview),
    );

    const expired = await callFunction(
      "savePromotionalCampaign",
      manager.token,
      campaignConfig({
        name: "staging-expired",
        startAtMs: Date.now() - 3 * 60 * 60 * 1000,
        endAtMs: Date.now() - 60 * 1000,
        maxDiscountIqd: 500,
        rideLimit: 2,
        budgetIqd: 1000,
      }),
    );
    created.push(expired.id);
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: paidGate.id,
      status: "paused",
    });
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: expired.id,
      status: "active",
    });
    const expiredPreview = await callFunction("previewPromotionalCampaign", customerA.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      appBuild: 222,
      appPlatform: "android",
    });
    record("expiration_blocks", expiredPreview.applied !== true, JSON.stringify(expiredPreview));

    const tight = await callFunction(
      "savePromotionalCampaign",
      manager.token,
      campaignConfig({
        name: "staging-budget-one",
        maxDiscountIqd: 500,
        rideLimit: 1,
        budgetIqd: 500,
        maxRidesPerCustomer: 1,
      }),
    );
    created.push(tight.id);
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: expired.id,
      status: "stopped",
    });
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: tight.id,
      status: "active",
    });
    await wait(16000);
    const tightPreviewA = await callFunction("previewPromotionalCampaign", customerA.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      appBuild: 222,
      appPlatform: "android",
    });
    const tightPreviewB = await callFunction("previewPromotionalCampaign", customerB.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      appBuild: 221,
      appPlatform: "ios",
    });
    const concurrent = await Promise.allSettled([
      callFunction(
        "createRide",
        customerA.token,
        bookingPayload(route, 222, "android", {
          originalFareIqd: route.fareIqd,
          fareAmountIqd: customerPays(route.fareIqd, 500),
          campaignId: tight.id,
          campaignDiscountIqd: 500,
        }),
      ),
      callFunction(
        "createRide",
        customerB.token,
        bookingPayload(route, 221, "ios", {
          originalFareIqd: route.fareIqd,
          fareAmountIqd: customerPays(route.fareIqd, 500),
          campaignId: tight.id,
          campaignDiscountIqd: 500,
        }),
      ),
    ]);
    const wins = concurrent.filter((row) => row.status === "fulfilled");
    const losses = concurrent.filter((row) => row.status === "rejected");
    for (const row of wins) {
      const id = row.value.rideId || row.value.id;
      const owner = concurrent[0] === row ? customerA : customerB;
      rides.push({ customer: owner, rideId: id });
    }
    const tightDoc = await readDoc(`promotionalCampaigns/${tight.id}`);
    record(
      "concurrent_booking_respects_budget",
      wins.length === 1 &&
        losses.length === 1 &&
        Number(tightDoc.reservedRides) === 1 &&
        Number(tightDoc.reservedBudgetIqd) === 500,
      `wins=${wins.length} reserved=${tightDoc.reservedRides} budget=${tightDoc.reservedBudgetIqd} previewA=${tightPreviewA.applied} previewB=${tightPreviewB.applied}`,
    );

    const stats = await callFunction("getPromotionalCampaignStats", manager.token, {
      campaignId: tight.id,
    });
    const tightStats = (stats.campaigns || [])[0] || {};
    record(
      "realtime_stats",
      Number(tightStats.reservedRides) === 1 &&
        Number(tightStats.remainingRides) === 0 &&
        Number(tightStats.remainingBudgetIqd) === 0 &&
        Number(tightStats.eligibleCustomers) >= 0,
      JSON.stringify(tightStats),
    );

    const secondArea = await callFunction(
      "savePromotionalCampaign",
      manager.token,
      campaignConfig({
        name: "staging-second-live",
        maxDiscountIqd: 700,
        rideLimit: 2,
        budgetIqd: 1400,
        allowStacking: false,
      }),
    );
    created.push(secondArea.id);
    await callFunction("setPromotionalCampaignStatus", manager.token, {
      id: secondArea.id,
      status: "active",
    });
    const multi = await callFunction("previewPromotionalCampaign", customerA.token, {
      originalFareIqd: route.fareIqd,
      pickupAreaId: "madhatiyah",
      destinationAreaId: route.destinationAreaId,
      destinationLat: route.destination.lat,
      destinationLng: route.destination.lng,
      appBuild: 222,
      appPlatform: "android",
    });
    record(
      "simultaneous_campaigns_pick_best_discount",
      multi.applied === true && multi.campaignId === secondArea.id && multi.discountIqd === 700,
      `campaign=${multi.campaignId} discount=${multi.discountIqd}`,
    );
  } catch (error) {
    record("staging_run", false, error.message || String(error));
  } finally {
    for (const ride of rides) {
      await cancelOpenRide(ride.customer, ride.rideId);
    }
    for (const id of created) {
      try {
        await callFunction("setPromotionalCampaignStatus", manager.token, {
          id,
          status: "stopped",
        });
      } catch (_) {}
    }
    try {
      await callFunction("setPromotionalCampaignsEnabled", manager.token, { enabled: false });
    } catch (_) {}
    const masterAfter = await readDoc("config/promotionalCampaigns");
    record(
      "staging_master_left_off",
      !(masterAfter && masterAfter.enabled === true),
      `enabled=${masterAfter && masterAfter.enabled === true}`,
    );
    const production = await fetch(
      `https://firestore.googleapis.com/v1/projects/${PRODUCTION}/databases/(default)/documents/config/promotionalCampaigns`,
      { headers: { Authorization: `Bearer ${loadAccessToken()}` } },
    );
    const productionJson = await production.json();
    const productionEnabled =
      productionJson.fields &&
      productionJson.fields.enabled &&
      productionJson.fields.enabled.booleanValue === true;
    record(
      "production_master_untouched_off",
      production.status === 404 || productionEnabled !== true,
      `http=${production.status} enabled=${productionEnabled === true}`,
    );
  }

  const failed = results.filter((row) => !row.ok);
  const report = {
    project: PROJECT,
    at: new Date().toISOString(),
    passed: results.length - failed.length,
    failed: failed.length,
    results,
  };
  const out = path.join(__dirname, "..", "tmp", "promotional-campaign-staging-report.json");
  fs.mkdirSync(path.dirname(out), { recursive: true });
  fs.writeFileSync(out, JSON.stringify(report, null, 2));
  console.log(`report ${out}`);
  if (failed.length) process.exit(1);
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});
