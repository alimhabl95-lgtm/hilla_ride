"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";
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

async function request(method, url, body) {
  const response = await fetch(url, {
    method,
    headers: {
      Authorization: `Bearer ${loadAccessToken()}`,
      "Content-Type": "application/json",
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch (_) {
    json = { raw: text.slice(0, 400) };
  }
  return { status: response.status, json };
}

async function enable(service) {
  const url =
    `https://serviceusage.googleapis.com/v1/projects/${PROJECT}/services/${service}:enable`;
  const result = await request("POST", url, {});
  console.log(service, result.status, result.json && result.json.error
    ? result.json.error.message
    : (result.json && result.json.name) || "ok");
}

async function main() {
  const services = [
    "firestore.googleapis.com",
    "firebaserules.googleapis.com",
    "identitytoolkit.googleapis.com",
    "firebase.googleapis.com",
    "cloudfunctions.googleapis.com",
    "cloudbuild.googleapis.com",
    "artifactregistry.googleapis.com",
    "storage.googleapis.com",
    "firebasehosting.googleapis.com",
    "cloudresourcemanager.googleapis.com",
  ];
  for (const service of services) {
    await enable(service);
  }
  const created = await request(
    "POST",
    `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases?databaseId=(default)`,
    { locationId: "nam5", type: "FIRESTORE_NATIVE" },
  );
  console.log(
    "firestore create",
    created.status,
    created.json && created.json.error
      ? created.json.error.message
      : created.json && created.json.name,
  );
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
