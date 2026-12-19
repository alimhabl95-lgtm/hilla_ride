# Production admin hosting — investigation maps (2026-12-18)

**Approved scope only:** failed-booking detail + maps; ride-history detail + OSM maps.  
**Not deployed:** Functions, Firestore rules, logging, mobile apps, production data changes.

## Deploy target

- **Site:** `hello-tiktok-57dc5-admin`
- **URL:** https://hello-tiktok-57dc5-admin.web.app
- **Project:** `hello-tiktok-57dc5`
- **Base commit:** `338380b` + isolated admin Dart changes (worktree `hilla_admin_maps_prod_deploy`, branch `tmp/admin-maps-prod-hosting`)

## Pre-deploy backup

Local artifact backup (previous live bundle):

- `tmp/prod-admin-hosting-backup-20261218/`  
  - `main.dart.js` (6,676,392 bytes)  
  - `index.html`, `flutter_bootstrap.js`, `version.json`

Post-deploy snapshot:

- `tmp/prod-admin-hosting-after-maps-20261218/main.dart.js` (6,681,966 bytes)

Deploy record: `tmp/prod-admin-maps-hosting-deploy-20261218.json`

## Isolation checks

- Build **without** `--dart-define=HILLA_STAGING=true` → production `firebase_options.dart`
- **Excluded** from bundle: admin cancel WIP, notification center, presence, staging QA strings
- **Only** `firebase deploy --only hosting:hello-tiktok-57dc5-admin`

## Read-only production verification (automated)

Fetched live `main.dart.js` after deploy; confirmed presence of:

- OpenStreetMap tile URL (`tile.openstreetmap.org`)
- UI strings: `Failure reason`, `Drivers notified`, `Recorded route from ride data`
- **Absent:** staging banner / `hilla-ride-stg` references, Google Maps API key placeholder from old trip map

### Manual production checks (read-only)

1. Sign in to production admin with your **existing** manager account.
2. **Failed bookings** — open a row → detail screen + map (or boundary-only message).
3. **Ride history** — open a trip → map tiles load; timestamps and driver notification counts visible.
4. Confirm other admin areas (pricing, drivers, live map) still load.

## Rollback

### Option A — Firebase Console (fastest)

1. [Firebase Hosting — hello-tiktok-57dc5-admin](https://console.firebase.google.com/project/hello-tiktok-57dc5/hosting/sites/hello-tiktok-57dc5-admin)
2. **Release history** → select the release **immediately before** 2026-12-18 investigation maps deploy → **Roll back**

### Option B — Redeploy backup files

```powershell
# From repo root, after restoring backup files into build/web_admin
firebase deploy --only hosting:hello-tiktok-57dc5-admin --project hello-tiktok-57dc5
```

Use files under `tmp/prod-admin-hosting-backup-20261218/` (copy into `build/web_admin` layout as needed).

### Option C — Rebuild from `338380b`

```powershell
cd C:\Users\Bi\Projects\hilla_admin_maps_prod_deploy
git checkout 338380b -- .
flutter build web --release -t lib/main_admin.dart -o build/web_admin --no-wasm-dry-run
firebase deploy --only hosting:hello-tiktok-57dc5-admin --project hello-tiktok-57dc5
```

**Blast radius:** Admin web static files only. Rider/driver apps, Functions, and Firestore data are unchanged.