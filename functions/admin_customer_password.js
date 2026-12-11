function assertAdminCustomerPassword(password) {
  const value = String(password || "");
  if (value.length < 8 || value.length > 128) {
    const err = new Error("Password must be 8–128 characters.");
    err.code = "invalid-argument";
    throw err;
  }
  if (!/[A-Za-z\u0600-\u06FF]/.test(value) || !/\d/.test(value)) {
    const err = new Error(
      "Password must include at least one letter and one number.",
    );
    err.code = "invalid-argument";
    throw err;
  }
  return value;
}

module.exports = { assertAdminCustomerPassword };
