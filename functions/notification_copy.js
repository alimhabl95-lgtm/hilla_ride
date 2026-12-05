/**
 * Visible ride-push copy. Arabic is the app default.
 * English is used only when the account language is English.
 */
function normalizeAppLocale(value) {
  const code = String(value || "").trim().toLowerCase();
  if (code.startsWith("en")) return "en";
  return "ar";
}

function ridePushCopy(locale, kind) {
  const ar = normalizeAppLocale(locale) === "ar";
  if (kind === "driver_offer") {
    return ar
      ? {
          title: "طلب مشوار جديد",
          body: "لديك طلب مشوار جديد، اضغط لعرض التفاصيل.",
        }
      : {
          title: "New ride request",
          body: "You have a new ride request. Tap to view the details.",
        };
  }
  return ar
    ? {
        title: "تم قبول مشوارك",
        body: "تم قبول طلبك من قبل السائق، السائق في طريقه إليك.",
      }
    : {
        title: "Your ride was accepted",
        body: "The driver accepted your request and is on the way to you.",
      };
}

module.exports = { normalizeAppLocale, ridePushCopy };
