# Production deploy — iOS ride offer APNs sound (17 Dec 2026)

**Project:** `hello-tiktok-57dc5`  
**Function updated:** `onRideUpdated` **v51 → v52** (`2026-12-17T17:38:06Z`)  
**Mobile:** Android **222** / iOS **221** — **not rebuilt**  
**Source used:** clean copy of live production v51 (`tmp/prod-deploy-private-testing`), **not** the unfinished branch `functions/`

---

## Change

In `sendToToken` (only path used by `sendDriverRideOffer` for `type: "ride_matched"`):

| Notification | iOS `aps.sound` |
|--------------|-----------------|
| Driver ride offer (`ride_matched`) | **`ride_request.wav`** |
| Everything else (customer, chat, wallet, admin, …) | **`default`** (unchanged) |

Android unchanged: driver offers remain **data-only** (local channel / native overlay).  
Duplicate playback: client already skips local iOS sound when the APNs alert is present (`notification_service.dart` background early-return for iOS `ride_matched`; foreground uses `playInAppSound: false`). Server still uses `claimRideOfferNotification` so the same offer is not sent twice.  
Older apps without `ride_request.wav` in the bundle: iOS falls back to the system default sound.

---

## Deploy command (executed)

```text
firebase deploy --config tmp/firebase.prod-apns-sound.json --project hello-tiktok-57dc5 --only functions:onRideUpdated --non-interactive
```

Only `onRideUpdated` was updated today (confirmed via Cloud Functions list filter on updateTime).

---

## Backup / rollback

Folder: `tmp/prod-backup-apns-sound-20261217-173435/`

| Artifact | Purpose |
|----------|---------|
| `onRideUpdated-v51-index.js` | Exact pre-change index (sound = `default`) |
| `onRideUpdated-live-metadata.json` | v51 metadata before deploy |
| `onRideUpdated-post-deploy-metadata.json` | v52 after deploy |
| `onRideUpdated-v52-index.js` | Patched source that was deployed |
| `ROLLBACK.md` | Step-by-step restore |

**Rollback (restores `default` sound):**

```powershell
Copy-Item tmp\prod-backup-apns-sound-20261217-173435\onRideUpdated-v51-index.js tmp\prod-deploy-apns-sound\index.js -Force
firebase deploy --config tmp/firebase.prod-apns-sound.json --project hello-tiktok-57dc5 --only functions:onRideUpdated --non-interactive
```

---

## Verification

### Remote (completed)

- Patch unit check: `tmp/verify_apns_sound_patch.js` → **PASS** (diff surface = sound block only)
- Deployed function: **`onRideUpdated` v52** only
- Archived patched index confirms `rideOffer ? "ride_request.wav" : "default"` and no bare `const apnsSound = "default"`

### Device / FCM (iOS Build 221)

Online iOS driver tail `WPmsP2` (Build **221**) received **3 consecutive** live FCM alerts with `aps.sound = ride_request.wav` and `type = ride_matched`.

| Probe | Dry-run | Live send |
|-------|---------|-----------|
| 1 | PASS | PASS (`ok`) |
| 2 | PASS | PASS (`ok`) |
| 3 | PASS | PASS (`ok`) |

Result file: `tmp/apns_sound_fcm_probe_result.json`  
Please confirm on-device: locked screen and another-app foreground each heard **one** custom tone (no double playback). FCM acceptance is verified; human ear confirmation of lock-state / multi-app context is on the handset.

---

## Preserved (not redeployed)

Dispatch (`assignNearestDriver`, `onRideDispatchSync`), GPS, pricing, wallets, rewards, customer/chat notification paths, Android notification behavior, and all other Cloud Functions besides `onRideUpdated`.
