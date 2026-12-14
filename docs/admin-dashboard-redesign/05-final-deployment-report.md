# Final administration deployment report

**Date:** 2026-12-14  
**Branch:** `dev/admin-dashboard-redesign`  
**Project:** `hello-tiktok-57dc5`

## What was completed

### Admin UI fixes
- Fixed cancellation monitor **Matched** stage filter (infer matched when driver assigned; normalize `statusBeforeCancel`; added **At pickup** stage).
- Restored **Business partners** and **Monthly leaderboard** to the sidebar (30 destinations with permissions).
- Cost monitoring now shows live `promotionStats` spend + last-24h operational volume. **GCP Billing / BigQuery export is not linked** — requires Billing Viewer, Monitoring Viewer, Billing export to BigQuery, and separate approval before invoice activation.
- Campaigns admin: percent / fixed / free-up-to-cap, areas, schedule, ride limit, budget, max discount, pause/resume/stop, edit existing, settlement example (3500 → customer 1500 / company 2000). Master switch stays off by default with confirm dialog.
- Pricing management verified present (local, cross-area, max distance, escalation tab, history). **No live fare changes. Escalation not activated.**

### Account callables (approved deploy only)
| Callable | Result |
|----------|--------|
| `adminResetDriverPassword` | **Created** in `us-central1` |
| `adminUpdateUserPhone` | **Created** in `us-central1` |

Security checks satisfied in code + live smoke: admin authZ, role checks, Iraqi phone normalization, Auth+Firestore duplicate prevention, audit logs, UID preserved.

### Dedicated test-account smoke (`tmp/smoke_admin_account_ops3.js`)
Used only synthetic test phones `+9647700000091`–`0094` and a dedicated smoke manager. **No real customer/driver credentials modified.**

| Step | Result |
|------|--------|
| Customer password reset | OK |
| Driver password reset (temporary) | OK |
| Customer phone change | OK · UID preserved |
| Driver phone change | OK · UID preserved |
| Duplicate phone | Rejected `ALREADY_EXISTS` (409) |

### Not deployed / not activated
- Campaign Cloud Functions (`previewPromotionalCampaign`, ride discount path)
- Firestore rules changes
- Campaign master switch (remains off)
- Fare escalation activation
- Maintenance mode / mandatory updates
- Full Functions fleet

### Hosting
Admin site target: `hello-tiktok-57dc5-admin` ← `build/web_admin`  
**Live URL:** https://hello-tiktok-57dc5-admin.web.app  
Rollback: Firebase Hosting → previous release for that site.

### Mobile compatibility
Published Android/iOS **1.1.3** untouched. Account callables are admin-only; they do not change mobile client contracts. Phone/password Auth updates preserve UID so wallets/rides remain attached.

### Remaining admin gaps (non-blocking)
- GCP invoice figures need billing export + IAM (reported above; not activated).
- Campaign **customer-facing** discounts wait for separate Functions/rules approval.
- `notifyCustomers` on campaigns is stored only until a sender is deployed.

## Rollback
See `04-deployment-rollback-plan.md`. Hosting rollback does not undo the two callables; redeploy prior function revisions if needed. Do not mass-reset Auth passwords.

## Handoff
Administration task closed. Next work: **mobile 1.1.4 stabilization** (build 199 → unique higher build), published 1.1.3 remains operational.
