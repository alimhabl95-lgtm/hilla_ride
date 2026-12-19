# Public update candidate: notification center + customer home (1.1.6 build 226)

Branch: `release/public-inbox-presence` (from `dev/driver-background-presence`).

**Not deployed:** no production Firebase, no Play/App Store release, no mandatory minimum bumps, and **no** driver-only update enforcement (`decideDriverAppUpdate` stays off the client; `driverUpdateEnforcementEnabled` must remain false in prod until a later approved release).

## Included

| Item | Notes |
|------|--------|
| Driver background presence | Unchanged from presence foundation |
| Notification center | Inbox, unread badge, detail (terms/dates/images), bell for customers & drivers |
| Push → announcement | Backend writes `announcements` **before** FCM; payload includes `announcementId` (+ `competitionId` for competitions) |
| Customer home greeting | First name from profile `name`, e.g. AR `مرحباً بك يا {name}` |
| Home promotions | Existing `CustomerDashboardAdsBar` + commercial surfaces; active-trip CTA unchanged |
| Competition privacy | `CompetitionPublic` only — no ranks or participant lists in the app |

## Backend (deploy only after approval)

Staging project: `hilla-ride-stg-209`. Production `hello-tiktok-57dc5` — **read-only** until explicit sign-off.

Functions touched (announcement ordering + FCM data only):

- `functions/index.js` — `sendBroadcast`
- `functions/competitions.js` — competition publish announcement + `notifyAudience`

## Startup (build 226)

- Static logo splash via `StartupSurface` (`assets/images/app_logo.png`) — no animated intro delay.
- `WelcomeSplashGate` does not block the widget tree; auth, update gate, and session checks unchanged.

## Builds

- **Version:** `1.1.6+226` (`pubspec.yaml`)
- **Codemagic (manual start):** staging `hello-tuk-tuk-flutter-*-staging-226-inbox`; production artifacts `hello-tuk-tuk-flutter-android-release-226`, `hello-tuk-tuk-flutter-ios-release-226-internal`
- **Final report:** `docs/build-226-final-report.md`
- **iOS 224 TestFlight RC** on production Firebase is unchanged; do not rebuild 224 for store candidate unless approved.

## Physical device + regression checklist

Run on **staging** builds after Codemagic artifacts are installed.

### Customers

1. Home shows personalized greeting after profile name is set.
2. Booking flow, active ride banner, and book button still usable with ads carousel visible.
3. Bell → inbox: unread count, open admin + promo items, images and detail sections.
4. Admin broadcast push (after staging functions deploy): tap opens correct detail; item remains in inbox.
5. Competition publish push: opens competition terms/dates; no leaderboard or other users’ names.

### Drivers

1. Presence: go online, background app, confirm dispatch still sees driver when policy allows.
2. Bell inbox + push tap same as customer checks (driver audience).

### Explicitly out of scope (must not change)

Ride dispatch, pricing, GPS eligibility, wallets, commissions.

## Unit tests (CI / local)

```bash
flutter test test/announcement_notification_center_test.dart test/driver_presence_ready_test.dart
```