/**
 * Visible ride-push copy. Ride notifications are always Arabic.
 */
function normalizeAppLocale(value) {
  const code = String(value || "").trim().toLowerCase();
  if (code.startsWith("en")) return "en";
  return "ar";
}

function ridePushCopy(_locale, kind) {
  if (kind === "driver_offer" || kind === "driver_offer_covered") {
    const covered = kind === "driver_offer_covered";
    return {
      title: "طلب مشوار جديد",
      body: covered
        ? "مشوار مجاني للزبون وتتحمله Hello Tuk-Tuk. اضغط لعرض التفاصيل."
        : "لديك طلب مشوار جديد، اضغط لعرض التفاصيل.",
    };
  }
  return {
    title: "تم قبول مشوارك",
    body: "تم قبول طلبك من قبل السائق، السائق في طريقه إليك.",
  };
}

module.exports = { normalizeAppLocale, ridePushCopy };
