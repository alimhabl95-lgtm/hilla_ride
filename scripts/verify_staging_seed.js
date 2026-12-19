"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const STAGING = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";

function token() {
  const file = path.join(os.homedir(), ".config", "configstore", "firebase-tools.json");
  return JSON.parse(fs.readFileSync(file, "utf8")).tokens.access_token;
}

async function getDoc(project, docPath) {
  const url =
    `https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents/${docPath}`;
  const response = await fetch(url, {
    headers: { Authorization: `Bearer ${token()}` },
  });
  const json = await response.json();
  return { status: response.status, json };
}

function firstFare(json) {
  const brackets = json.fields && json.fields.brackets;
  const first =
    brackets &&
    brackets.arrayValue &&
    brackets.arrayValue.values &&
    brackets.arrayValue.values[0];
  const fare =
    first &&
    first.mapValue &&
    first.mapValue.fields &&
    (first.mapValue.fields.priceIqd || first.mapValue.fields.fareIqd);
  return fare && (fare.integerValue || fare.doubleValue);
}

async function main() {
  const pairs = [
    "config/cross_area_pricing_shumali_to_madhatiyah",
    "config/cross_area_pricing_madhatiyah_to_shumali",
    "config/cross_area_pricing_madhatiyah_to_hashimiya_center",
    "config/cross_area_pricing_hashimiya_center_to_madhatiyah",
    "config/cross_area_pricing_madhatiyah_to_qasim",
    "config/cross_area_pricing_qasim_to_madhatiyah",
    "config/cross_area_pricing_hashimiya_center_to_qasim",
    "config/cross_area_pricing_qasim_to_hashimiya_center",
  ];
  console.log("STAGING");
  for (const doc of pairs) {
    const result = await getDoc(STAGING, doc);
    console.log(result.status, doc, firstFare(result.json) || "");
  }
  const campaigns = await getDoc(STAGING, "config/promotionalCampaigns");
  const app = await getDoc(STAGING, "config/app");
  console.log(
    "campaigns",
    campaigns.status,
    campaigns.json.fields && campaigns.json.fields.enabled && campaigns.json.fields.enabled.booleanValue,
  );
  const androidMode =
    app.json.fields &&
    app.json.fields.androidUpdateMode &&
    app.json.fields.androidUpdateMode.stringValue;
  const androidConfirmed =
    app.json.fields &&
    app.json.fields.androidStoreConfirmed &&
    app.json.fields.androidStoreConfirmed.booleanValue;
  console.log("app androidUpdateMode", app.status, androidMode, "storeConfirmed", androidConfirmed);

  console.log("PRODUCTION (read-only isolation check)");
  for (const doc of pairs.slice(0, 2)) {
    const result = await getDoc(PRODUCTION, doc);
    console.log(result.status, doc, firstFare(result.json) || (result.json.error && result.json.error.message));
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
