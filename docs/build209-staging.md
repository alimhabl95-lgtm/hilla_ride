# Build 209 isolated staging — admin and backend

**Date:** 15 Dec 2026  
**Production project:** `hello-tiktok-57dc5` — **untouched** (no functions, rules, hosting, prices, campaigns, or mandatory updates).  
**Staging project:** `hilla-ride-stg-209` — separate Auth/Firestore/Hosting.  
**App version:** `1.1.4+209` (distance = live `getDrivingRoute` without `purpose:fare`).

## Admin staging link

**https://hilla-ride-stg-209.web.app**

Teal header: «لوحة الإدارة التجريبية · بناء 209 · ليست بيانات الإنتاج». Sidebar, pricing, campaigns and updates match the Arabic guide; those pages write Firestore and keep confirmation gates.

| Item | Staging | Production |
| --- | --- | --- |
| Project | `hilla-ride-stg-209` | `hello-tiktok-57dc5` |
| Admin UI | https://hilla-ride-stg-209.web.app | https://hello-tiktok-57dc5-admin.web.app (older UI, live data) |
| Firestore | empty except seeded staging docs | live riders/fares |
| Cloud Functions | **not deployed** (Auth only; no staging functions) | live 1.1.3 callables |
| Campaigns master | `config/promotionalCampaigns.enabled = false` | unchanged |
| Mandatory update | `config/app` modes `off` | unchanged |

Staging Auth is enabled on `hilla-ride-stg-209` only (Blaze linked to the isolated project so Identity Toolkit can start). Production billing settings were not otherwise changed.

Sign in on https://hilla-ride-stg-209.web.app with phone **7700000209** and password **Staging209Hilla!**

Do not use production admin credentials on this project.

## What was verified

All of the following used **fixtures / pure functions / staging Firestore**. None wrote production.

### 1. Eight directional inter-area tables

Seeded only on staging:

| Origin | Destination | Staging fare (IQD) | Doc |
| --- | --- | ---: | --- |
| shumali | madhatiyah | 7100 | `config/cross_area_pricing_shumali_to_madhatiyah` |
| madhatiyah | shumali | 7200 | `config/cross_area_pricing_madhatiyah_to_shumali` |
| madhatiyah | hashimiya_center | 7300 | `config/cross_area_pricing_madhatiyah_to_hashimiya_center` |
| hashimiya_center | madhatiyah | 7400 | `config/cross_area_pricing_hashimiya_center_to_madhatiyah` |
| madhatiyah | qasim | 7500 | `config/cross_area_pricing_madhatiyah_to_qasim` |
| qasim | madhatiyah | 7600 | `config/cross_area_pricing_qasim_to_madhatiyah` |
| hashimiya_center | qasim | 7700 | `config/cross_area_pricing_hashimiya_center_to_qasim` |
| qasim | hashimiya_center | 7800 | `config/cross_area_pricing_qasim_to_hashimiya_center` |

`test/build209_staging_verification_test.dart` plus the pricing/campaign/update/offline suites: **37 Dart tests passed**. Reverse docs differ; customer quote = driver original fare = cash total; 10% commission splits once (`platform + driver = fare`). Distance path is unchanged (brackets convert road km only). Staging Firestore holds independent fares 7100–7800. Production `hello-tiktok-57dc5` has **no** `cross_area_pricing_{origin}_to_{destination}` docs.

### 2. Offline ride sync and cancel conflicts

Dart `test/ride_offline_sync_test.dart` + JS `functions/test/ride_offline_sync.test.js` (5 passed) + `functions/test/staging_financial_safety.test.js` (4 passed):

- Ordered arrived → start → complete → cash.  
- Restart and reconnect flush the same batch once.  
- Cancel without a completion report rejects driver catch-up.  
- Customer-reported completion allows one later cash apply; `earningsApplied` makes a second cash a noop.

Cloud Function `syncDriverRideActions` is in source only until you approve a **staging** functions deploy (needs Blaze on `hilla-ride-stg-209`) and, separately, a production functions deploy.

### 3. Promotional campaigns

Master switch off on staging. Area mismatch, disabled switch, and remaining-budget < discount all refuse a reservation. Driver settlement uses the **original** fare; customer pays original − cap; company covers the cap. Stacking stays off.

### 4. Mandatory updates vs published 1.1.3

Staging `config/app` has Android/iOS modes `off` and both store flags false. `decideAppUpdate` for builds 189, 190, and 209 is quiet. `canActivateMandatoryUpdate` is false until both stores are confirmed.

## Deploy / rollback (staging only)

Deploy admin + rules (never production):

```
powershell -File scripts/deploy_staging.ps1
```

That script hard-fails if the project id is `hello-tiktok-57dc5`.

| Action | How |
| --- | --- |
| Update staging admin UI | `scripts/deploy_staging.ps1` |
| Reset staging data | `node scripts/seed_staging.js` (staging project only) |
| Remove staging | Firebase Console → delete project `hilla-ride-stg-209` |
| Production rollback | **Not applicable** — production was not deployed |

Do **not** run `scripts/deploy_web.ps1` (that targets production hosting).

## Android APK

Physical-test APK stays **production Firebase** (`hello-tiktok-57dc5`) at `1.1.4+209` (no `HILLA_STAGING` define) so live distance/booking match published 1.1.3. It does not write staging data. Offline CF sync will not hit production until you approve a functions deploy.

| Item | Value |
| --- | --- |
| File | `C:\Users\Bi\Desktop\hilla_ride_candidate_209\hilla_ride_1.1.4_209.apk` |
| Size | 67.9 MB (71,159,527 bytes) |
| SHA-256 | `2E1DE45D661B758AD60DABF9EF214C23287EC709A2459290B0B9A55D0F18E691` |
| Version | `1.1.4+209` |

## Not done (needs a later approval)

- Production functions / rules / admin hosting  
- Blaze + functions on staging  
- Campaign activation  
- Mandatory update  
- Live pricing edits  
- iOS build / store submit  
