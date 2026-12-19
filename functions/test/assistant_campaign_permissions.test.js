/**
 * Build 204 verification: assistant create policy + campaign permission matrix.
 * No production Auth/Firestore writes.
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const indexSrc = fs.readFileSync(
  path.join(__dirname, "../index.js"),
  "utf8",
);

test("createAssistant remains managers-only in source", () => {
  assert.match(
    indexSrc,
    /exports\.createAssistant[\s\S]*?role !== "manager"/,
  );
});

test("assistant allow-list includes notifications and appSettings", () => {
  assert.match(indexSrc, /"notifications"/);
  assert.match(indexSrc, /"appSettings"/);
  assert.match(indexSrc, /"reports"/);
  // manageAssistants must not be grantable via allow-list for assistants.
  const allowBlock = indexSrc.slice(
    indexSrc.indexOf("allowedAssistantPermissions"),
    indexSrc.indexOf("function normalizePhone"),
  );
  assert.doesNotMatch(allowBlock, /"manageAssistants"/);
});

test("repo firestore rules keep campaign counters off the client", () => {
  const rules = fs.readFileSync(
    path.join(__dirname, "../../firestore.rules"),
    "utf8",
  );
  const block = rules.slice(
    rules.indexOf("match /promotionalCampaigns/{campaignId}"),
    rules.indexOf("match /promotionalReservations"),
  );
  assert.match(block, /allow create, update: if false;/);
  assert.match(indexSrc, /savePromotionalCampaign/);
  assert.match(indexSrc, /assertAdminPermissionAny\(context, \["pricing", "appSettings", "overview"\]\)/);
  assert.doesNotMatch(block, /hasPermission\('promoCodes'\)/);
  assert.doesNotMatch(block, /hasPermission\('rewards'\)/);
});

test("campaign client page explains permission-denied without weakening rules", () => {
  const page = fs.readFileSync(
    path.join(
      __dirname,
      "../../lib/features/admin/widgets/admin_campaigns_page.dart",
    ),
    "utf8",
  );
  assert.match(page, /permission-denied/);
  assert.match(page, /لم يتم تخفيف القواعد/);
});
