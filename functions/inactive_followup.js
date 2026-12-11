/**
 * Inactive-customer follow-up decisions.
 * The scheduled job and admin actions both use this so the frequency cap
 * cannot be bypassed. Customer account documents are never written.
 */
const DAY_MS = 24 * 60 * 60 * 1000;
const BAGHDAD_OFFSET_MS = 3 * 60 * 60 * 1000;
const DEFAULT_MESSAGE_AR =
  "مرحباً {name}، مضى وقت منذ آخر طلب لك في Hello Tuk-Tuk. هل واجهت أي مشكلة، أو هناك سبب لعدم استخدام الخدمة؟ يمكنك الرد على هذه الرسالة وسنساعدك.";
const DEFAULT_MESSAGE_EN =
  "Hello {name}, it has been a while since your last Hello Tuk-Tuk request. Did you run into a problem, or is there a reason you have not used the service? Reply to this message and we will help.";
const OPT_OUT_REPLIES = new Set(["إيقاف", "ايقاف", "توقف", "stop", "unsubscribe"]);

function clampInt(value, fallback, min, max) {
  const parsed = Math.trunc(Number(value));
  if (!Number.isFinite(parsed)) return fallback;
  return Math.min(max, Math.max(min, parsed));
}

function toDate(value) {
  if (!value) return null;
  if (value instanceof Date) return Number.isNaN(value.getTime()) ? null : value;
  if (typeof value.toDate === "function") return value.toDate();
  if (typeof value === "number") {
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? null : date;
  }
  if (typeof value === "string") {
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? null : date;
  }
  if (typeof value._seconds === "number") return new Date(value._seconds * 1000);
  return null;
}

function baghdadParts(date) {
  const shifted = new Date(date.getTime() + BAGHDAD_OFFSET_MS);
  const month = String(shifted.getUTCMonth() + 1).padStart(2, "0");
  const day = String(shifted.getUTCDate()).padStart(2, "0");
  return {
    hour: shifted.getUTCHours(),
    minute: shifted.getUTCMinutes(),
    dateKey: `${shifted.getUTCFullYear()}-${month}-${day}`,
  };
}

function normalizeInactiveFollowupConfig(raw = {}) {
  const inactiveDays = clampInt(raw.inactiveDays, 7, 7, 365);
  const frequencyDays = clampInt(raw.frequencyDays, 7, 7, 365);
  const districts = Array.isArray(raw.districtIds)
    ? raw.districtIds.map((id) => String(id || "").trim()).filter(Boolean)
    : String(raw.districtIds || "")
      .split(",")
      .map((id) => id.trim())
      .filter(Boolean);
  return {
    enabled: raw.enabled === true,
    automatic: raw.automatic !== false,
    inactiveDays,
    frequencyDays,
    sendHourBaghdad: clampInt(raw.sendHourBaghdad, 10, 0, 23),
    sendMinuteBaghdad: clampInt(raw.sendMinuteBaghdad, 0, 0, 59),
    messageAr: String(raw.messageAr || DEFAULT_MESSAGE_AR).trim() || DEFAULT_MESSAGE_AR,
    messageEn: String(raw.messageEn || DEFAULT_MESSAGE_EN).trim() || DEFAULT_MESSAGE_EN,
    districtIds: districts,
  };
}

function withinSendWindow(now, config) {
  const parts = baghdadParts(now);
  if (parts.hour !== config.sendHourBaghdad) return false;
  return parts.minute >= config.sendMinuteBaghdad
    && parts.minute < config.sendMinuteBaghdad + 15;
}

function renderFollowupMessage(template, name) {
  const safeName = String(name || "").trim();
  return String(template || "").replace(/\{name\}/g, safeName || "");
}

function followupMessageId(userId, now) {
  return `inactive_${userId}_${baghdadParts(now).dateKey}`;
}

function activityAnchor(customer = {}, state = {}) {
  const lastRide = toDate(state.lastRideRequestedAt);
  if (lastRide) return lastRide;
  if (state.noRidesFound === true || state.activityCheckedAt) {
    return toDate(customer.createdAt) || toDate(state.registeredAt);
  }
  return null;
}

function customerDistrict(customer = {}, state = {}) {
  return String(state.districtId || customer.lastBookedDistrictId || "").trim();
}

/**
 * @returns {{action: "skip"|"lookup"|"send", reason?: string, messageId?: string, anchor?: Date}}
 */
function planInactiveFollowup({
  now,
  config,
  customer,
  state = {},
  mode = "automatic",
}) {
  const normalized = normalizeInactiveFollowupConfig(config);
  if (!customer || customer.role !== "customer") {
    return { action: "skip", reason: "not_customer" };
  }
  if (state.optedOut === true) return { action: "skip", reason: "opted_out" };
  if (mode !== "preview" && !normalized.enabled) {
    return { action: "skip", reason: "disabled" };
  }
  if (mode === "automatic" && normalized.automatic === false) {
    return { action: "skip", reason: "manual_only" };
  }
  if (mode === "automatic" && !withinSendWindow(now, normalized)) {
    return { action: "skip", reason: "outside_send_window" };
  }
  const districts = normalized.districtIds;
  const district = customerDistrict(customer, state);
  if (districts.length > 0 && !districts.includes(district)) {
    return { action: "skip", reason: "outside_area" };
  }
  const anchor = activityAnchor(customer, state);
  if (!anchor) return { action: "lookup", reason: "missing_activity" };
  if (now.getTime() - anchor.getTime() < normalized.inactiveDays * DAY_MS) {
    return { action: "skip", reason: "recent_activity", anchor };
  }
  const lastSent = toDate(state.lastFollowupAt);
  if (lastSent && now.getTime() - lastSent.getTime() < normalized.frequencyDays * DAY_MS) {
    return { action: "skip", reason: "frequency", anchor };
  }
  return {
    action: "send",
    reason: "inactive",
    anchor,
    messageId: followupMessageId(customer.uid || customer.id, now),
  };
}

function nextStatusAfterRide(previous = {}) {
  if (previous.optedOut === true) return "opted_out";
  const status = String(previous.status || "");
  if (status === "sent" || status === "replied" || status === "due") return "returned";
  return status || "watching";
}

function isOptOutReply(text) {
  return OPT_OUT_REPLIES.has(String(text || "").trim().toLowerCase())
    || OPT_OUT_REPLIES.has(String(text || "").trim());
}

function chooseTemplate(config, customer) {
  const locale = String(customer.appLocale || customer.locale || "").toLowerCase();
  return locale.startsWith("en") ? config.messageEn : config.messageAr;
}

module.exports = {
  DAY_MS,
  DEFAULT_MESSAGE_AR,
  DEFAULT_MESSAGE_EN,
  normalizeInactiveFollowupConfig,
  withinSendWindow,
  baghdadParts,
  renderFollowupMessage,
  followupMessageId,
  planInactiveFollowup,
  nextStatusAfterRide,
  isOptOutReply,
  chooseTemplate,
  toDate,
};
