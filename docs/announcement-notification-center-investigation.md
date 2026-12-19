# Announcement / notification center — investigation (19 Dec 2026)

**Symptom:** Drivers received the New Year **competition** push on production, but could not find or reopen the announcement in the app.

**Scope of this note:** Read-only analysis. **No integration or deploy** until you approve a separate scope.

---

## What production backends do today

When admin **publishes** a competition (`functions/competitions.js`):

1. **`notifyAudience`** sends FCM with data: `{ type: "admin_broadcast", audience }` only — **no `announcementId` or `competitionId`**.
2. **After** the push, Firestore gets a new `announcements` document (`.add()`), with `competitionId` set on the doc.

So the push cannot deep-link to a stable announcement id, and competition id is missing from the payload.

Winner notifications use `{ type: "admin_broadcast", audience, competitionId }` — still no `announcementId`.

---

## What published mobile builds (~222–224) include

Compared to release baseline `338380b` / store **223–224** presence builds:

| Capability | In published-style baseline | In local WIP (not approved for 225) |
|------------|----------------------------|--------------------------------------|
| Bell / inbox entry (`AnnouncementIconButton` in `app_shell`) | **Yes** | Yes (tooltip → notifications center title) |
| Inbox list | **`watchAnnouncements` — live items only** (`isLiveAt`) | **`watchDriverInbox` / `watchCustomerInbox`** — includes expired/upcoming |
| Detail screen (prizes, rules, dates, images) | **No** — list only, no `AnnouncementDetailScreen` | **Yes** + `CompetitionPublic` fetch |
| Tap push → open detail/inbox | **No** — shows heads-up only; **no** `AnnouncementNavigation` | **Yes** — `openFromRemoteData` / payload `announcement:…` |
| Unread badge | Yes (live-only set) | Yes (full inbox) |
| Firestore `competitions` read for drivers/customers | Rules need `audienceKey: driver_visible` / `customer_visible` (set on publish in functions) | Same rules; detail screen depends on client |

**Likely user experience on yesterday’s builds:**

- Push arrives, but **tap does not open** announcement or competition detail.
- Inbox (bell) only lists **currently live** announcements; if the item is **upcoming**, **expired**, or **filtered by title/live rules**, the list looks **empty**.
- Driver **dashboard carousel** also uses **live-only** queries — not a full history.
- Side menu **“Announcements”** on Android driver still goes to the same **live-only** list.

---

## Root causes (ranked)

1. **FCM data gap** on competition publish — no `competitionId` / `announcementId` (backend).
2. **Ordering** — announcement doc created **after** push, so id could not be in the push without reordering (backend).
3. **Client inbox** on store builds filters **live-only**, not “all admin messages” (mobile).
4. **No detail / reopen UX** on store builds (mobile).

---

## Can this ship in Build 225 safely?

| Concern | Assessment |
|---------|------------|
| Background location / presence | **Low risk** if changes stay in announcement + notification navigation layers (no native presence edits). |
| Ride request sound / FCM | **Low–medium** — touch `notification_service.dart` carefully; regression-test ride + chat channels after any merge. |
| Driver-only mandatory updates | **Keep isolated** — do **not** mix gate logic with announcement changes in the same commit without retest. |

**Recommendation:**

- **Build 225 internal RC** should stay **presence + driver-only update gate only** (current approved scope).
- Ship **notification center + backend FCM ids** as a **follow-up build (226+)** or a approved add-on after you sign off scope, plus:
  - Backend: include `competitionId` and `announcementId` on publish (create announcement first, then notify).
  - Optional: deploy functions only (no global min changes).
  - Mobile: merge WIP files (`announcement_detail_screen`, `announcement_navigation`, inbox streams, push tap handling).
  - QA: push tap → detail; inbox shows expired NY offer; unread counts; competition prizes/rules/dates.

---

## Files involved (for future approval)

**Mobile (WIP in working tree):**  
`lib/core/services/announcement_service.dart`, `notification_service.dart`,  
`lib/features/shared/screens/announcements_screen.dart`, `announcement_detail_screen.dart`,  
`lib/features/shared/navigation/announcement_navigation.dart`,  
`lib/features/shared/widgets/announcement_icon_button.dart`,  
`lib/core/models/competition_public.dart`,  
`test/announcement_notification_center_test.dart`

**Backend (production today, no deploy proposed):**  
`functions/competitions.js` — `notifyAudience` payload; publish flow order.

**No production deploy, no admin deploy, no store release** performed as part of this investigation.