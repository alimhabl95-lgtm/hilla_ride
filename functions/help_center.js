function createHelpCenter({ functions, admin, assertAdminPermissionAny }) {
  const db = () => admin.firestore();

  const adminSaveHelpCenter = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["supportInbox", "notifications", "appSettings"]);
    const items = Array.isArray(data.items) ? data.items.slice(0, 80) : [];
    const clean = items.map((item, index) => ({
      id: String(item.id || `faq_${index}`).replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 40),
      audience: item.audience === "driver" ? "driver" : "customer",
      questionAr: String(item.questionAr || "").trim().slice(0, 300),
      answerAr: String(item.answerAr || "").trim().slice(0, 1500),
      questionEn: String(item.questionEn || "").trim().slice(0, 300),
      answerEn: String(item.answerEn || "").trim().slice(0, 1500),
      published: item.published !== false,
      order: Number.isFinite(Number(item.order)) ? Number(item.order) : index,
    })).filter((item) => item.questionAr && item.answerAr);
    if (clean.length === 0) {
      throw new functions.https.HttpsError("invalid-argument", "Add at least one question.");
    }
    const version = Date.now();
    await db().collection("config").doc("helpCenter").set({
      version,
      phone: String(data.phone || "").trim().slice(0, 30),
      whatsapp: String(data.whatsapp || "").trim().slice(0, 30),
      customerVideoUrl: String(data.customerVideoUrl || "").trim().slice(0, 400),
      driverVideoUrl: String(data.driverVideoUrl || "").trim().slice(0, 400),
      items: clean,
      updatedBy: context.auth.uid,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return { ok: true, version, count: clean.length };
  });

  return { adminSaveHelpCenter };
}

module.exports = { createHelpCenter };
