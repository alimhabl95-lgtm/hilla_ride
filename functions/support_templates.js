const DEFAULT_SUPPORT_TEMPLATES = {
  completed: "اكتملت الرحلة {rideId}. إذا احتجت مساعدة، رد على هذه الرسالة.",
  cancelled: "أُلغيت الرحلة {rideId}. يمكنك الرد على هذه الرسالة إذا احتجت مساعدة.",
  no_driver: "لا يوجد سائق متاح حالياً، يرجى المحاولة مرة أخرى.",
  driver_cancelled:
    "ألغى السائق قبل بدء الرحلة. نبحث لك عن سائق آخر الآن. يمكنك الرد على هذه الرسالة إذا احتجت مساعدة.",
};

function renderSupportTemplate(template, vars = {}) {
  return String(template || "").replace(/\{(\w+)\}/g, (_, key) => {
    const value = vars[key];
    return value == null ? "" : String(value);
  });
}

function supportTemplateBody(stored, kind, vars) {
  const custom = stored && typeof stored === "object" ? String(stored[kind] || "").trim() : "";
  const template = custom || DEFAULT_SUPPORT_TEMPLATES[kind] || "";
  return renderSupportTemplate(template, vars).trim();
}

module.exports = {
  DEFAULT_SUPPORT_TEMPLATES,
  renderSupportTemplate,
  supportTemplateBody,
};
