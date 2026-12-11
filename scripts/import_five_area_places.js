const fs = require("fs");
const path = require("path");

const csvPath = process.argv[2];
const geoPath = process.argv[3];
const root = path.resolve(__dirname, "..");

const AREA_IDS = {
  الشوملي: { id: "shumali", priority: 1, nameEn: "Al Shomali", nameAr: "الشوملي" },
  المدحتية: { id: "madhatiyah", priority: 1, nameEn: "Al Madhatiya", nameAr: "المدحتية" },
  القاسم: { id: "qasim", priority: 1, nameEn: "Al Qasim", nameAr: "القاسم" },
  الهاشمية: { id: "hashimiya_center", priority: 1, nameEn: "Al Hashimiyah", nameAr: "الهاشمية" },
  السياحي: { id: "siyahi", priority: 10, nameEn: "Al Siyahi", nameAr: "السياحي" },
};

const PRIVATE = new Set([
  "house", "residential", "apartments", "apartment", "detached", "terrace",
  "cabin", "hut", "farm", "allotments", "garage", "yes", "building",
  "dwellings", "bungalow", "static_caravan", "houseboat",
]);

const PUBLISH = new Set([
  "school", "kindergarten", "university", "college", "hospital", "clinic",
  "doctors", "pharmacy", "mosque", "place_of_worship", "church", "shrine",
  "fuel", "government", "police", "townhall", "courthouse", "post_office",
  "marketplace", "bus_station", "library", "bank", "fire_station",
  "community_centre", "public",
]);

function normalize(value) {
  return String(value || "")
    .trim()
    .replace(/[\u064B-\u0652]/g, "")
    .replace(/[أإآ]/g, "ا")
    .replace(/ى/g, "ي")
    .replace(/ة/g, "ه")
    .replace(/\s+/g, " ")
    .toLowerCase();
}

function parseCsv(text) {
  const rows = [];
  let row = [];
  let cell = "";
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"' && text[i + 1] === '"') {
        cell += '"';
        i += 1;
      } else if (ch === '"') {
        quoted = false;
      } else {
        cell += ch;
      }
      continue;
    }
    if (ch === '"') {
      quoted = true;
    } else if (ch === ",") {
      row.push(cell);
      cell = "";
    } else if (ch === "\n") {
      row.push(cell);
      rows.push(row);
      row = [];
      cell = "";
    } else if (ch !== "\r") {
      cell += ch;
    }
  }
  if (cell.length || row.length) {
    row.push(cell);
    rows.push(row);
  }
  const header = rows.shift().map((h) => h.trim());
  return rows.filter((r) => r.some((c) => c.trim())).map((r) => {
    const item = {};
    header.forEach((key, index) => {
      item[key] = r[index] || "";
    });
    return item;
  });
}

function pointInRing(lat, lng, ring) {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const yi = ring[i].lat;
    const xi = ring[i].lng;
    const yj = ring[j].lat;
    const xj = ring[j].lng;
    const intersects = (yi > lat) !== (yj > lat) &&
      lng < ((xj - xi) * (lat - yi)) / (yj - yi) + xi;
    if (intersects) inside = !inside;
  }
  return inside;
}

function ringArea(ring) {
  let sum = 0;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    sum += (ring[j].lng + ring[i].lng) * (ring[j].lat - ring[i].lat);
  }
  return Math.abs(sum);
}

function resolveArea(lat, lng, areas) {
  const hits = areas.filter((area) => pointInRing(lat, lng, area.ring));
  hits.sort((a, b) => (b.priority - a.priority) || (a.area - b.area));
  return hits[0] || null;
}

function haversineM(a, b) {
  const r = 6371000;
  const dLat = ((b.lat - a.lat) * Math.PI) / 180;
  const dLng = ((b.lng - a.lng) * Math.PI) / 180;
  const lat1 = (a.lat * Math.PI) / 180;
  const lat2 = (b.lat * Math.PI) / 180;
  const h = Math.sin(dLat / 2) ** 2 +
    Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLng / 2) ** 2;
  return 2 * r * Math.asin(Math.min(1, Math.sqrt(h)));
}

const geo = JSON.parse(fs.readFileSync(geoPath, "utf8"));
const areas = geo.features.map((feature) => {
  const name = feature.properties.name;
  const meta = AREA_IDS[name];
  if (!meta) throw new Error(`Unknown area ${name}`);
  const ring = feature.geometry.coordinates[0].map(([lng, lat]) => ({ lat, lng }));
  return { ...meta, ring, area: ringArea(ring) };
});

const boundaryOut = {
  areas: areas.map((area) => ({
    id: area.id,
    nameAr: area.nameAr,
    nameEn: area.nameEn,
    priority: area.priority,
    area: area.area,
    ring: area.ring,
  })),
};
fs.mkdirSync(path.join(root, "assets", "data"), { recursive: true });
fs.mkdirSync(path.join(root, "functions", "data"), { recursive: true });
fs.writeFileSync(
  path.join(root, "assets", "data", "five_area_boundaries.json"),
  JSON.stringify(boundaryOut),
);
fs.writeFileSync(
  path.join(root, "functions", "data", "five_area_boundaries.json"),
  JSON.stringify(boundaryOut),
);

const records = parseCsv(fs.readFileSync(csvPath, "utf8"));
const kept = [];
const rejected = [];
for (const row of records) {
  const lat = Number(row.latitude);
  const lng = Number(row.longitude);
  const nameAr = String(row.name || "").trim();
  const category = String(row.category || "").trim().toLowerCase();
  if (!nameAr || !Number.isFinite(lat) || !Number.isFinite(lng)) {
    rejected.push({ id: row.id, reason: "missing_name_or_coordinate", category });
    continue;
  }
  if (PRIVATE.has(category)) {
    rejected.push({ id: row.id, nameAr, reason: "private_or_irrelevant", category });
    continue;
  }
  const listed = String(row.areas || "").split(/[|,]/).map((s) => s.trim()).filter(Boolean);
  let area = null;
  for (const label of listed) {
    const meta = AREA_IDS[label];
    if (meta && (!area || meta.priority > area.priority)) area = meta;
  }
  if (!area) {
    area = resolveArea(lat, lng, areas);
  }
  if (!area) {
    rejected.push({ id: row.id, nameAr, reason: "outside_polygons", category });
    continue;
  }
  const aliases = String(row.aliases || "")
    .split("|")
    .map((s) => s.trim())
    .filter((s) => s && s !== nameAr);
  kept.push({
    id: `osm_${String(row.id).replace(/[^\w]+/g, "_")}`,
    sourceId: row.id,
    nameAr,
    nameEn: String(row.name_en || "").trim(),
    aliases,
    category,
    lat,
    lng,
    areaId: area.id,
    source: row.source || "OpenStreetMap",
    licenses: row.source_licenses || "",
    status: PUBLISH.has(category) ? "published" : "review",
  });
}

kept.sort((a, b) => a.nameAr.localeCompare(b.nameAr, "ar"));
const unique = [];
const duplicates = [];
for (const place of kept) {
  const key = normalize(place.nameAr);
  const dup = unique.find((other) => {
    if (other.areaId !== place.areaId) return false;
    const near = haversineM(place, other) <= 80;
    if (!near) return false;
    return normalize(other.nameAr) === key || haversineM(place, other) <= 20;
  });
  if (dup) {
    duplicates.push({ id: place.sourceId, nameAr: place.nameAr, kept: dup.sourceId, areaId: place.areaId });
    continue;
  }
  unique.push(place);
}

const published = unique.filter((place) => place.status === "published");
const review = unique.filter((place) => place.status === "review");
const byArea = {};
const reviewByArea = {};
for (const place of published) {
  byArea[place.areaId] = (byArea[place.areaId] || 0) + 1;
}
for (const place of review) {
  reviewByArea[place.areaId] = (reviewByArea[place.areaId] || 0) + 1;
}

const clientPlaces = published.map((place) => ({
  nameEn: place.nameEn || place.nameAr,
  nameAr: place.nameAr,
  keywords: [place.nameAr, place.nameEn, ...place.aliases, place.category].filter(Boolean),
  lat: place.lat,
  lon: place.lng,
  areaId: place.areaId,
}));

fs.writeFileSync(
  path.join(root, "assets", "data", "published_places.json"),
  JSON.stringify(clientPlaces),
);
fs.writeFileSync(
  path.join(root, "functions", "data", "places_import.json"),
  JSON.stringify({ published, review, rejected, duplicates }),
);

const bagdad = resolveArea(33.3152, 44.3661, areas);
const sample = unique.find((place) => place.areaId === "qasim");
const sampleArea = sample ? resolveArea(sample.lat, sample.lng, areas) : null;
const report = {
  sourceRows: records.length,
  published: published.length,
  review: review.length,
  rejected: rejected.length,
  duplicates: duplicates.length,
  publishedByArea: byArea,
  reviewByArea,
  baghdadResolved: bagdad ? bagdad.id : null,
  sampleQasim: sample ? { name: sample.nameAr, resolved: sampleArea && sampleArea.id } : null,
};
fs.writeFileSync(
  path.join(root, "docs", "places-import-report.json"),
  JSON.stringify(report, null, 2),
);
console.log(JSON.stringify(report, null, 2));
