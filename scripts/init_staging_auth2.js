"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const PROJECT = "hilla-ride-stg-209";
const NUM = "654285435204";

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
  console.log(method, url.replace("https://", "").slice(0, 110), response.status, text.slice(0, 350));
}

async function main() {
  const urls = [
    ["POST", `https://identitytoolkit.googleapis.com/v2/projects/${PROJECT}/identityPlatform:initializeAuth`, {}],
    ["POST", `https://identitytoolkit.googleapis.com/v2/projects/${NUM}/identityPlatform:initializeAuth`, {}],
    ["POST", `https://identitytoolkit.googleapis.com/admin/v2/projects/${NUM}/identityPlatform:initializeAuth`, {}],
    ["GET", `https://firebase.googleapis.com/v1beta1/projects/${PROJECT}/adminSdkConfig`, null],
    ["GET", `https://identitytoolkit.googleapis.com/v1/projects/${PROJECT}/config`, null],
    ["POST", `https://identitytoolkit.googleapis.com/v2/projects/${NUM}/config`, { signIn: { email: { enabled: true, passwordRequired: true } } }],
  ];
  for (const [method, url, body] of urls) {
    await call(method, url, body);
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
