const prepared = require("../functions/data/places_import.json");
const { accessToken, commit, updateWrite } = require("./firestore_admin_rest");

const allow = new Set([
  "amenity:school", "high_school", "office:educational_institution",
  "amenity:hospital", "amenity:pharmacy", "pharmacy_and_drug_store",
  "amenity:fuel", "amenity:bank", "amenity:atm", "financial_service",
  "office:government", "amenity:courthouse", "amenity:post_office",
  "amenity:police", "amenity:fire_station", "amenity:place_of_worship",
  "shop:supermarket", "shop:bakery", "shop:department_store", "shopping",
  "amenity:restaurant", "amenity:fast_food", "place:neighbourhood",
  "place:town", "place:locality", "place:subdistrict", "leisure:park",
  "shop:mobile_phone", "shop:car_parts", "shop:copyshop",
  "fashion_and_apparel_store", "amenity:bureau_de_change",
]);

const extraNames = new Set([
  "محطة قطار الهاشمية",
  "محطة ماء الهاشمية",
  "ملعب الهاشمية",
  "موكب عزاء الإمام الحسن المجتبى ع",
  "نادي رياضي الهاشمية",
  "Akhuder Park",
  "Alsadiq Stadium",
  "مؤسسة شباب الحسين للمساعدات الانسانية",
  "شركة الاتحاد سيد ميثاق السعبري",
  "شركة عالم السيراميك",
  "مجموعة العبيدي للتجارة العامة",
  "مكتب حيدر البحراني للطباعة",
  "مركز الشبكة للحاسبات و الاجهزة الالكترونية",
  "فندق صرح بابل",
  "Lavish Center - لافيش سنتر",
]);

const holdNames = new Set(["Badr house", "chf"]);

function placeDocId(place) {
  const raw = String(place.id || place.sourceId || "").trim();
  return raw.replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 180);
}

function normalize(value) {
  return String(value || "")
    .trim()
    .replace(/[أإآ]/g, "ا")
    .replace(/ى/g, "ي")
    .replace(/ة/g, "ه")
    .replace(/\s+/g, " ")
    .toLowerCase();
}

async function main() {
  const chosen = [];
  const seen = new Set();
  for (const place of prepared.review || []) {
    if (place.areaId !== "hashimiya_center") continue;
    const name = String(place.nameAr || "").trim();
    if (!name || holdNames.has(name)) continue;
    if (!Number.isFinite(Number(place.lat)) || !Number.isFinite(Number(place.lng))) continue;
    if (!allow.has(place.category) && !extraNames.has(name)) continue;
    const key = normalize(name);
    if (seen.has(key)) continue;
    seen.add(key);
    chosen.push(place);
  }
  const token = await accessToken();
  const writes = chosen.map((place) => updateWrite("places", placeDocId(place), {
    published: true,
    status: "published",
    adminEdited: true,
    updatedAt: new Date(),
  }));
  await commit(token, writes);
  await commit(token, [
    updateWrite("config", "placesCatalog", {
      version: Date.now(),
      hashimiyaPromoted: writes.length,
      updatedAt: new Date(),
    }),
  ]);
  console.log(JSON.stringify({
    promoted: writes.length,
    names: chosen.map((place) => place.nameAr),
  }, null, 2));
}

main().catch((error) => {
  console.error(error.message || error);
  process.exit(1);
});
