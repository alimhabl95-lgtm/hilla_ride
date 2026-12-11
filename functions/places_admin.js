const prepared = require("./data/places_import.json");
const { publishBundledBoundaries } = require("./service_area_gate");

function placeDocId(place) {
  const raw = String(place.id || place.sourceId || "").trim();
  const safe = raw.replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 180);
  return safe || `place_${Math.abs(hashCode(JSON.stringify(place)))}`;
}

function hashCode(value) {
  let hash = 0;
  for (let i = 0; i < value.length; i += 1) {
    hash = ((hash << 5) - hash + value.charCodeAt(i)) | 0;
  }
  return hash;
}

function normalizeName(value) {
  return String(value || "")
    .trim()
    .replace(/[أإآ]/g, "ا")
    .replace(/ى/g, "ي")
    .replace(/ة/g, "ه")
    .replace(/\s+/g, " ")
    .toLowerCase();
}

function asPlace(place, { published }) {
  const lat = Number(place.lat);
  const lng = Number(place.lng);
  const aliases = Array.isArray(place.aliases)
    ? place.aliases.map((item) => String(item)).filter(Boolean).slice(0, 12)
    : [];
  return {
    nameAr: String(place.nameAr || place.name || "").trim(),
    nameEn: String(place.nameEn || place.name_en || "").trim(),
    aliases,
    category: String(place.category || "").trim(),
    lat,
    lng,
    areaId: String(place.areaId || "").trim(),
    source: String(place.source || "admin").trim(),
    sourceId: String(place.sourceId || place.id || "").trim(),
    licenses: String(place.licenses || place.source_licenses || "").trim(),
    published: published === true,
    status: published ? "published" : String(place.status || "review"),
  };
}

function createPlacesAdmin({ functions, admin, assertAdminPermission }) {
  const db = () => admin.firestore();

  async function bumpCatalog(publishedCount, removedIds = []) {
    const ref = db().collection("config").doc("placesCatalog");
    const patch = {
      version: Date.now(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (typeof publishedCount === "number" && Number.isFinite(publishedCount)) {
      patch.publishedCount = publishedCount;
    }
    const ids = removedIds.map((id) => String(id || "").trim()).filter(Boolean);
    if (ids.length > 0) {
      const snap = await ref.get();
      const existing = Array.isArray(snap.get("removedIds")) ? snap.get("removedIds") : [];
      patch.removedIds = [...ids, ...existing]
        .filter((id, index, all) => all.indexOf(id) === index)
        .slice(0, 80);
    }
    await ref.set(patch, { merge: true });
  }

  async function writeMany(rows) {
    let written = 0;
    let skipped = 0;
    for (let index = 0; index < rows.length; index += 400) {
      const slice = rows.slice(index, index + 400);
      const refs = slice.map((row) => db().collection("places").doc(row.id));
      const existing = await db().getAll(...refs);
      const batch = db().batch();
      existing.forEach((snap, offset) => {
        if (snap.exists && snap.get("adminEdited") === true) {
          skipped += 1;
          return;
        }
        batch.set(refs[offset], {
          ...slice[offset].data,
          adminEdited: false,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        written += 1;
      });
      await batch.commit();
    }
    return { written, skipped };
  }

  const adminSeedPlaces = functions
    .runWith({ timeoutSeconds: 300, memory: "512MB" })
    .https.onCall(async (data, context) => {
      await assertAdminPermission(context, "serviceAreas");
      const rows = [];
      for (const place of prepared.published || []) {
        rows.push({
          id: placeDocId(place),
          data: asPlace(place, { published: true }),
        });
      }
      for (const place of prepared.review || []) {
        rows.push({
          id: placeDocId(place),
          data: asPlace({ ...place, status: "review" }, { published: false }),
        });
      }
      for (const place of prepared.rejected || []) {
        rows.push({
          id: placeDocId(place),
          data: asPlace({ ...place, status: "rejected" }, { published: false }),
        });
      }
      const result = await writeMany(rows);
      const publishedCount = (prepared.published || []).length;
      await bumpCatalog(publishedCount);
      return {
        ok: true,
        ...result,
        published: publishedCount,
        review: (prepared.review || []).length,
        rejected: (prepared.rejected || []).length,
        duplicates: (prepared.duplicates || []).length,
      };
    });

  const adminImportPlaces = functions
    .runWith({ timeoutSeconds: 120, memory: "256MB" })
    .https.onCall(async (data, context) => {
      await assertAdminPermission(context, "serviceAreas");
      const records = Array.isArray(data.records) ? data.records.slice(0, 500) : [];
      if (records.length === 0) {
        throw new functions.https.HttpsError("invalid-argument", "No places to import.");
      }
      const batchId = String(data.batchId || `imp_${Date.now()}`)
        .replace(/[^a-zA-Z0-9_-]/g, "_")
        .slice(0, 80);
      const rows = records.map((place) => ({
        id: placeDocId(place),
        data: {
          ...asPlace({ ...place, status: "review", source: place.source || "import" }, { published: false }),
          importBatchId: batchId,
        },
      })).filter((row) => row.data.nameAr && Number.isFinite(row.data.lat) && Number.isFinite(row.data.lng));
      const result = await writeMany(rows);
      await db().collection("placeImports").doc(batchId).set({
        count: rows.length,
        status: "imported",
        createdBy: context.auth.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      return { ok: true, ...result, queued: rows.length, batchId };
    });

  const adminRollbackPlaceImport = functions.https.onCall(async (data, context) => {
    await assertAdminPermission(context, "serviceAreas");
    const batchId = String(data.batchId || "").trim();
    if (!batchId) {
      throw new functions.https.HttpsError("invalid-argument", "Import batch is required.");
    }
    const snap = await db().collection("places").where("importBatchId", "==", batchId).get();
    let rolledBack = 0;
    let kept = 0;
    const removedIds = [];
    let batch = db().batch();
    let pending = 0;
    for (const doc of snap.docs) {
      if (doc.get("adminEdited") === true && doc.get("published") === true) {
        kept += 1;
        continue;
      }
      batch.set(doc.ref, {
        published: false,
        status: "rolled_back",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      rolledBack += 1;
      removedIds.push(doc.id);
      pending += 1;
      if (pending === 400) {
        await batch.commit();
        batch = db().batch();
        pending = 0;
      }
    }
    if (pending > 0) await batch.commit();
    await db().collection("placeImports").doc(batchId).set({
      status: "rolled_back",
      rolledBack,
      kept,
      rolledBackAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    await bumpCatalog(null, removedIds);
    return { ok: true, batchId, rolledBack, kept };
  });

  async function duplicateMatches(place, ignoreId) {
    const areaId = String(place.areaId || "");
    if (!areaId) return [];
    const snap = await db().collection("places").where("areaId", "==", areaId).limit(400).get();
    const name = normalizeName(place.nameAr || place.nameEn);
    const lat = Number(place.lat);
    const lng = Number(place.lng);
    const matches = [];
    snap.forEach((doc) => {
      if (doc.id === ignoreId) return;
      if (doc.get("status") === "rejected" || doc.get("status") === "inactive") return;
      const otherLat = Number(doc.get("lat"));
      const otherLng = Number(doc.get("lng"));
      const near = Math.abs(otherLat - lat) < 0.0008 && Math.abs(otherLng - lng) < 0.0008;
      const sameName = name && normalizeName(doc.get("nameAr")) === name;
      if (sameName && near) {
        matches.push({ id: doc.id, nameAr: doc.get("nameAr") || "" });
      }
    });
    return matches.slice(0, 5);
  }

  const adminSavePlace = functions.https.onCall(async (data, context) => {
    await assertAdminPermission(context, "serviceAreas");
    const place = asPlace(data, { published: data.published === true });
    if (!place.nameAr || !Number.isFinite(place.lat) || !Number.isFinite(place.lng) || !place.areaId) {
      throw new functions.https.HttpsError("invalid-argument", "Place needs a name, area, and coordinates.");
    }
    const id = String(data.id || "").trim() || placeDocId(place);
    if (place.published && data.confirmDuplicate !== true) {
      const matches = await duplicateMatches(place, id);
      if (matches.length > 0) {
        return { ok: false, duplicates: matches };
      }
    }
    await db().collection("places").doc(id).set({
      ...place,
      adminEdited: true,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    await bumpCatalog(null, place.published ? [] : [id]);
    return { ok: true, id };
  });

  const adminPublishAreaBoundaries = functions
    .runWith({ timeoutSeconds: 120, memory: "256MB" })
    .https.onCall(async (data, context) => {
      await assertAdminPermission(context, "serviceAreas");
      const result = await publishBundledBoundaries(db());
      return { ok: true, ...result };
    });

  return {
    adminSeedPlaces,
    adminImportPlaces,
    adminRollbackPlaceImport,
    adminSavePlace,
    adminPublishAreaBoundaries,
  };
}

module.exports = { createPlacesAdmin };
