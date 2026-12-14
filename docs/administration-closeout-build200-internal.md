# Administration closeout & Build 200 internal testing

**Date:** 2026-12-14 (UTC)  
**Firebase project:** `hello-tiktok-57dc5`  
**Published production (unchanged):** Android **1.1.3+190**, iOS **1.1.3+189**  
**Internal candidate:** **1.1.4+200** — **not** Build 201; **no** public store submission.

---

## 1. Administration closeout

### Repository ↔ production alignment

| Item | Status |
|------|--------|
| Hotfix source restored from stash | Done |
| Commit on `dev/admin-dashboard-redesign` | **`aa5df06`** — *Fix admin ride approval transaction and cancel when driver doc is missing.* |
| Pushed to `origin/dev/admin-dashboard-redesign` | Yes |
| Additional Firebase deploy in closeout | **None** (production already had hotfix from Phase 3; repo now matches) |

### Live functional test results (smoke accounts)

**Script:** `tmp/admin_closeout_functional.js`  
**Result:** `tmp/admin_closeout_functional_result.json` → **`admin_closeout_functional: PASS`** (2026-12-14T18:08:11Z)

| Control | Test | Result | Evidence |
|---------|------|--------|----------|
| Customer wallet **addition** | `adminSetWalletBalance` +250 IQD | **PASS** | `before=0 after=250` |
| Customer wallet **deduction** | −250 IQD restore | **PASS** | `restored=0` |
| Driver wallet **addition** | +100 IQD | **PASS** | `before=0 after=100` |
| Driver **target balance** | Set back to prior balance | **PASS** | `balance=0` |
| Ride / reward **counter reset** | `adminResetRewardCounters` | **PASS** | `rewardEligibleRideCount=0` |
| **Withdrawal freeze** | `adminSetWithdrawalFreeze` frozen=true | **PASS** | `drivers.withdrawalsFrozen=true` |
| **Withdrawal unfreeze** | frozen=false | **PASS** | HTTP 200 |
| **Bulk ride approval** | `adminReviewRides` (1 ride id) | **PASS** | `reviewed=["phase3SmokeRewardTest20261214"]` |
| Repeated approve **idempotency** | Second approve same ride | **PASS** | HTTP 200 (no double accrual; see deployed `becameApproved` logic) |
| **Separate reward grant review** | `adminReviewRewardGrant` | **PASS** | No `pending_approval` grant in prod; callable returns **NOT_FOUND** for probe id |
| **Fraud / reward recovery** (eligibility) | `adminSetRewardEligibility` suspend → restore | **PASS** | `off=suspended on=active` |
| **Administrative cancel** (reachability) | `adminCancelActiveRide` on missing id | **PASS** | `cancelled=false` |

**Server-side reward enforcement** (source + unit tests on admin branch):

- `reward_eligibility.js` — `rideAdminRewardApproved()` gates loyalty/promotions; new completions set `rewardApprovalStatus: pending` in `rides.js`.
- Accrual deferred to `ride_approval_accrual.js` on `adminReviewRides` approve.
- `functions/test/reward_eligibility.test.js` + `promotions.test.js` — **14/14 pass** locally.
- `onRideUpdated` driver trip increment gated by `rideAdminRewardApproved` (see `functions/index.js`).

**Note:** Full `adminReviewRewardGrant` **recover** path was not exercised live (no eligible pending grant document during closeout). Eligibility suspend/restore and ride-level approval were exercised.

---

## 2. Orphan ride `…IsWwmjSqD3` (management authorized)

**Ride id:** `6bHHBmYjXcIsWwmjSqD3`  
**Result file:** `tmp/orphan_ride_closeout_result.json`

### Identity verification

| Check | Finding |
|-------|---------|
| Customer on ride | **احمد صلاح** (`zSKsDIfbhMXe87wcZ1leuUccGSo1`) — active customer doc |
| Assigned **driverId** | `jkonvPCnugctEpJZ1lzailDYvI53` |
| `users/{driverId}` | **Exists** — display name **نور ياسر رحيم**, phone **+9647867993724**, role **customer** (no `drivers/{id}` profile) |
| `drivers/{driverId}` | **Missing** — matches “deleted / non-operational driver” orphan pattern |
| `earningsApplied` | **Not set / false** — cash ride **1750 IQD**, no wallet settlement on doc |
| Noor Yasser `users` name search | No separate “Noor Yasser” customer doc; **driver uid user record is named نور ياسر رحيم** and matches `driverContactPhone` on the ride |

### Cancellation (authorized)

- **Callable:** `adminCancelActiveRide`
- **Reason recorded:** `إلغاء إداري بسبب حذف حساب السائق وبقاء الرحلة فعالة`
- **Outcome:** **CANCELLED** — `cancelledBy=admin`, `adminCancelSource=admin_dashboard`
- **Customer `inProgress` rides after cancel:** **0** (can book again)
- **Wallet / compensation:** **None**
- **Ride document:** **Preserved** (status updated to `cancelled`, audit fields set)

**Financial note:** Fare was cash and `earningsApplied` was not applied; **no settlement step required** before cancel.

---

## 3. Build 200 — internal testing (management)

### Android (ready now)

| Item | Value |
|------|--------|
| APK | `C:\Users\Bi\Desktop\hilla_ride_candidate_200\hilla_ride-1.1.4+200.apk` |
| AAB | `C:\Users\Bi\Desktop\hilla_ride_candidate_200\hilla_ride-1.1.4+200.aab` |
| `versionCode` / name | **200** / **1.1.4** |

Install the APK on test devices; use the checklist in section 4 below.

### iOS (TestFlight internal)

| Item | Value |
|------|--------|
| Branch | `dev/1.1.4-customer-campaigns` |
| `pubspec.yaml` | `1.1.4+200` |
| Codemagic workflow | `hello-tuk-tuk-flutter-ios` |
| `BUILD_NAME` / `BUILD_NUMBER` | **1.1.4** / **200** |
| Trigger | Push to branch (excludes `functions/**`, `docs/**`, etc. per `codemagic.yaml`) |

**Parity:** Same branch commit as Android candidate sources (`1.1.4+200`); iOS archive verifies IPA version matches `BUILD_NAME`/`BUILD_NUMBER` in CI.

**Not done:** Public App Store / Play production release.

### Automated checks (agent environment)

- `flutter test test/system_navigation_padding_test.dart` — **4/4 PASS**

---

## 4. Management physical test checklist (Build 200)

Record pass/fail per device (Android / iOS columns) and return to engineering before **Build 201**:

- [ ] Fresh installation  
- [ ] Customer registration  
- [ ] Driver registration  
- [ ] Login / logout  
- [ ] Startup flickering  
- [ ] GPS permissions & location recovery  
- [ ] Map performance  
- [ ] Pickup & destination selection  
- [ ] Booking confirmation button position  
- [ ] Cross-area booking  
- [ ] Driver accept / reject  
- [ ] Live driver tracking  
- [ ] Background notifications  
- [ ] Ride cancel & complete  
- [ ] Admin cancel compatibility (orphan scenario now resolved in prod)  
- [ ] Wallet & reward behavior  

---

## 5. Build 201 — gate

- **Do not** build **201** until management returns Build 200 device results.  
- Fix confirmed defects in one batch → single consolidated candidate.  
- **Feature freeze** remains: no new features, pricing, mandatory updates, or unrelated backend changes.

---

## Appendix — commands

```bash
node tmp/admin_closeout_functional.js
node tmp/orphan_ride_closeout.js
flutter test test/system_navigation_padding_test.dart
```