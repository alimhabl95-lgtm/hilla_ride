# Production baseline — 2026-12-14 (feature freeze)

**Published apps (unchanged):** Android 1.1.3 build 190, iOS 1.1.3 build 189.

## Cloud Functions updated today

| Function | Update time (UTC) | Notes |
|----------|-------------------|--------|
| `onPhoneAuthUserCreated` | 2026-12-14T17:01:49Z | **Correction deployed:** wait up to 20s for Auth `displayName` before writing `users/{uid}`; skip write if still empty (client owns profile). |
| `adminResetDriverPassword` | 2026-12-14T15:31:01Z | Unchanged since prior smoke. |
| `adminUpdateUserPhone` | 2026-12-14T15:31:11Z | Unchanged since prior smoke. |
| `lookupCustomerAccount` | 2026-12-14T15:47:25Z | Rate limits only; read-only lookup. |

## Prior production signup backfill

| Function | Update time (UTC) |
|----------|-------------------|
| `onPhoneAuthUserCreated` (pre-fix) | 2026-12-12T11:57:24Z |
| `ensurePhoneSignupProfile` | 2026-12-12T11:25:59Z |

## Rollback — `onPhoneAuthUserCreated`

1. Redeploy previous revision from Firebase Console → Functions → `onPhoneAuthUserCreated` → **Rollback**, or redeploy commit before displayName wait from `functions/signup_auth_backfill.js`.
2. Emergency kill switch: set env `SIGNUP_AUTH_BACKFILL_ENABLED=false` on the function (disables all backfill writes).
3. Do **not** delete customer `users` documents.

## Flags left off

- Promotional campaigns master switch: off.
- Fare escalation: off.
- Maintenance / mandatory updates: off.

## Management verification (2026-12-14)

Physical App Store 1.1.3: fresh install, new registration, booking — **reported successful** by management.

## Automated verification (2026-12-14)

- `node --test functions/test/signup_auth_backfill.test.js` — 5/5 pass (repo: `hilla_ride/functions`).
- Deploy: `firebase deploy --only functions:onPhoneAuthUserCreated` — success.