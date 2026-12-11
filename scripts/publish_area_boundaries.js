const bundled = require("../functions/data/five_area_boundaries.json");
const { accessToken, listCollection, commit, updateWrite } = require("./firestore_admin_rest");

async function main() {
  const token = await accessToken();
  const before = await listCollection(token, "serviceSubDistricts");
  const byId = new Map(before.map((doc) => [doc.id, doc.data]));
  const taleaaBefore = byId.get("taleaa");
  const writes = [];
  for (const item of bundled.areas || []) {
    if (item.id === "taleaa") throw new Error("Refusing to rewrite Al Taliaa.");
    const existing = byId.get(item.id);
    if (!existing) throw new Error(`Missing service area ${item.id}`);
    writes.push(updateWrite("serviceSubDistricts", item.id, {
      boundary: item.ring,
      priority: Number(item.priority) || 1,
      nameAr: item.nameAr,
      nameEn: item.nameEn,
      updatedAt: new Date(),
    }));
  }
  await commit(token, writes);
  const after = await listCollection(token, "serviceSubDistricts");
  const wanted = new Set((bundled.areas || []).map((item) => item.id));
  const report = after
    .filter((doc) => wanted.has(doc.id) || doc.id === "taleaa")
    .map((doc) => ({
      id: doc.id,
      status: doc.data.status,
      nameAr: doc.data.nameAr,
      priority: doc.data.priority,
      boundary: Array.isArray(doc.data.boundary) ? doc.data.boundary.length : 0,
      radius: doc.data.searchRadiusKm,
    }));
  const taleaaAfter = after.find((doc) => doc.id === "taleaa");
  const sameStatus = taleaaBefore && taleaaAfter && taleaaBefore.status === taleaaAfter.data.status;
  console.log(JSON.stringify({ updated: writes.length, taleaaUnchanged: sameStatus === true, report }, null, 2));
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});
