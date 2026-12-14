# Phase 2.6 — Administration deployment scope (approval required)

**Branch:** `dev/admin-dashboard-redesign`  
**Date:** 2026-12-14  
**Live today (already deployed):** `adminResetDriverPassword`, `adminUpdateUserPhone`, `lookupCustomerAccount`, `onPhoneAuthUserCreated` (corrected 17:01 UTC).  
**Admin Hosting:** closeout build promoted earlier; **does not** include account-control UI or ride/reward approval pages until next Hosting promote.

## New Cloud Functions (NOT yet deployed)

| Export | Purpose |
|--------|---------|
| `adminUpdateAccountProfile` | Whitelisted profile edits + audit |
| `adminSetWalletBalance` | Audited ledger adjustment to target balance |
| `adminReviewRides` | Approve/reject/exclude completed rides for rewards |
| `adminResetRewardCounters` | Reset `rewardEligibleRideCount` |
| `adminSetAccountAccess` | Suspend / block / restore |
| `adminSetRewardEligibility` | Reward eligibility flag |
| `adminSetWithdrawalFreeze` | `drivers.withdrawalsFrozen` |
| `adminReviewRewardGrant` | Approve/reject/recover promotion/reward grants |
| `adminResetCompetitionProgress` | Zero competition paid ride count |

## Existing functions modified in source (NOT fully deployed)

| Export | Change |
|--------|--------|
| `submitWalletWithdrawalRequest` | Honor `withdrawalsFrozen` on driver (needs redeploy of this function only) |

## Configuration changes

- None required for account-control rollout.
- Campaign master `config/config/promotionalCampaigns.enabled`: **keep false**.
- Fare escalation: **keep off**.

## Firestore indexes

- No new composite indexes identified for account-control callables (point reads/writes by id).
- Ride approval UI queries `rides` `status==completed` `orderBy createdAt` — confirm existing index in production (already used by admin).

## Security rules

- **No rule deploy** required for account-control (Admin SDK + callable auth).
- Campaign/rules changes remain **out of scope** until separate approval.

## Backward compatibility

- Published 1.1.3 mobile: **unchanged**; no new client requirements.
- Ride approval enforcement for **new** reward logic must be **server-side** in scheduled grant functions — verify those paths respect `rewardApprovalStatus` before issuing (audit during integration tests; may require additional **approved** function deploys beyond this list).

## Operating cost

- Negligible incremental: nine HTTPS callables, low volume admin traffic.

## Rollback

1. Redeploy previous `functions/index.js` revision for affected exports only (function-level rollback in Console).
2. Re-promote prior `build/web_admin` Hosting version.
3. Do not revert `onPhoneAuthUserCreated` correction unless signup regression is confirmed.

## Hosting promote (after function smoke)

```text
flutter build web --target lib/main_admin.dart -o build/web_admin
firebase deploy --only hosting:hello-tiktok-57dc5-admin
```

## Suggested approved deploy command (functions only)

```text
firebase deploy --only functions:adminUpdateAccountProfile,functions:adminSetWalletBalance,functions:adminReviewRides,functions:adminResetRewardCounters,functions:adminSetAccountAccess,functions:adminSetRewardEligibility,functions:adminSetWithdrawalFreeze,functions:adminReviewRewardGrant,functions:adminResetCompetitionProgress,functions:submitWalletWithdrawalRequest
```

Wait for management approval before running.