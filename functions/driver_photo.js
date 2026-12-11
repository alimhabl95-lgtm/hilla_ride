/** Returns null when the admin form sends no photo. Does not decode an empty value. */
function readOptionalDriverPhoto(raw, decode) {
  const text = String(raw || "").trim();
  if (!text) return null;
  return decode(raw);
}

module.exports = { readOptionalDriverPhoto };
