# Phase 2 — Deployment approval report (updated 2026-12-14)

**Branch:** `dev/admin-dashboard-redesign`  
**Checkpoint:** `361f2b4` (recovery tag: keep branch pointer; newer commits stack on top)  
**Status:** **Source complete — production deploy withheld pending management approval.**

Published **1.1.3** (Android 190 / iOS 189) binaries are unchanged. **Phase 1** correction `onPhoneAuthUserCreated` is **live** (2026-12-14T17:01:49Z).

---

## 1. New Cloud Functions (deploy together after approval)

| Function | Purpose |
|----------|---------|
| `adminUpdateAccountProfile` | Whitelisted profile edits + audit |
| `adminSetWalletBalance` | Audited ledger delta to reach target balance (never raw overwrite) |
| `adminReviewRides` | Approve / reject / exclude / restore completed rides; updates `rewardEligibleRideCount`; on **approve**, accrues loyalty + runs promotion/reward evaluation |
| `adminResetRewardCounters` | Reset `rewardEligibleRideCount` with audit |
| `adminSetAccountAccess` | Suspend / block / restore account |
| `adminSetRewardEligibility` | Reward eligibility flag |
| `adminSetWithdrawalFreeze` | `drivers.withdrawalsFrozen` |
| `adminReviewRewardGrant` | Approve / reject / recover wallet promotion grants |
| `adminResetCompetitionProgress` | Zero competition `paidRideCount` |
| `adminCancelActiveRide` | Admin cancel active ride (`status: cancelled`), audit fields, notifications, dispatch cleanup |

## 2. Modified Cloud Functions

| Function | Change |
|----------|--------|
| `submitWalletWithdrawalRequest` | Honour `drivers.withdrawalsFrozen` |
| `onRideUpdated` (trigger) | Driver campaign `tripIncrement` only when `rideAdminRewardApproved(ride)` |
| `deleteUserAccount` / `deleteMyAccount` | `cancelActiveRidesForUser` before profile deletion |
| Ride completion (in `rides.js` / `confirmCash` path) | Set `rewardApprovalStatus: pending`; defer loyalty paid-ride accrual until admin approve |
| `promotions.js` / `rewards.js` | Server-side reward eligibility enforcement (see §4) |

**Already live (no redeploy required unless rollback):** `adminResetDriverPassword`, `adminUpdateUserPhone`, `lookupCustomerAccount`, `onPhoneAuthUserCreated` (corrected).

## 3. Firestore data model (no mandatory migration)

| Field | Collection | Purpose |
|-------|------------|---------|
| `rewardApprovalStatus` | `rides` | `pending` on new completions; `approved` / `rejected` / `excluded` / `restored→pending` via admin |
| `rewardEligibleRideCount` | `users` | Approved rides only; unset = legacy grandfather for eligibility rules |
| `rideRewardAccruals/{rideId}` | new | Idempotent loyalty accrual after approve |
| `adminCancelSource`, `adminCancelledBy` | `rides` | Administrative cancellation metadata (`cancelledBy: admin`) |

**Indexes:** No new composites required beyond existing `rides` status/`createdAt` queries used by admin UI.

## 4. Reward-system migration strategy

- **Operational:** `completedRidesCount` still increments on every completed ride (unchanged for stats and 1.1.3 clients).
- **Reward eligibility:** New completions → `rewardApprovalStatus: pending` → **no** promotion progress, **no** driver campaign trip increment, **no** loyalty cycle accrual until **`adminReviewRides` → approved**.
- **Grandfather:** Rides **without** `rewardApprovalStatus` are treated as **approved** for counting (no retroactive clawback).
- **Profiles:** Until `rewardEligibleRideCount` is set (e.g. after first admin review or counter reset), eligibility rules use `completedRidesCount` for legacy users only.
- **Grants:** Existing `rewards.js` pending-until-admin for wallet grants remains; ride-based paths now gated in `rideCountsTowardReward` + deferred accrual on approve.
- **1.1.3 bypass:** Enforcement is **server-side**; published app cannot approve its own rides or force grant issuance.

## 5. Security rules

**No Firestore rules deploy** required for this scope (Admin SDK + callable auth). Campaign rule changes remain **out of scope**.

## 6. Admin Hosting

Rebuild `build/web_admin` from `lib/main_admin.dart` after function smoke, then promote **only** `hello-tiktok-57dc5-admin`. Includes account-control panel, ride/reward approvals, fraud monitor, **admin ride cancel** on trip detail.

## 7. Backward compatibility

| Area | Assessment |
|------|------------|
| Mobile 1.1.3 | No new client fields required; `cancelled` status unchanged |
| Wallets / rides in progress | Admin cancel uses existing terminal status |
| Historical rewards | Not revoked automatically |
| New rides after deploy | Rewards / loyalty accrual delayed until admin approve |

## 8. Operating cost

Negligible: low-volume admin HTTPS callables + one Auth trigger already live.

## 9. Integration & test results

| Layer | Result |
|-------|--------|
| Unit | `reward_eligibility`, `admin_account_control`, `promotions` — **24/24 pass** (`node --test functions/test/...`) |
| Read-only integration | `tmp/phase2_integration_readonly.js` — confirms account-control callables **not yet deployed**; `onPhoneAuthUserCreated` live; sample `pending` rides exist post-enforcement source |
| Production callable smoke | **Not run** (requires deploy + admin Auth test account) |
| Admin UI E2E in browser | **Not run** (Hosting promote after approval) |
| Physical mobile 1.1.3 regression | **Not run this session** (run after function smoke) |

## 10. Known limitations

- Referral progress and competition `paidRideCount` may still reference operational counts in edge paths — verify in smoke after deploy.
- Until functions deploy, **pending** `rewardApprovalStatus` in data (if any test rides) only affects behavior after backend is live.
- Orphan ride `…IsWwmjSqD3` (driver profile missing) documented in `08-orphan-ride-investigation.md` — cleanup pending management approval.
- Integration tests against **emulator** not wired in CI; use dedicated test accounts post-deploy.

## 11. Rollback

1. Function-level rollback in Firebase Console per export (keep `onPhoneAuthUserCreated` correction unless signup regression).
2. Re-promote previous `web_admin` Hosting version.
3. Kill-switch signup backfill: `SIGNUP_AUTH_BACKFILL_ENABLED=false` on `onPhoneAuthUserCreated`.
4. Do not delete `users` or ride history.

## 12. Suggested deploy command (after approval)

```text
firebase deploy --only functions:adminUpdateAccountProfile,functions:adminSetWalletBalance,functions:adminReviewRides,functions:adminResetRewardCounters,functions:adminSetAccountAccess,functions:adminSetRewardEligibility,functions:adminSetWithdrawalFreeze,functions:adminReviewRewardGrant,functions:adminResetCompetitionProgress,functions:adminCancelActiveRide,functions:submitWalletWithdrawalRequest --project hello-tiktok-57dc5
```

Then: dedicated test-account smoke → 1.1.3 registration/booking check → Admin Hosting promote → full admin UI verification.

**Do not deploy** until management explicitly approves this list.