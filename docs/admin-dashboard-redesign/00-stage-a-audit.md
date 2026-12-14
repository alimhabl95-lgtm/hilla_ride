# Stage A — Dependencies, Auth, and Financial Architecture Notes

## Production dependencies (do not break)

| Dependency | Risk if broken |
|------------|----------------|
| Firebase Auth synthetic phone emails | Customer/driver/manager login fails |
| Firestore `users`, `drivers`, `rides` | App and admin both fail |
| Wallet callables + ledger | Balances / SuperQi flows |
| `saveAppConfig` / update policy | Store apps update behavior |
| Places catalog + service areas | Booking geography |
| `lookupCustomerAccount` (already live) | Mobile Continue on 197+ |

## Authentication conclusions for Phase 2

1. **Architecture:** Firebase Authentication email/password with phone-normalized synthetic emails (`PhoneAuthCredentials`). Not SMS OTP for this path.  
2. **Admin customer password reset:** Already exists (`adminResetCustomerPassword`). Extend carefully; do not invent plaintext password storage.  
3. **Driver password reset / forced change:** Partial (`mustChangePassword`). Phase 2 must use Admin SDK / existing callables pattern, audit log, session revoke where supported.  
4. **Phone number change:** `updateAccountPhone` exists for self-service. Admin-assisted change must preserve UID, check duplicates, update Auth email + profile phone atomically, and audit.  
5. **Limitation to report:** If a forced password-change screen is missing for customers, Stage D must document and use a compatible temporary password + next-login change where supported.

## Wallet / promotions conclusions for Phase 2

1. Driver wallets already use callables (`adjustDriverWallet`, withdrawal/recharge review). Prefer those over direct balance writes.  
2. Promotional campaigns UI exists (`AdminCampaignsPage`) and is **disabled by default** via config master switch. Do not activate in production during redesign.  
3. Commission is stored and historically tracked; company-funded discounts must keep commission on original fare (existing campaign design).  
4. Cost monitoring page is informational only — BigQuery billing export needs separate approval before live figures.

## Staging strategy

| Item | Plan |
|------|------|
| Git | `dev/admin-dashboard-redesign` only |
| Hosting | Firebase Hosting **preview channel** or separate site — not production default until approved |
| Functions | Feature-flagged; deploy only named functions with approval |
| Mobile | Out of scope; button fix remains stashed on campaigns branch |

## Gaps vs requested Phase 1 / Phase 2 (tracked, not implemented in Stage A)

| Requested | Current state |
|-----------|---------------|
| New nav groups (Dashboard / Ops / Users / Finance / Marketing / …) | Partial groups in `AdminMainNav` — remap in Stage B/C |
| Brand orange `#F97316` admin theme | Current admin accent is teal-heavy — redesign in Stage B |
| Light + dark mode | Not fully present |
| Unified table system | Inconsistent across pages |
| Cancellation monitoring page title مراقبة الإلغاءات والتلاعب | Exists as trips sub-tab; needs dedicated page treatment |
| Admin phone change | Missing |
| Driver password reset from admin | Incomplete vs customer reset |
| Live Google Cloud cost figures | Missing (needs billing export approval) |
| Business partners / leaderboard in nav | Orphan panels — remount into new nav |
| Server-enforced RBAC expansion | Templates exist; sensitive ops need stronger reauth |
