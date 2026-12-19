# Staging notification center QA — Build 226

**Firebase:** `hilla-ride-stg-209` only (functions `sendBroadcast` + `saveCompetition` deployed with announcement-before-push).

## Test accounts (staging)

| Role | Phone | Password |
|------|-------|----------|
| Manager / admin | `7700000209` | `Staging209Hilla!` |
| Customer A | `7700002151` | *(use staging OTP / known test password on file)* |
| Customer B | `7700002152` | same |
| Driver A | `7700002154` | `Staging215Test!` |
| Driver B | `7700002153` | `Staging215Test!` |

Install **`hilla-staging-1.1.6-226.apk`** or staging IPA from Codemagic (`hello-tuk-tuk-flutter-*-staging-226-inbox`).

## Automated verification (done in CI / local)

- `test/announcement_notification_center_test.dart` — models, expiry, `CompetitionPublic` privacy
- Staging functions deploy: `sendBroadcast`, `saveCompetition` on `hilla-ride-stg-209`

## Physical device matrix (required)

### Customers (2151 / 2152)

1. **Cold start** — static logo splash only; home/greeting within a few seconds (no 3.4s animation).
2. **Bell** — unread badge increases when admin sends broadcast (manager console → notifications).
3. **Push tap** — opens correct announcement detail (image, terms, dates if set).
4. **Inbox** — item remains after dismissing push; mark-read clears badge.
5. **Home** — `CustomerDashboardAdsBar` visible; book button and active-ride banner still usable.

### Drivers (2154 / 2153)

1. **Cold start** — no crash (compare to iOS 224 failure device if available).
2. **Go online** — background app 5–10 min; confirm `lastSeenAt` / GPS on staging driver doc.
3. **Bell + push** — same announcement flows as customer (driver audience).

### Manager (209)

1. Send **broadcast** to customers and drivers separately; confirm `announcements` doc exists **before** push (Firestore console).
2. Publish **competition** with announce; push payload includes `competitionId` + `announcementId`.

## iOS 224 crash follow-up

On any device that crashed on **224** launch:

1. Install **226** over 224 (do not delete app).
2. Repeat cold launch ×3, kill from switcher, relaunch.
3. If crash persists, export **Settings → Privacy → Analytics → Analytics Data** entry for Hello Tuk-Tuk and attach symbolicated trace from Xcode Organizer.

## Out of scope for this QA pass

Production Firebase, Play/App Store publish, mandatory minimum bumps, driver-only forced update.