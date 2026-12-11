const test = require("node:test");
const assert = require("node:assert/strict");
const { normalizeAppLocale, ridePushCopy, chatPushCopy } = require("../notification_copy");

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
  const englishAccount = ridePushCopy("en", "driver_offer_covered");
  assert.equal(englishAccount.title, "طلب مشوار جديد");
  assert.match(englishAccount.body, /Hello Tuk-Tuk/);
});

test("ride notifications stay in Arabic", () => {
  const driver = ridePushCopy("en", "driver_offer");
  const customer = ridePushCopy("en", "customer_accepted");
  assert.equal(driver.title, "طلب مشوار جديد");
  assert.equal(driver.body, "لديك طلب مشوار جديد، اضغط لعرض التفاصيل.");
  assert.equal(customer.title, "تم قبول مشوارك");
  assert.equal(customer.body, "تم قبول طلبك من قبل السائق، السائق في طريقه إليك.");
});

test("chat push uses the sender name and the recipient locale", () => {
  const arabic = chatPushCopy("ar", "علي", "أنا عند الباب", false);
  assert.equal(arabic.title, "علي");
  assert.equal(arabic.body, "أنا عند الباب");
  const voice = chatPushCopy("en", "", "", true);
  assert.equal(voice.title, "New message");
  assert.equal(voice.body, "Voice message");
});
