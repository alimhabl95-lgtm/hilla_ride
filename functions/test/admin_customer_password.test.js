const test = require("node:test");
const assert = require("node:assert/strict");
const {
  assertAdminCustomerPassword,
} = require("../admin_customer_password");

test("rejects short or weak passwords", () => {
  assert.throws(() => assertAdminCustomerPassword("Ab1"), /8/);
  assert.throws(() => assertAdminCustomerPassword("abcdefgh"), /letter/);
  assert.throws(() => assertAdminCustomerPassword("12345678"), /letter/);
});

test("accepts letters plus digits including Arabic letters", () => {
  assert.equal(assertAdminCustomerPassword("Hello123"), "Hello123");
  assert.equal(assertAdminCustomerPassword("كلمةسر12"), "كلمةسر12");
});
