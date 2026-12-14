# Admin Dashboard Redesign — Stages C–E Report

**Branch:** `dev/admin-dashboard-redesign`  
**Stage C commit:** `d78bf66`  
**Base:** Stage A `96bb1b9` · Stage B `ea323e5`  
**Production mobile:** Android/iOS **1.1.3** untouched · **1.1.4** mobile candidate untouched  
**Functions/rules:** new account callables are **source-only** until separate approval  

## Completed surfaces (all 28 destinations kept)

| Group | Destinations | Stage C notes |
|-------|--------------|---------------|
| Dashboard | Overview | Compact header, orange KPIs, theme-aware |
| Operations | Live map, Trips, Failed bookings, Feedback | Cancel tab renamed مراقبة الإلغاءات والتلاعب; denser tabs |
| Users | Customers, Drivers | Full customer profile actions; driver phone/password actions |
| Finance | Finance, Wallets, Commission, Requests | Existing ops preserved under orange shell |
| Marketing | Rewards, Referral, Announcements, Ads, Competitions, Campaigns | Campaigns page titled إدارة الخصومات والعروض; master switch still default off |
| Communications | Push notifications | Preserved |
| Areas & pricing | Service areas, Places, Pricing, Escalation | Preserved |
| Support | Support workspace, FAQ | Theme-aware tabs |
| Analytics | Reports, Costs | Preserved (costs still require billing export) |
| System | App updates, Settings/permissions/audit | Preserved |

## Account management

| Action | Customer | Driver | Backend |
|--------|----------|--------|---------|
| Edit name / profile fields | Yes | Existing detail editors | Firestore merge (name) |
| Block / unblock | Yes | Yes | Existing |
| Work area | — | Yes | Existing |
| Reset password | Yes (dialog) | Yes (dialog) | `adminResetCustomerPassword` (live) · `adminResetDriverPassword` (**source only**) |
| Change phone | Yes | Yes | `adminUpdateUserPhone` (**source only**) |
| View rides / wallet / docs | Via detail | Existing detail | Unchanged |

Passwords are never displayed or stored in Firestore. UID is preserved on phone change. Calls fail closed with a clear snack until the new callables are approved for deploy.

## Regional discounts

- Page label: **إدارة الخصومات والعروض**  
- Master switch remains **off by default**  
- Company-funded campaign model unchanged; driver earnings protection stays in campaign design  
- Activation still requires config + deployed campaign backend + explicit approval  

## Shared UI kit

`admin_ui_kit.dart` + updated `admin_chrome.dart`: toolbars, empty/loading/error bodies, status chips, confirm helper, copy buttons, theme-aware surfaces. Light/dark modes from Stage B apply across wrapped pages.

## Backend dependencies (not deployed in this stage)

1. `adminResetDriverPassword`  
2. `adminUpdateUserPhone`  

Existing already-deployed: `adminResetCustomerPassword`, wallet/pricing/support callables unchanged.

## Cost estimate (additional)

| Item | Estimate |
|------|----------|
| Admin Hosting preview channel | Negligible vs live Hosting |
| New callables (when approved) | Low — on-demand Auth Admin + few Firestore writes per action |
| No new Maps/Places listeners added | — |
| Avoid full-collection scans in new UI | Filters still apply to loaded windows; reports unchanged |

## Testing performed

| Check | Result |
|-------|--------|
| `flutter analyze` on Stage C account/UI files | No errors (pre-existing `intl` infos only) |
| Web admin release build | Required before channel update |
| Physical device / live financial ops | **Not** run against production money |
| Password/phone callables against prod | **Blocked until deploy approval** |

## Backup & rollback

- Source backup: `C:\Users\Bi\Desktop\hilla_ride_admin_source_backup_before_redesign`  
- Rollback plan: `docs/admin-dashboard-redesign/00-rollback-plan.md`  
- Abandon branch or restore Hosting preview → previous channel / live remains separate  

## Preview

Update the Stage B preview channel after the Stage C web build:

`https://hello-tiktok-57dc5--admin-redesign-stage-b-ntwwup67.web.app`

**Do not promote to production Hosting until you approve.**

## Next after your approval

1. Optionally deploy **only** `adminResetDriverPassword` and `adminUpdateUserPhone`  
2. Promote admin Hosting when satisfied  
3. Return to mobile **1.1.4** button/GPS release work (stash on campaigns branch)  
