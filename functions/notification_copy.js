/**
 * Visible ride-push copy.
 * Driver offers and accept pushes stay Arabic for existing app behaviour.
 * No-driver expiry uses the customer's saved appLocale when present.
 */
function normalizeAppLocale(value) {
  const code = String(value || "").trim().toLowerCase();
  if (code.startsWith("en")) return "en";
  return "ar";
}

function ridePushCopy(locale, kind) {
  if (kind === "customer_no_driver") {
    if (normalizeAppLocale(locale) === "en") {
      return {
        title: "No driver available",
        body: "No drivers are available right now. Please try again later.",
      };
    }
    return {
      title: "لا يوجد سائق",
      body: "لا يوجد سائق متاح حالياً، يرجى المحاولة مرة أخرى.",
    };
  }
  if (kind === "customer_searching_again") {
    if (normalizeAppLocale(locale) === "en") {
      return {
        title: "Looking for another driver",
        body: "The driver cancelled. We are searching for another driver.",
      };
    }
    return {
      title: "نبحث عن سائق آخر",
      body: "ألغى السائق قبل بدء الرحلة. نبحث لك عن سائق آخر الآن.",
    };
  }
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

function chatPushCopy(locale, senderName, preview, isVoice) {
  const english = normalizeAppLocale(locale) === "en";
  const name = String(senderName || "").trim();
  const title = name || (english ? "New message" : "رسالة جديدة");
  if (isVoice) {
    return {
      title,
      body: english ? "Voice message" : "رسالة صوتية",
    };
  }
  const text = String(preview || "").trim().slice(0, 140);
  return {
    title,
    body: text || (english ? "New chat message" : "رسالة جديدة في المحادثة"),
  };
}

module.exports = { normalizeAppLocale, ridePushCopy, chatPushCopy };
