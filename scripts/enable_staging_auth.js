"use strict";

/**
 * Isolated staging Auth bootstrap for hilla-ride-stg-209.
 * Never targets production. Links the existing production billing account to
 * staging only so Firebase Authentication can start (Spark cannot initialize
 * Identity Toolkit). Does not deploy functions or change production.
 */

const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";
const PRODUCTION = "hello-tiktok-57dc5";
const PROJECT_NUMBER = "654285435204";
const API_KEY = "AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os";
const BILLING_ACCOUNT = "billingAccounts/013C33-7FC2B7-3B7FB1";
const MANAGER_EMAIL = "9647700000209@hello-tiktok.app";
const MANAGER_PASSWORD = "Staging209Hilla!";

if (PROJECT === PRODUCTION) {
  throw new Error("refusing production project");
}

function token() {
  const file = path.join(os.homedir(), ".config", "configstore", "firebase-tools.json");
  const raw = JSON.parse(fs.readFileSync(file, "utf8"));
  const access = raw.tokens && raw.tokens.access_token;
  if (!access) throw new Error("firebase access token missing");
  return access;
}

async function call(method, url, body, project = PROJECT) {
  const response = await fetch(url, {
    method,
    headers: {
      Authorization: `Bearer ${token()}`,
      "Content-Type": "application/json",
      "X-Goog-User-Project": project,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch (_) {
    json = { raw: text.slice(0, 400) };
  }
  return { status: response.status, json, text };
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function main() {
  const billing = await call(
    "PUT",
    `https://cloudbilling.googleapis.com/v1/projects/${PROJECT}/billingInfo`,
    { billingAccountName: BILLING_ACCOUNT },
    PRODUCTION,
  );
  console.log("billing", billing.status, billing.json && billing.json.billingEnabled);

  for (let i = 0; i < 12; i += 1) {
    const init = await call(
      "POST",
      `https://identitytoolkit.googleapis.com/v2/projects/${PROJECT_NUMBER}/identityPlatform:initializeAuth`,
      {},
    );
    console.log("initializeAuth", init.status, init.json && init.json.error
      ? init.json.error.message
      : "ok");
    if (init.status < 300 || (init.json && init.json.error &&
        String(init.json.error.message).includes("ALREADY"))) {
      break;
    }
    await sleep(5000);
  }

  const email = await call(
    "PATCH",
    `https://identitytoolkit.googleapis.com/admin/v2/projects/${PROJECT}/config?updateMask=signIn.email`,
    { signIn: { email: { enabled: true, passwordRequired: true } } },
  );
  console.log("emailPassword", email.status, email.json && email.json.error
    ? email.json.error.message
    : "ok");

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
  const created = await signup.json();
  if (created.localId) {
    console.log("manager uid", created.localId);
  } else {
    console.log("manager", created.error && created.error.message);
  }
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});
