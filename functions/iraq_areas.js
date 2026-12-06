/**
 * Official Iraqi governorates and districts (أقضية).
 * Missing records are created inactive. Existing documents, including
 * driver assignments and drawn boundaries, are never overwritten.
 * Each district gets a center subdistrict when one does not already exist.
 * Babil's current nahiyas keep their existing ids.
 */
const GOVERNORATES = [
  { id: "baghdad", nameEn: "Baghdad", nameAr: "محافظة بغداد", lat: 33.3152, lng: 44.3661 },
  { id: "babil", nameEn: "Babil", nameAr: "محافظة بابل", lat: 32.4637, lng: 44.4197 },
  { id: "karbala", nameEn: "Karbala", nameAr: "محافظة كربلاء", lat: 32.616, lng: 44.024 },
  { id: "najaf", nameEn: "Najaf", nameAr: "محافظة النجف", lat: 32.0, lng: 44.329 },
  { id: "basra", nameEn: "Basra", nameAr: "محافظة البصرة", lat: 30.508, lng: 47.783 },
  { id: "nineveh", nameEn: "Nineveh", nameAr: "محافظة نينوى", lat: 36.34, lng: 43.13 },
  { id: "erbil", nameEn: "Erbil", nameAr: "محافظة أربيل", lat: 36.191, lng: 44.009 },
  { id: "sulaymaniyah", nameEn: "Sulaymaniyah", nameAr: "محافظة السليمانية", lat: 35.557, lng: 45.435 },
  { id: "duhok", nameEn: "Duhok", nameAr: "محافظة دهوك", lat: 36.867, lng: 42.988 },
  { id: "kirkuk", nameEn: "Kirkuk", nameAr: "محافظة كركوك", lat: 35.468, lng: 44.392 },
  { id: "diyala", nameEn: "Diyala", nameAr: "محافظة ديالى", lat: 33.748, lng: 44.643 },
  { id: "anbar", nameEn: "Anbar", nameAr: "محافظة الأنبار", lat: 33.42, lng: 43.3 },
  { id: "saladin", nameEn: "Saladin", nameAr: "محافظة صلاح الدين", lat: 34.597, lng: 43.678 },
  { id: "wasit", nameEn: "Wasit", nameAr: "محافظة واسط", lat: 32.512, lng: 45.819 },
  { id: "maysan", nameEn: "Maysan", nameAr: "محافظة ميسان", lat: 31.835, lng: 47.145 },
  { id: "dhi_qar", nameEn: "Dhi Qar", nameAr: "محافظة ذي قار", lat: 31.043, lng: 46.257 },
  { id: "muthanna", nameEn: "Muthanna", nameAr: "محافظة المثنى", lat: 31.316, lng: 45.28 },
  { id: "qadisiyyah", nameEn: "Qadisiyyah", nameAr: "محافظة القادسية", lat: 31.988, lng: 44.924 },
  { id: "halabja", nameEn: "Halabja", nameAr: "محافظة حلبجة", lat: 35.178, lng: 45.986 },
];

const DISTRICTS = {
  baghdad: [
    ["rusafa", "Al-Rusafa", "قضاء الرصافة"],
    ["adhamiyah", "Al-Adhamiyah", "قضاء الأعظمية"],
    ["sadr", "Sadr City", "قضاء الصدر"],
    ["karkh", "Al-Karkh", "قضاء الكرخ"],
    ["kadhimiya", "Al-Kadhimiya", "قضاء الكاظمية"],
    ["madain", "Al-Mada'in", "قضاء المدائن"],
    ["mahmudiya", "Al-Mahmudiya", "قضاء المحمودية"],
    ["abu_ghraib", "Abu Ghraib", "قضاء أبو غريب"],
    ["taji", "Al-Taji", "قضاء التاجي"],
    ["tarmiya", "Al-Tarmiya", "قضاء الطارمية"],
  ],
  babil: [
    ["hilla", "Al-Hillah", "قضاء الحلة"],
    ["mahawil", "Al-Mahawil", "قضاء المحاويل"],
    ["musayab", "Al-Musayab", "قضاء المسيب"],
    ["hashimiya", "Al-Hashimiya", "قضاء الهاشمية"],
  ],
  karbala: [
    ["karbala_center", "Karbala Center", "قضاء مركز كربلاء"],
    ["ain_altamur", "Ain Al-Tamur", "قضاء عين التمر"],
    ["alhindiya", "Al-Hindiya", "قضاء الهندية"],
  ],
  najaf: [
    ["najaf_center", "Najaf Center", "قضاء مركز النجف"],
    ["kufa", "Kufa", "قضاء الكوفة"],
    ["manathira", "Al-Manathira", "قضاء المناذرة"],
  ],
  basra: [
    ["basra_center", "Basra Center", "قضاء مركز البصرة"],
    ["abu_alkhasib", "Abu Al-Khaseeb", "قضاء أبي الخصيب"],
    ["zubair", "Al-Zubair", "قضاء الزبير"],
    ["qurna", "Al-Qurna", "قضاء القرنة"],
    ["shatt_alarab", "Shatt Al-Arab", "قضاء شط العرب"],
    ["midaina", "Al-Midaina", "قضاء المدينة"],
    ["faw", "Al-Faw", "قضاء الفاو"],
  ],
  nineveh: [
    ["mosul", "Mosul", "قضاء الموصل"],
    ["telkef", "Tel Keppe", "قضاء تلكيف"],
    ["sinjar", "Sinjar", "قضاء سنجار"],
    ["hamdaniya", "Al-Hamdaniya", "قضاء الحمدانية"],
    ["telafar", "Tel Afar", "قضاء تلعفر"],
    ["shikhan", "Al-Shikhan", "قضاء الشيخان"],
    ["hadar", "Al-Hadr", "قضاء الحضر"],
    ["baaj", "Al-Baaj", "قضاء البعاج"],
    ["qayyarah", "Al-Qayyarah", "قضاء القيارة"],
  ],
  erbil: [
    ["erbil_center", "Erbil Center", "قضاء مركز أربيل"],
    ["shaqlawa", "Shaqlawa", "قضاء شقلاوة"],
    ["soran", "Soran", "قضاء سوران"],
    ["koya", "Koya", "قضاء كويسنجق"],
    ["choman", "Choman", "قضاء جومان"],
    ["mergasur", "Mergasur", "قضاء ميركسور"],
  ],
  sulaymaniyah: [
    ["sulaymaniyah_center", "Sulaymaniyah Center", "قضاء مركز السليمانية"],
    ["ranya", "Ranya", "قضاء رانية"],
    ["dokan", "Dokan", "قضاء دوكان"],
    ["chamchamal", "Chamchamal", "قضاء جمجمال"],
    ["darbandikhan", "Darbandikhan", "قضاء دربندخان"],
    ["penjwen", "Penjwen", "قضاء بنجوين"],
  ],
  duhok: [
    ["duhok_center", "Duhok Center", "قضاء مركز دهوك"],
    ["zakho", "Zakho", "قضاء زاخو"],
    ["amadiya", "Amadiya", "قضاء العمادية"],
    ["sumel", "Sumel", "قضاء سميل"],
    ["akre", "Akre", "قضاء عقرة"],
    ["shekhan_duhok", "Shekhan", "قضاء شيخان"],
  ],
  kirkuk: [
    ["kirkuk_center", "Kirkuk Center", "قضاء مركز كركوك"],
    ["hawija", "Hawija", "قضاء الحويجة"],
    ["daquq", "Daquq", "قضاء داقوق"],
    ["dibis", "Dibis", "قضاء الدبس"],
  ],
  diyala: [
    ["baquba", "Baquba", "قضاء بعقوبة"],
    ["muqdadiya", "Al-Muqdadiya", "قضاء المقدادية"],
    ["khalis", "Al-Khalis", "قضاء الخالص"],
    ["khanaqin", "Khanaqin", "قضاء خانقين"],
    ["balad_ruz", "Balad Ruz", "قضاء بلدروز"],
    ["kifri", "Kifri", "قضاء كفري"],
  ],
  anbar: [
    ["ramadi", "Ramadi", "قضاء الرمادي"],
    ["fallujah", "Fallujah", "قضاء الفلوجة"],
    ["hit", "Hit", "قضاء هيت"],
    ["haditha", "Haditha", "قضاء حديثة"],
    ["ana", "Ana", "قضاء عانة"],
    ["rutba", "Al-Rutba", "قضاء الرطبة"],
    ["qaim", "Al-Qaim", "قضاء القائم"],
    ["rawa", "Rawa", "قضاء راوة"],
  ],
  saladin: [
    ["tikrit", "Tikrit", "قضاء تكريت"],
    ["samarra", "Samarra", "قضاء سامراء"],
    ["balad", "Balad", "قضاء بلد"],
    ["baiji", "Baiji", "قضاء بيجي"],
    ["dujail", "Dujail", "قضاء الدجيل"],
    ["tooz", "Tooz", "قضاء طوزخورماتو"],
    ["shirgat", "Al-Shirqat", "قضاء الشرقاط"],
    ["dawr", "Al-Dawr", "قضاء الدور"],
  ],
  wasit: [
    ["kut", "Kut", "قضاء الكوت"],
    ["nuamaniya", "Al-Nu'maniya", "قضاء النعمانية"],
    ["hayy", "Al-Hayy", "قضاء الحي"],
    ["aziziya", "Al-Aziziya", "قضاء العزيزية"],
    ["suwaira", "Al-Suwaira", "قضاء الصويرة"],
    ["badra", "Badra", "قضاء بدرة"],
  ],
  maysan: [
    ["amara", "Amarah", "قضاء العمارة"],
    ["ali_algharbi", "Ali Al-Gharbi", "قضاء علي الغربي"],
    ["maymouna", "Al-Maymouna", "قضاء الميمونة"],
    ["qalat_salih", "Qalat Salih", "قضاء قلعة صالح"],
    ["kahla", "Al-Kahla", "قضاء الكحلاء"],
    ["majar", "Al-Majar Al-Kabir", "قضاء المجر الكبير"],
  ],
  dhi_qar: [
    ["nasiriyah", "Nasiriyah", "قضاء الناصرية"],
    ["shatra", "Al-Shatra", "قضاء الشطرة"],
    ["rifai", "Al-Rifai", "قضاء الرفاعي"],
    ["suq_alshuyukh", "Suq Al-Shuyukh", "قضاء سوق الشيوخ"],
    ["chibayish", "Al-Chibayish", "قضاء الجبايش"],
  ],
  muthanna: [
    ["samawah", "Samawah", "قضاء السماوة"],
    ["rumaitha", "Al-Rumaitha", "قضاء الرميثة"],
    ["khidhir", "Al-Khidhir", "قضاء الخضر"],
    ["salman", "Al-Salman", "قضاء السلمان"],
  ],
  qadisiyyah: [
    ["diwaniya", "Al-Diwaniya", "قضاء الديوانية"],
    ["afak", "Afak", "قضاء عفك"],
    ["shamiya", "Al-Shamiya", "قضاء الشامية"],
    ["hamza", "Al-Hamza", "قضاء الحمزة"],
  ],
  halabja: [
    ["halabja_center", "Halabja Center", "قضاء مركز حلبجة"],
    ["khurmal", "Khurmal", "قضاء خورمال"],
    ["sirwan", "Sirwan", "قضاء سيروان"],
  ],
};

const EXTRA_SUBS = {
  hilla: [
    ["hilla_center", "Hilla Center", "ناحية مركز الحلة", 32.4637, 44.4197],
  ],
  mahawil: [["mahawil_center", "Mahawil Center", "ناحية مركز المحاويل", 32.655, 44.385]],
  musayab: [["musayab_center", "Musayab Center", "ناحية مركز المسيب", 32.778, 44.29]],
  hashimiya: [
    ["hashimiya_center", "Hashimiya Center", "ناحية مركز الهاشمية", 32.374, 44.665],
    ["shumali", "Al-Shumali", "ناحية الشوملي", 32.328, 44.918],
    ["madhatiyah", "Al-Madhatiyah", "ناحية المدحتية", 32.3964, 44.6536],
    ["qasim", "Al-Qasim", "ناحية القاسم", 32.3014, 44.6892],
    ["taleaa", "Al-Taleaa", "ناحية الطليعة", 32.35, 44.78],
  ],
};

function subdistrictsFor(districtId, districtNameAr, lat, lng) {
  const extra = EXTRA_SUBS[districtId];
  if (extra) return extra;
  return [[`${districtId}_center`, `${districtId} center`, `ناحية مركز ${districtNameAr.replace("قضاء ", "")}`, lat, lng]];
}

module.exports = { GOVERNORATES, DISTRICTS, subdistrictsFor };
