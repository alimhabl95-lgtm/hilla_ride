const test = require("node:test");
const assert = require("node:assert/strict");
const { normalizeAppLocale, ridePushCopy } = require("../notification_copy");

test("defaults to Arabic", () => {
  assert.equal(normalizeAppLocale(undefined), "ar");
  assert.equal(normalizeAppLocale(""), "ar");
  assert.equal(normalizeAppLocale("ar"), "ar");
  assert.equal(normalizeAppLocale("en"), "en");
  assert.equal(normalizeAppLocale("en-US"), "en");
});

test("driver offer copy matches the required Arabic notification", () => {
  const copy = ridePushCopy("ar", "driver_offer");
  assert.equal(copy.title, "طلب مشوار جديد");
  assert.equal(copy.body, "لديك طلب مشوار جديد، اضغط لعرض التفاصيل.");
});

test("customer accept copy matches the required Arabic notification", () => {
  const copy = ridePushCopy(null, "customer_accepted");
  assert.equal(copy.title, "تم قبول مشوارك");
  assert.equal(copy.body, "تم قبول طلبك من قبل السائق، السائق في طريقه إليك.");
});

test("a covered free ride tells the driver Hello Tuk-Tuk pays", () => {
  const copy = ridePushCopy("ar", "driver_offer_covered");
  assert.equal(copy.title, "طلب مشوار جديد");
  assert.match(copy.body, /Hello Tuk-Tuk/);
  const english = ridePushCopy("en", "driver_offer_covered");
  assert.match(english.body, /covered by Hello Tuk-Tuk/);
});

test("english accounts get english ride copy", () => {
  const driver = ridePushCopy("en", "driver_offer");
  const customer = ridePushCopy("en", "customer_accepted");
  assert.match(driver.title, /New ride request/);
  assert.match(driver.body, /Tap to view the details/);
  assert.match(customer.title, /accepted/i);
  assert.match(customer.body, /on the way/i);
});
