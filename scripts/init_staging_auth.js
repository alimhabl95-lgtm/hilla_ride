"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";

function token() {
  const file = path.join(os.homedir(), ".config", "configstore", "firebase-tools.json");
  return JSON.parse(fs.readFileSync(file, "utf8")).tokens.access_token;
}

async function call(method, url, body) {
  const response = await fetch(url, {
    method,
    headers: {
      Authorization: `Bearer ${token()}`,
      "Content-Type": "application/json",
      "X-Goog-User-Project": PROJECT,
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  console.log(method, url.replace(/https:\/\/[^/]+/, ""), response.status, text.slice(0, 300));
  return { status: response.status, text };
}

async function main() {
  const urls = [
    ["POST", `https://identitytoolkit.googleapis.com/admin/v2/projects/${PROJECT}:initializeAuth`, {}],
    ["POST", `https://identitytoolkit.googleapis.com/v2/projects/${PROJECT}/config`, { signIn: { email: { enabled: true, passwordRequired: true } } }],
    ["PATCH", `https://identitytoolkit.googleapis.com/admin/v2/projects/${PROJECT}/config?updateMask=signIn.email`, { signIn: { email: { enabled: true, passwordRequired: true } } }],
    ["POST", `https://firebase.googleapis.com/v1beta1/projects/${PROJECT}:addGoogleAnalytics`, null],
    ["GET", `https://firebase.googleapis.com/v1beta1/projects/${PROJECT}`, null],
  ];
  for (const [method, url, body] of urls) {
    await call(method, url, body);
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
