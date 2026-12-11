const prepared = require("../functions/data/places_import.json");
const {
  accessToken,
  listCollection,
  commit,
  updateWrite,
} = require("./firestore_admin_rest");

function placeDocId(place) {
  const raw = String(place.id || place.sourceId || "").trim();
  const safe = raw.replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 180);
  return safe || "place_missing";
}

function asPlace(place, published) {
  const aliases = Array.isArray(place.aliases)
    ? place.aliases.map((item) => String(item)).filter(Boolean).slice(0, 12)
    : [];
  return {
    nameAr: String(place.nameAr || "").trim(),
    nameEn: String(place.nameEn || "").trim(),
    aliases,
    category: String(place.category || "").trim(),
    lat: Number(place.lat),
    lng: Number(place.lng),
    areaId: String(place.areaId || "").trim(),
    source: String(place.source || "admin").trim(),
    sourceId: String(place.sourceId || place.id || "").trim(),
    licenses: String(place.licenses || "").trim(),
    published,
    status: published ? "published" : String(place.status || "review"),
    adminEdited: false,
    updatedAt: new Date(),
  };
}

async function main() {
  const token = await accessToken();
  const existing = await listCollection(token, "places");
  const edited = new Set(existing.filter((doc) => doc.data.adminEdited === true).map((doc) => doc.id));
  const rows = [];
  for (const place of prepared.published || []) {
    rows.push({ id: placeDocId(place), data: asPlace(place, true) });
  }
  for (const place of prepared.review || []) {
    rows.push({ id: placeDocId(place), data: asPlace({ ...place, status: "review" }, false) });
  }
  for (const place of prepared.rejected || []) {
    rows.push({ id: placeDocId(place), data: asPlace({ ...place, status: "rejected" }, false) });
  }
  const writes = rows
    .filter((row) => row.data.nameAr && Number.isFinite(row.data.lat) && Number.isFinite(row.data.lng))
    .filter((row) => !edited.has(row.id))
    .map((row) => updateWrite("places", row.id, row.data));
  await commit(token, writes);
  await commit(token, [
    updateWrite("config", "placesCatalog", {
      version: Date.now(),
      publishedCount: (prepared.published || []).length,
      reviewCount: (prepared.review || []).length,
      rejectedCount: (prepared.rejected || []).length,
      duplicateCount: (prepared.duplicates || []).length,
      updatedAt: new Date(),
    }),
  ]);
  const after = await listCollection(token, "places");
  const published = after.filter((doc) => doc.data.published === true).length;
  const review = after.filter((doc) => doc.data.status === "review").length;
  const rejected = after.filter((doc) => doc.data.status === "rejected").length;
  const byArea = {};
  for (const doc of after.filter((item) => item.data.published === true)) {
    const area = doc.data.areaId || "unknown";
    byArea[area] = (byArea[area] || 0) + 1;
  }
  console.log(JSON.stringify({
    existingBefore: existing.length,
    adminEditedSkipped: edited.size,
    written: writes.length,
    published,
    review,
    rejected,
    duplicatesNotImported: (prepared.duplicates || []).length,
    publishedByArea: byArea,
  }, null, 2));
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});
