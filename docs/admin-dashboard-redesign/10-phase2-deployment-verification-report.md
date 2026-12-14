# Phase 2 deployment verification report

**Date (UTC):** 2026-12-14  
**Branch:** `dev/admin-dashboard-redesign` (commit after `7b8a322`)  
**Orphan ride `…IsWwmjSqD3`:** **not cancelled** (per management instruction).

## Pre-deploy safeguards verified (source)

| Requirement | Verification |
|-------------|----------------|
| 1.1.3 compatibility | No mobile binaries changed; ride terminal status remains `cancelled`; new fields are server-only / ignored by old clients. |
| Historical rewards | `rideAdminRewardApproved` treats missing `rewardApprovalStatus` as approved; no migration zeroing wallets or `completedRidesCount`. |
| Duplicate accrual | `rewardCountDelta` prevents double counter moves; **side effects** (loyalty / promotions / driver campaigns) run only when `becameApproved` (transition into approved). `rideRewardAccruals/{rideId}` idempotent marker. |
| Admin cancel finances | `adminCancelActiveRide` only cancels in-flight rides; no `earningsApplied`, wallet, or commission writes. |
| Backup | `09-pre-phase2-deploy-backup.json` — config + function versions before deploy. |
| Rollback | Per-function rollback in Console; Hosting version history for `hello-tiktok-57dc5-admin`; see `07-phase2-deployment-scope.md` §11. |

## Deployed (2026-12-14)

**Functions (create/update):**  
`adminUpdateAccountProfile`, `adminSetWalletBalance`, `adminReviewRides`, `adminResetRewardCounters`, `adminSetAccountAccess`, `adminSetRewardEligibility`, `adminSetWithdrawalFreeze`, `adminReviewRewardGrant`, `adminResetCompetitionProgress`, `adminCancelActiveRide`, **`submitWalletWithdrawalRequest`** (withdrawal freeze check).

**Not deployed:** broad function rollback, rules changes, campaign drivers, fare escalation triggers, mandatory update flags.

**Admin Hosting:** https://hello-tiktok-57dc5-admin.web.app (build from `lib/main_admin.dart`).

## Post-deploy integration smoke (`tmp/phase2_post_deploy_smoke.js`)

| Check | Result |
|-------|--------|
| Dedicated manager sign-in | OK |
| `lookupCustomerAccount` (+9647700000091) | HTTP 200 (1.1.3 lookup path) |
| `adminReviewRides` (empty ids) | HTTP 400 INVALID_ARGUMENT (deployed, not 404) |
| `adminCancelActiveRide` (nonexistent id) | HTTP 200, `cancelled: false` |
| Campaign master switch | Not enabled (`enabled` not true in snapshot) |

**Not run in this session:** full admin UI browser E2E; physical 1.1.3 device regression (management previously reported App Store 1.1.3 fresh install / registration / booking OK).

## Published 1.1.3 impact assessment

- Registration: `onPhoneAuthUserCreated` correction remains live (displayName wait).
- Booking / cancel UX: unchanged client; admin-only cancel uses same `cancelled` status.
- Rewards: new completions get `rewardApprovalStatus: pending` server-side; **legacy completed rides unaffected** until explicitly reviewed.

## Phase 3 handoff

Mobile stabilization continues on `dev/1.1.4-customer-campaigns` with **Build 200 preserved**; no new store/TestFlight build without explicit approval.