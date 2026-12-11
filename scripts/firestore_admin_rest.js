const fs = require("fs");
const https = require("https");
const { clientId, clientSecret } = require("C:/Users/Bi/AppData/Roaming/npm/node_modules/firebase-tools/lib/api");

const PROJECT = "hello-tiktok-57dc5";
const BASE = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;

function request(url, { method = "GET", token, body } = {}) {
  return new Promise((resolve, reject) => {
    const payload = body ? JSON.stringify(body) : null;
    const req = https.request(url, {
      method,
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
        ...(payload ? { "Content-Length": Buffer.byteLength(payload) } : {}),
      },
    }, (res) => {
      const chunks = [];
      res.on("data", (chunk) => chunks.push(chunk));
      res.on("end", () => {
        const text = Buffer.concat(chunks).toString("utf8");
        let json = null;
        try { json = text ? JSON.parse(text) : null; } catch (_) { json = { raw: text }; }
        if (res.statusCode >= 200 && res.statusCode < 300) resolve(json);
        else reject(new Error(`${method} ${url} -> ${res.statusCode} ${text.slice(0, 400)}`));
      });
    });
    req.on("error", reject);
    if (payload) req.write(payload);
    req.end();
  });
}

async function accessToken() {
  const config = JSON.parse(fs.readFileSync(
    `${process.env.USERPROFILE}/.config/configstore/firebase-tools.json`,
    "utf8",
  ));
  const refresh = config.tokens && config.tokens.refresh_token;
  if (!refresh) throw new Error("Firebase CLI is not logged in.");
  const body = new URLSearchParams({
    client_id: clientId(),
    client_secret: clientSecret(),
    refresh_token: refresh,
    grant_type: "refresh_token",
  }).toString();
  const json = await new Promise((resolve, reject) => {
    const req = https.request("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: {
        "Content-Type": "application/x-www-form-urlencoded",
        "Content-Length": Buffer.byteLength(body),
      },
    }, (res) => {
      const chunks = [];
      res.on("data", (chunk) => chunks.push(chunk));
      res.on("end", () => {
        const text = Buffer.concat(chunks).toString("utf8");
        if (res.statusCode >= 200 && res.statusCode < 300) resolve(JSON.parse(text));
        else reject(new Error(`token refresh failed ${res.statusCode}`));
      });
    });
    req.on("error", reject);
    req.write(body);
    req.end();
  });
  if (!json.access_token) throw new Error("No access token.");
  return json.access_token;
}

function decodeValue(value) {
  if (!value || typeof value !== "object") return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return Number(value.doubleValue);
  if ("booleanValue" in value) return value.booleanValue === true;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("arrayValue" in value) return (value.arrayValue.values || []).map(decodeValue);
  if ("mapValue" in value) return decodeFields(value.mapValue.fields || {});
  return null;
}

function decodeFields(fields) {
  const out = {};
  for (const [key, value] of Object.entries(fields || {})) out[key] = decodeValue(value);
  return out;
}

function encodeValue(value) {
  if (value === null || value === undefined) return { nullValue: null };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (typeof value === "number") {
    return Number.isInteger(value)
      ? { integerValue: String(value) }
      : { doubleValue: value };
  }
  if (Array.isArray(value)) return { arrayValue: { values: value.map(encodeValue) } };
  if (typeof value === "object") {
    return { mapValue: { fields: encodeFields(value) } };
  }
  return { stringValue: String(value) };
}

function encodeFields(data) {
  const fields = {};
  for (const [key, value] of Object.entries(data)) fields[key] = encodeValue(value);
  return fields;
}

function docId(name) {
  return String(name || "").split("/").pop();
}

async function listCollection(token, collection) {
  const docs = [];
  let pageToken = "";
  do {
    const url = `${BASE}/${collection}?pageSize=300${pageToken ? `&pageToken=${pageToken}` : ""}`;
    const page = await request(url, { token });
    for (const doc of page.documents || []) {
      docs.push({ id: docId(doc.name), data: decodeFields(doc.fields) });
    }
    pageToken = page.nextPageToken || "";
  } while (pageToken);
  return docs;
}

async function commit(token, writes) {
  for (let index = 0; index < writes.length; index += 400) {
    const slice = writes.slice(index, index + 400);
    await request(`${BASE}:commit`, {
      method: "POST",
      token,
      body: { writes: slice },
    });
  }
}

function updateWrite(collection, id, data) {
  const fields = encodeFields(data);
  return {
    update: {
      name: `projects/${PROJECT}/databases/(default)/documents/${collection}/${id}`,
      fields,
    },
    updateMask: { fieldPaths: Object.keys(data) },
  };
}

module.exports = {
  PROJECT,
  accessToken,
  listCollection,
  commit,
  updateWrite,
  encodeFields,
};
