const assert = require("assert");
const { readOptionalDriverPhoto } = require("../driver_photo");

function decode(raw) {
  return { raw: String(raw) };
}

assert.strictEqual(readOptionalDriverPhoto("", decode), null);
assert.strictEqual(readOptionalDriverPhoto(null, decode), null);
assert.strictEqual(readOptionalDriverPhoto("   ", decode), null);
assert.deepStrictEqual(readOptionalDriverPhoto("abc", decode), { raw: "abc" });
console.log("driver_photo_optional.test.js ok");
