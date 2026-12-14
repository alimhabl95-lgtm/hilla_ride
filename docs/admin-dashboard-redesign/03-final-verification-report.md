# Admin final verification report (pre-production approval)

**Date:** 2026-12-14  
**Branch:** `dev/admin-dashboard-redesign` @ `1cb3824`  
**Scope:** Administration web only. Published mobile **1.1.3** and candidate **1.1.4** were not modified.  
**Constraint honored:** No new Cloud Functions deploy, no Firestore rules change, no campaign activation, no production Hosting promote.

---

## Executive verdict

| Area | Verdict | Gate before production use |
|------|---------|----------------------------|
| Admin UI shell (28 destinations) | Ready for Hosting promote after approval | Promote admin Hosting only |
| `adminResetCustomerPassword` | **Live** (HTTP 401 without auth) | Already usable for customers |
| `adminResetDriverPassword` | **Source only** (HTTP 404) | Deploy callable after approval |
| `adminUpdateUserPhone` | **Source only** (HTTP 404) | Deploy callable after approval |
| Regional campaigns admin UI | Configures Firestore docs | Needs rules + ride backend + master switch **off until explicit activate** |
| `previewPromotionalCampaign` | **Undeployed** (HTTP 404) | Deploy with campaign ride path |
| Cancellation / fraud monitor | Real cancelled rides; **no auto-penalties** | Fix “matched” stage filter (cosmetic) |
| Cost monitoring | Setup checklist only | Not a live billing console |

**Do not approve production Functions/rules/campaign activation on this report alone without the sequenced plan in `04-deployment-rollback-plan.md`.**

---

## 1. Security review — account callables

### 1.1 Deploy probe (unauthenticated)

| Callable | HTTP | Meaning |
|----------|------|---------|
| `adminResetCustomerPassword` | 401 `UNAUTHENTICATED` | Deployed |
| `adminResetDriverPassword` | 404 | Not deployed |
| `adminUpdateUserPhone` | 404 | Not deployed |
| `previewPromotionalCampaign` | 404 | Not deployed |

### 1.2 `adminResetDriverPassword` (source review)

| Control | Status |
|---------|--------|
| Admin gate | `authAdminCallable` + `assertAdminPermissionAny(["allDrivers","pendingDrivers"])` |
| Target ownership / role | Requires `users` and/or `drivers` doc; rejects non-driver via `isDriverTarget` |
| Reason after verification | Required, length ≥ 3 (admin attestation; no separate KYC proof server-side) |
| Password handling | `resolveAdminPasswordReset`; temporary password returned **once** in response only if generated; **not** written to Firestore; **not** included in audit details beyond `temporaryPasswordIssued` |
| Auth mutation | `admin.auth().updateUser(driverId, { password })` — **same UID** |
| Session invalidation | `revokeRefreshTokens(driverId)` |
| Audit | `driver.password_reset` with reason, phone, name, flags |
| Wallets / rides / history | Untouched |

### 1.3 `adminUpdateUserPhone` (source review)

| Control | Status |
|---------|--------|
| Admin gate | Role-based: customers → `customers`; drivers → `allDrivers`/`pendingDrivers` |
| Admin accounts blocked | `manager` / `assistant` → `permission-denied` |
| Iraqi normalization | `normalizePhone` + `assertIraqiMobileNormalized` (`7` + 9 digits after `+964`) |
| Duplicate prevention | Auth `getUserByEmail(synthetic)` + Firestore `users.where(phone==)` with `phoneConflictForUid` |
| Auth mutation | `updateUser(userId, { email: synthetic })` — **UID preserved** |
| Firestore | Merge `users.phone` (+ `drivers.phone` for drivers); clears `released_phones` key |
| Audit | `account.phone_update` with previous/new phone |
| Wallets / rides / history | Untouched (phone fields only) |

### 1.4 Helper unit tests

`functions/test/admin_account_ops.test.js` — **7/7 passed** (Iraqi digits, synthetic email, conflict UID, role classify, password resolve/generate).

### 1.5 Live test-account exercises (password / phone)

**Blocked until Functions deploy approval.** Against production today:

- Customer password reset can be exercised (callable live) with a dedicated test customer — **not executed in this pass** (no production Auth mutation without approval).
- Driver password reset and any phone change will fail closed in UI until `adminResetDriverPassword` / `adminUpdateUserPhone` are deployed.

Recommended post-deploy smoke (dedicated test accounts only):

1. Customer password reset → sign-in with new password → UID unchanged → wallet/rides intact.  
2. Driver password reset (temp + custom) → tokens revoked → sign-in → UID unchanged.  
3. Customer phone → new Iraqi mobile → old phone freed → duplicate attempt rejected.  
4. Driver phone → Auth email + `users`/`drivers` phone aligned → rides still under same UID.

---

## 2. Regional discount campaigns

### What works in admin UI today

- Master switch UI (`config/promotionalCampaigns.enabled`) — remains **operator-controlled**; must stay **off** until activation approval.  
- Create campaign docs: areas, duration window, budget IQD, ride limits, discount params.  
- List + pause / resume / stop (`paused` / `active` / `stopped`).  
- Company-funded settlement model in `functions/promotional_campaigns.js`: driver `netEarningsIqd = originalFare − commission`; customer discount is `companyCompensationIqd` — **driver earnings protected by design**.

### What is incomplete / not production-live

| Gap | Detail |
|-----|--------|
| Ride discount path | Source in `functions/rides.js` + settlement on complete; **campaign preview callable 404** → treat end-to-end discounts as **not live** |
| Firestore rules | Rules exist in repo (`promotionalCampaigns*`); **must not assume production rules match** until an approved rules deploy |
| Edit existing campaign | Create path present; dedicated edit/load of an existing form is thin (status toggles on list) |
| `notifyCustomers` | Stored on doc; no sender wired |
| Area picker | Catalog `limit(50)` may omit some areas |

**Verdict:** Admin page is **not a pure fake shell** (it writes real campaign configuration), but **customer-facing discounts are not fully functional in production** until Functions + rules are deployed and the master switch is explicitly enabled after approval.

---

## 3. Cancellation and fraud monitoring

| Check | Result |
|-------|--------|
| Data source | `AdminService.watchCancelledRides()` → `rides` where `status == cancelled`, ordered by `createdAt`, limit 300 |
| Display | Real ride numbers, parties, areas, distances, cancel timing; opens `AdminRideDetailScreen` |
| Filters | Party (customer/driver/system), stage, geo, date, driver/customer id, search |
| Auto-penalties | **None** — monitor is read-only investigation; no ban/suspend/wallet debit from this panel |
| Known defect | Stage filter value **`matched` never equals `_stageOf()`** (returns searching/accepted/arrived/inProgress only) — selecting “Matched” yields empty list |

Fraud/near-destination review uses existing ride flags (e.g. `cancelNearDestinationReview` chip) for human review only.

---

## 4. All 28 administration destinations

All `AdminMainNav` values remain wired in `AdminDashboardScreen._body`. No destination was removed.

### Incomplete / non-working / limited controls

| Destination | Issue |
|-------------|--------|
| **Promotional campaigns** | Config UI OK; live discounts blocked on undeployed backend + switch |
| **Cost monitoring** | Checklist / guidance only — **no live GCP billing metrics** |
| **Dynamic fare escalation** | UI + config write; production enablement documented as unapproved / job-dependent |
| **Customers / Drivers detail** | Phone change + driver password buttons fail until new callables deploy; customer password OK if permissioned |
| **Trips → cancelled monitor** | “Matched” stage filter broken (empty results) |
| **Overview** | Deep-link `tabIndex` on `_go` not applied |
| **Orphans (not in 28)** | Business partners + monthly leaderboard panels exist in code but **no sidebar entry** |

### Overlaps / UX notes (not blockers)

- Announcements also appear under Rewards surface.  
- Fare escalation duplicated under Pricing tabs.  
- Failed bookings reachable from Support workspace and own nav.  
- Some workspaces keep light chrome when dark theme is on (shell toggle still applies at root).

Existing finance, wallets, pricing, places, support, notifications, competitions, ads, reports, settings, and live map paths retain prior service/callable wiring.

---

## 5. Mobile / production safety

| Surface | Status |
|---------|--------|
| Android/iOS **1.1.3** published | Untouched |
| **1.1.4** mobile candidate | Untouched this task |
| Production Functions | No new deploys performed |
| Production Hosting admin | Not promoted |
| Campaigns master switch | Must remain off until separate activation approval |

---

## 6. Approval checklist (for reviewer)

- [ ] Accept security findings for undeployed driver password + phone callables  
- [ ] Approve sequenced deploy in `04-deployment-rollback-plan.md` (or request changes)  
- [ ] Confirm campaigns stay **disabled** after any rules/functions deploy until activate ticket  
- [ ] Confirm live test-account password/phone smokes run **after** Functions deploy, before declaring account ops done  
- [ ] Accept known gaps: cost monitoring placeholder, matched filter, orphan panels  

**Prepared for review — awaiting explicit approval before any production deploy or Hosting promote.**
