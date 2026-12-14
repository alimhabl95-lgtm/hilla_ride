const crypto = require("crypto");
const { assertAdminCustomerPassword } = require("./admin_customer_password");

/** National mobile digits after +964 (7xxxxxxxxx). */
function nationalDigitsFromNormalizedPhone(normalizedPhone) {
  return String(normalizedPhone || "")
    .replace(/\D/g, "")
    .replace(/^964/, "");
}

function assertIraqiMobileNormalized(normalizedPhone) {
  const national = nationalDigitsFromNormalizedPhone(normalizedPhone);
  if (!/^7\d{9}$/.test(national)) {
    const err = new Error("Enter a valid Iraqi mobile number.");
    err.code = "invalid-argument";
    throw err;
  }
  return national;
}

function syntheticAuthEmailFromPhone(normalizedPhone) {
  const digits = String(normalizedPhone || "").replace(/\D/g, "");
  if (!digits) {
    return "";
  }
  return `${digits}@hello-tiktok.app`;
}

/** True when a lookup result belongs to a different Firebase uid. */
function phoneConflictForUid(existingUid, targetUid) {
  if (!existingUid) {
    return false;
  }
  return String(existingUid).trim() !== String(targetUid).trim();
}

function classifyAccountRole({ userData, driverDocExists }) {
  const role = String((userData && userData.role) || "");
  if (role === "manager" || role === "assistant") {
    return "admin";
  }
  if (role === "customer") {
    return "customer";
  }
  if (role === "driver" || driverDocExists) {
    return "driver";
  }
  return "";
}

function isDriverTarget({ userData, driverDocExists }) {
  const role = classifyAccountRole({ userData, driverDocExists });
  return role === "driver";
}

function generateTemporaryAdminPassword() {
  const letters = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz";
  const digits = "23456789";
  let value = "";
  for (let i = 0; i < 8; i += 1) {
    value += letters[crypto.randomInt(letters.length)];
  }
  for (let i = 0; i < 4; i += 1) {
    value += digits[crypto.randomInt(digits.length)];
  }
  const chars = value.split("");
  for (let i = chars.length - 1; i > 0; i -= 1) {
    const j = crypto.randomInt(i + 1);
    const tmp = chars[i];
    chars[i] = chars[j];
    chars[j] = tmp;
  }
  return chars.join("");
}

function resolveAdminPasswordReset(payload) {
  const data = payload && typeof payload === "object" ? payload : {};
  if (data.generateTemporaryPassword === true) {
    const password = generateTemporaryAdminPassword();
    return {
      password,
      mustChangePassword: true,
      wasGenerated: true,
    };
  }

  const password = assertAdminCustomerPassword(data.newPassword);
  const confirmPassword = String(data.confirmPassword || "");
  if (confirmPassword !== password) {
    const err = new Error("Password confirmation does not match.");
    err.code = "invalid-argument";
    throw err;
  }

  return {
    password,
    mustChangePassword: data.mustChangePassword === true,
    wasGenerated: false,
  };
}

module.exports = {
  nationalDigitsFromNormalizedPhone,
  assertIraqiMobileNormalized,
  syntheticAuthEmailFromPhone,
  phoneConflictForUid,
  classifyAccountRole,
  isDriverTarget,
  generateTemporaryAdminPassword,
  resolveAdminPasswordReset,
};