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

  async function bumpCatalog(publishedCount, removedIds = [], restoredIds = []) {
    const ref = db().collection("config").doc("placesCatalog");
    const patch = {
      version: Date.now(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    try {
      const counted = await db().collection("places").where("published", "==", true).count().get();
      const count = counted.data().count;
      if (Number.isFinite(count)) patch.publishedCount = count;
    } catch (_) {
      if (typeof publishedCount === "number" && Number.isFinite(publishedCount)) {
        patch.publishedCount = publishedCount;
      }
    }
    const removed = removedIds.map((id) => String(id || "").trim()).filter(Boolean);
    const restoredList = restoredIds.map((id) => String(id || "").trim()).filter(Boolean);
    const restored = new Set(restoredList);
    if (removed.length > 0 || restored.size > 0) {
      const snap = await ref.get();
      const existing = Array.isArray(snap.get("removedIds")) ? snap.get("removedIds") : [];
      const existingChanged = Array.isArray(snap.get("changedIds")) ? snap.get("changedIds") : [];
      const nextRemoved = [...removed, ...existing]
        .map((id) => String(id))
        .filter((id, index, all) => id && !restored.has(id) && all.indexOf(id) === index)
        .slice(0, 80);
      patch.removedIds = nextRemoved;
      const drop = new Set(nextRemoved);
      const changed = existingChanged
        .map((id) => String(id))
        .filter((id) => id && !drop.has(id) && !restored.has(id));
      for (const id of restoredList) {
        if (!changed.includes(id)) changed.push(id);
      }
      patch.changedIds = changed.slice(-80);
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
      if (rows.length === 0) {
        throw new functions.https.HttpsError("invalid-argument", "No places to import.");
      }
      const fresh = [];
      let duplicates = 0;
      const byArea = new Map();
      for (const row of rows) {
        const areaId = row.data.areaId || "";
        if (!byArea.has(areaId)) byArea.set(areaId, []);
        byArea.get(areaId).push(row);
      }
      for (const [areaId, areaRows] of byArea) {
        const existing = areaId
          ? (await db().collection("places").where("areaId", "==", areaId).limit(1000).get()).docs
          : [];
        const known = existing.map((doc) => ({
          id: doc.id,
          name: normalizeName(doc.get("nameAr")),
          lat: Number(doc.get("lat")),
          lng: Number(doc.get("lng")),
        }));
        for (const row of areaRows) {
          const name = normalizeName(row.data.nameAr);
          const duplicate = known.some((item) => {
            if (item.id === row.id) return true;
            const near = Math.abs(item.lat - row.data.lat) < 0.0008
              && Math.abs(item.lng - row.data.lng) < 0.0008;
            return near && item.name && item.name === name;
          });
          if (duplicate) {
            duplicates += 1;
            continue;
          }
          fresh.push(row);
          known.push({ id: row.id, name, lat: row.data.lat, lng: row.data.lng });
        }
      }
      const result = fresh.length > 0 ? await writeMany(fresh) : { written: 0, skipped: 0 };
      await db().collection("placeImports").doc(batchId).set({
        count: fresh.length,
        duplicates,
        status: "imported",
        createdBy: context.auth.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      return { ok: true, ...result, queued: fresh.length, duplicates, batchId };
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
    await bumpCatalog(null, place.published ? [] : [id], place.published ? [id] : []);
    return { ok: true, id };
  });

  const adminBulkPublishPlaces = functions.https.onCall(async (data, context) => {
    await assertAdminPermission(context, "serviceAreas");
    const ids = [...new Set(
      (Array.isArray(data.ids) ? data.ids : [])
        .map((id) => String(id || "").trim())
        .filter(Boolean),
    )].slice(0, 200);
    if (ids.length === 0) {
      throw new functions.https.HttpsError("invalid-argument", "Choose places to publish.");
    }
    const snaps = await db().getAll(...ids.map((id) => db().collection("places").doc(id)));
    const batch = db().batch();
    const updated = [];
    snaps.forEach((snap) => {
      if (!snap.exists) return;
      const lat = Number(snap.get("lat"));
      const lng = Number(snap.get("lng"));
      if (!snap.get("nameAr") || !Number.isFinite(lat) || !Number.isFinite(lng)) return;
      if (snap.get("published") === true && snap.get("status") === "published") return;
      batch.set(snap.ref, {
        published: true,
        status: "published",
        adminEdited: true,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      updated.push(snap.id);
    });
    if (updated.length > 0) await batch.commit();
    await bumpCatalog(null, [], updated);
    return { ok: true, updated: updated.length };
  });

  const adminDeletePlace = functions.https.onCall(async (data, context) => {
    await assertAdminPermission(context, "serviceAreas");
    const id = String(data.id || "").trim();
    if (!id) {
      throw new functions.https.HttpsError("invalid-argument", "Place is required.");
    }
    await db().collection("places").doc(id).delete();
    await bumpCatalog(null, [id]);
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
    adminBulkPublishPlaces,
    adminDeletePlace,
    adminPublishAreaBoundaries,
  };
}

module.exports = { createPlacesAdmin };
