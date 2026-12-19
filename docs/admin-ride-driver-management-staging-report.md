# Admin ride & driver management — staging verification (pre-production)

**Date:** 2026-12-17  
**Branch:** `release/1.1.5-219`  
**Staging project:** `hilla-ride-stg-209`  
**Production project:** `hello-tiktok-57dc5` (**not deployed**)  
**Mobile:** Android Build **222** and iOS Build **221** remain frozen (no rebuilds)

---

## 1. Root cause — `adminDriverCancellationAction` failure

| Environment | `adminDriverCancellationAction` | `adminCancelActiveRide` |
|-------------|----------------------------------|-------------------------|
| Local source (before fix) | Exported from `functions/index.js` | **Missing** from `functions/rides.js` / exports |
| Staging (before this work) | Present (Gen1) | Absent |
| Production (current) | **Absent** → client callable fails (not found) | Present as **orphaned** deploy (source was on `dev/admin-dashboard-redesign`, not this branch) |

**Failure mode:** production admin UI calls `adminDriverCancellationAction`, but the function was never deployed to `hello-tiktok-57dc5`. Staging already had it; production did not.

---

## 2. What was verified / repaired (staging only)

### Backend changes (minimum)

1. **`functions/driver_cancellation_admin.js`**
   - Refuse `suspend` / `restrict` while `hasActiveRide === true` (`driver_has_active_ride`)
   - Reject explicit `confirmed: false` on sensitive actions (UI confirm dialogs remain compatible when `confirmed` is omitted)
   - Audit writes go to canonical `adminAuditLogs`
   - Refund / waive remain single-shot via penalty status gate
   - Automatic penalties stay config-gated (`enabled` default false; staging still off)

2. **`functions/rides.js` + `functions/index.js`**
   - Restored **`adminCancelActiveRide`** (aligned with production orphan behavior + safety)
   - Permissions: `activeRides` **or** `rideHistory` (managers / assistants unchanged)
   - Reason required (≥3 chars); refuses settled rides (`earningsApplied` / `cashCollectedByDriver`)
   - Releases referral/campaign reservations; clears driver `hasActiveRide`; no wallet/commission/reward reversal
   - Writes `adminAuditLogs`

### Staging deploy executed

```text
firebase deploy --only functions:adminDriverCancellationAction,functions:adminCancelActiveRide --project hilla-ride-stg-209
```

- `adminCancelActiveRide` — **created** on staging  
- `adminDriverCancellationAction` — **updated** on staging  
- **No** production deploy  
- **No** pricing / campaign / auto-penalty activation  
- **No** mobile rebuild  

---

## 3. Regression results

### Unit tests (local)

| Suite | Result |
|-------|--------|
| `functions/test/driver_cancellation_admin.test.js` | **5/5 PASS** (reason, warn/restrict/suspend, active-ride guard, confirmed:false, refund once) |
| `functions/test/admin_cancel_active_ride.test.js` | **4/4 PASS** (reason, missing noop, settled refuse, cancel + free driver) |
| `functions/test/driver_cancellation_penalty.test.js` | **6/6 PASS** (auto-off default preserved) |
| `functions/test/ride_offline_sync.test.js` | **5/5 PASS** |

### Staging smoke (`scripts/admin_ride_driver_staging_smoke.js`)

Result file: `tmp/admin_ride_driver_staging_smoke_result.json` → **pass: true**

| Check | Result |
|-------|--------|
| `adminCancelActiveRide` missing id → `cancelled=false` | PASS |
| Seed stuck ride + admin cancel → `cancelled=true`, status `cancelled` | PASS |
| `adminDriverCancellationAction` warn | PASS |
| Suspend while `hasActiveRide` → `driver_has_active_ride` | PASS |
| Automatic penalties still off | PASS |

Synthetic smoke ride deleted after the run; driver `hasActiveRide` restored.

---

## 4. Exact production deployment scope (awaiting approval)

**Do not run until explicitly approved.**

```text
firebase deploy --only functions:adminDriverCancellationAction,functions:adminCancelActiveRide --project hello-tiktok-57dc5
```

| Function | Action | Why |
|----------|--------|-----|
| `adminDriverCancellationAction` | **Create** (currently missing) | Fixes admin cancellation / warn / restrict / suspend / refund UI |
| `adminCancelActiveRide` | **Update** (orphaned revision → this source) | Source restored; adds settled-ride guard + audit log |

**Out of scope / must not deploy with this change set**

- Entire `functions` tree / other dirty private-testing callables  
- Hosting, Firestore rules, pricing, campaigns, wallets  
- Automatic penalty enablement (`config.driverCancellationPenalty.enabled`)  
- Android 222 / iOS 221 binaries  
- Production data mutations  

**Compatibility:** callable contracts stay backward-compatible with published **1.1.3 / 1.1.4 / 1.1.5** clients (no new required fields; mobile apps frozen).

---

## 5. Rollback plan (production, if approved deploy later fails)

1. **`adminDriverCancellationAction`** (new on prod):  
   `firebase functions:delete adminDriverCancellationAction --project hello-tiktok-57dc5`  
   → restores pre-fix “function absent” state (admin cancellation panel unavailable again).

2. **`adminCancelActiveRide`** (update):  
   Redeploy the previous known-good revision from the production backup / prior container, **or** delete only if product accepts losing admin stuck-ride cancel until restored. Prefer revision rollback over delete because production already depends on this callable for orphan closeout.

3. Confirm automatic penalties remain `enabled: false`.  
4. No mobile rollback required (no mobile change).

---

## 6. Remaining gaps (not blocking this backend fix)

- Driver detail **block/unblock** still uses direct Firestore `setDriverBlocked` (no active-ride server guard on that path). Callable suspension path is guarded.  
- Admin ride detail UI has no in-screen cancel button; cancel is via callable / ops scripts (hosted admin can call `adminCancelActiveRide`).  
- Hosted admin web rebuild is optional and separate from mobile freeze.

---

## 7. Approval gate

Production deploy of the two functions above requires explicit approval. No live pricing change, no automatic penalty activation, and no production data edits are included in this plan.
