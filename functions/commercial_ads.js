function createCommercialAds({ functions, admin, assertAdminPermissionAny }) {
  const db = () => admin.firestore();
  const permissions = ["notifications", "rewards", "appSettings"];

  function text(value, max) {
    return String(value || "").trim().slice(0, max);
  }

  function stringList(value) {
    if (!Array.isArray(value)) return [];
    return [...new Set(value.map((item) => text(item, 80)).filter(Boolean))].slice(0, 400);
  }

  function adSize(value) {
    return ["small", "medium", "large", "custom"].includes(value) ? value : "small";
  }

  function adFit(value) {
    return value === "cover" ? "cover" : "contain";
  }

  function customHeight(value, fallback, max) {
    const number = Number(value);
    if (!Number.isFinite(number)) return fallback;
    return Math.max(48, Math.min(max, Math.round(number)));
  }

  function minute(value, fallback) {
    const number = Number(value);
    if (!Number.isFinite(number)) return fallback;
    return Math.max(0, Math.min(1440, Math.round(number)));
  }

  function timestamp(value) {
    if (!value) return null;
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) return null;
    return admin.firestore.Timestamp.fromDate(date);
  }

  async function bumpCatalog() {
    await db().collection("config").doc("commercialAdsCatalog").set({
      version: Date.now(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  }

  async function deleteImage(path) {
    const name = text(path, 300);
    if (!name.startsWith("commercial_ads/")) return;
    try {
      await admin.storage().bucket().file(name).delete({ ignoreNotFound: true });
    } catch (_) {}
  }

  function payload(data) {
    const placement = ["popup", "banner", "both"].includes(data.placement)
      ? data.placement
      : "both";
    const linkType = ["none", "whatsapp", "phone", "website"].includes(data.linkType)
      ? data.linkType
      : "none";
    const status = data.status === "active" ? "active" : "paused";
    const max = Number(data.maxImpressionsPerDay);
    return {
      titleAr: text(data.titleAr, 120),
      titleEn: text(data.titleEn, 120),
      advertiserName: text(data.advertiserName, 120),
      descriptionAr: text(data.descriptionAr, 500),
      descriptionEn: text(data.descriptionEn, 500),
      imageUrl: text(data.imageUrl, 2000),
      imagePath: text(data.imagePath, 300),
      allCustomers: data.allCustomers === true,
      governorateIds: stringList(data.governorateIds),
      districtIds: stringList(data.districtIds),
      areaIds: stringList(data.areaIds),
      startsAt: timestamp(data.startsAt),
      endsAt: timestamp(data.endsAt),
      dailyStartMinute: minute(data.dailyStartMinute, 0),
      dailyEndMinute: minute(data.dailyEndMinute, 1440),
      maxImpressionsPerDay: Number.isFinite(max) ? Math.max(1, Math.min(20, Math.round(max))) : 1,
      placement,
      bannerSize: adSize(data.bannerSize),
      bannerCustomHeight: customHeight(data.bannerCustomHeight, 75, 180),
      bannerFit: adFit(data.bannerFit),
      popupSize: adSize(data.popupSize),
      popupCustomHeight: customHeight(data.popupCustomHeight, 75, 240),
      popupFit: adFit(data.popupFit),
      allActiveAreas: data.allActiveAreas === true,
      linkType,
      linkValue: linkType === "none" ? "" : text(data.linkValue, 300),
      status,
    };
  }

  const adminSaveCommercialAd = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, permissions);
    const place = payload(data || {});
    if (!place.titleAr && !place.titleEn) {
      throw new functions.https.HttpsError("invalid-argument", "Enter an advertisement title.");
    }
    if (!place.advertiserName) {
      throw new functions.https.HttpsError("invalid-argument", "Enter the advertiser name.");
    }
    if (!place.imageUrl) {
      throw new functions.https.HttpsError("invalid-argument", "Upload an advertisement image.");
    }
    if (place.startsAt && place.endsAt && place.endsAt.toMillis() < place.startsAt.toMillis()) {
      throw new functions.https.HttpsError("invalid-argument", "The end date is before the start date.");
    }
    const requested = text(data.id, 80).replace(/[^a-zA-Z0-9_-]/g, "");
    const id = requested || `ad_${Date.now()}`;
    const ref = db().collection("commercial_ads").doc(id);
    const existing = await ref.get();
    const previousPath = existing.exists ? text(existing.get("imagePath"), 300) : "";
    await ref.set({
      ...place,
      impressions: existing.exists ? existing.get("impressions") || 0 : 0,
      uniqueViewers: existing.exists ? existing.get("uniqueViewers") || 0 : 0,
      clicks: existing.exists ? existing.get("clicks") || 0 : 0,
      dismissals: existing.exists ? existing.get("dismissals") || 0 : 0,
      createdAt: existing.exists
        ? existing.get("createdAt") || admin.firestore.FieldValue.serverTimestamp()
        : admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    if (previousPath && previousPath !== place.imagePath) await deleteImage(previousPath);
    await bumpCatalog();
    return { ok: true, id };
  });

  const adminSetCommercialAdStatus = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, permissions);
    const id = text(data.id, 80);
    const status = data.status === "active" ? "active" : "paused";
    if (!id) throw new functions.https.HttpsError("invalid-argument", "Advertisement is required.");
    await db().collection("commercial_ads").doc(id).set({
      status,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    await bumpCatalog();
    return { ok: true, id, status };
  });

  const adminDeleteCommercialAd = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, permissions);
    const id = text(data.id, 80);
    if (!id) throw new functions.https.HttpsError("invalid-argument", "Advertisement is required.");
    const ref = db().collection("commercial_ads").doc(id);
    const existing = await ref.get();
    if (existing.exists) await deleteImage(existing.get("imagePath"));
    await ref.delete();
    await bumpCatalog();
    return { ok: true, id };
  });

  const recordCommercialAdEvent = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const adId = text(data.adId, 80);
    const type = text(data.type, 20);
    const day = text(data.day, 12);
    if (!adId || !/^\d{4}-\d{2}-\d{2}$/.test(day)) {
      throw new functions.https.HttpsError("invalid-argument", "Advertisement event is invalid.");
    }
    if (!["impression", "click", "dismissal"].includes(type)) {
      throw new functions.https.HttpsError("invalid-argument", "Advertisement event is invalid.");
    }
    const adRef = db().collection("commercial_ads").doc(adId);
    const dailyRef = db().collection("commercial_ad_daily").doc(`${context.auth.uid}_${day}_${adId}`);
    await db().runTransaction(async (tx) => {
      const ad = await tx.get(adRef);
      if (!ad.exists || ad.get("status") !== "active") return;
      const daily = await tx.get(dailyRef);
      const current = daily.exists ? Number(daily.get("count") || 0) : 0;
      const clicks = daily.exists ? Number(daily.get("clicks") || 0) : 0;
      const max = Number(ad.get("maxImpressionsPerDay") || 1);
      if (type === "impression") {
        if (current >= max) return;
        tx.set(dailyRef, {
          count: current + 1,
          uid: context.auth.uid,
          adId,
          day,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        const patch = {
          impressions: admin.firestore.FieldValue.increment(1),
        };
        if (current === 0) {
          patch.uniqueViewers = admin.firestore.FieldValue.increment(1);
        }
        tx.set(adRef, patch, { merge: true });
        return;
      }
      if (type === "click" && clicks >= 20) return;
      if (type === "click") {
        tx.set(dailyRef, { clicks: clicks + 1 }, { merge: true });
        tx.set(adRef, { clicks: admin.firestore.FieldValue.increment(1) }, { merge: true });
        return;
      }
      tx.set(adRef, { dismissals: admin.firestore.FieldValue.increment(1) }, { merge: true });
    });
    return { ok: true };
  });

  const adminUploadCommercialAdImage = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, permissions);
    const raw = String((data && data.imageBase64) || "").replace(/\s/g, "");
    const buffer = Buffer.from(raw, "base64");
    if (!buffer.length || buffer.length > 2 * 1024 * 1024) {
      throw new functions.https.HttpsError("invalid-argument", "Upload an advertisement image.");
    }
    let contentType = "";
    let extension = "";
    if (buffer[0] === 0xff && buffer[1] === 0xd8) {
      contentType = "image/jpeg";
      extension = "jpg";
    } else if (buffer[0] === 0x89 && buffer[1] === 0x50 && buffer[2] === 0x4e && buffer[3] === 0x47) {
      contentType = "image/png";
      extension = "png";
    }
    if (!contentType) {
      throw new functions.https.HttpsError("invalid-argument", "Upload a JPEG or PNG image.");
    }
    const path = `commercial_ads/${Date.now()}.${extension}`;
    const token = require("crypto").randomUUID();
    const file = admin.storage().bucket().file(path);
    await file.save(buffer, {
      resumable: false,
      metadata: {
        contentType,
        metadata: { firebaseStorageDownloadTokens: token },
      },
    });
    const bucketName = file.bucket.name;
    const imageUrl = `https://firebasestorage.googleapis.com/v0/b/${bucketName}/o/${encodeURIComponent(path)}?alt=media&token=${token}`;
    return { imageUrl, imagePath: path };
  });

  return {
    adminSaveCommercialAd,
    adminSetCommercialAdStatus,
    adminDeleteCommercialAd,
    adminUploadCommercialAdImage,
    recordCommercialAdEvent,
  };
}

module.exports = { createCommercialAds };
