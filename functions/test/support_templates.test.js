const test = require("node:test");
const assert = require("node:assert/strict");
const { supportTemplateBody, DEFAULT_SUPPORT_TEMPLATES } = require("../support_templates");

test("a custom support template replaces the default and keeps the ride id", () => {
  const body = supportTemplateBody(
    { completed: "مرحباً {name}، الرحلة {rideId} اكتملت." },
    "completed",
    { name: "هدى", rideId: "r1" },
  );
  assert.equal(body, "مرحباً هدى، الرحلة r1 اكتملت.");
});

test("missing templates keep the default no-driver sentence", () => {
  assert.equal(
    supportTemplateBody({}, "no_driver", {}),
    DEFAULT_SUPPORT_TEMPLATES.no_driver,
  );
});
