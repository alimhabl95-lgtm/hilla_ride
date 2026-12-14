# Final administration deployment and rollback plan

**Status:** Awaiting reviewer approval. **Do not execute** production steps until signed off.  
**Branch / build:** `dev/admin-dashboard-redesign` @ `1cb3824` (rebuild web release from this SHA or later approved SHA).  
**Related verification:** `03-final-verification-report.md`

---

## Principles

1. Publish **admin Hosting** and **new callables** only after this plan is approved.  
2. Keep **promotional campaigns master switch off** unless a separate activation approval is given.  
3. Never modify published mobile **1.1.3** or the **1.1.4** candidate as part of admin publish.  
4. Prefer **targeted** function deploys over full Functions redeploy.  
5. Prefer **Hosting rollback** and **config flags** over data resets.

---

## Pre-flight (before any production change)

| Step | Action | Owner |
|------|--------|-------|
| P1 | Confirm verification report reviewed | Manager |
| P2 | Confirm Desktop backup still present: `C:\Users\Bi\Desktop\hilla_ride_admin_source_backup_before_redesign` | Operator |
| P3 | Tag or note SHA to deploy (e.g. `1cb3824`) | Operator |
| P4 | `flutter build web -t lib/main_admin.dart --release` from approved SHA | Operator |
| P5 | Ensure `config/promotionalCampaigns.enabled != true` in production | Operator |
| P6 | Identify dedicated **test customer** + **test driver** UIDs for post-deploy smoke | Operator |

---

## Recommended production sequence (after approval)

Execute **in order**. Stop and roll back on any failed smoke.

### Phase A — Admin Hosting only (lowest risk)

1. Deploy admin web to Firebase Hosting (**production site** or approved channel → promote).  
2. Smoke: sign-in as manager → open all 28 destinations → confirm customers/drivers/finance/trips load.  
3. Confirm phone/driver-password actions still show clear failure if Phase B not done yet (fail closed).

**Rollback A:** Firebase Hosting → previous release → Rollback. No Functions/data change.

### Phase B — Account management callables

Deploy **only**:

- `adminResetDriverPassword`  
- `adminUpdateUserPhone`  

Do **not** include unrelated functions in the same wave unless already approved.

Post-deploy smoke (test accounts only):

1. Customer password reset (`adminResetCustomerPassword`, already live) — baseline.  
2. Driver password reset — temp password path → login → same UID → wallet/rides intact.  
3. Customer phone change → duplicate phone rejected → Iraqi invalid rejected.  
4. Driver phone change → Auth synthetic email + Firestore phones aligned → rides under same UID.  
5. Audit log entries present; passwords absent from logs/Firestore.

**Rollback B:** Redeploy previous Functions revision for those two exports only (from last known-good commit). Auth passwords already changed on smoke accounts must be set back manually on those test accounts only — **do not** mass-reset production users.

### Phase C — Campaign backend (optional; separate approval)

Only if regional discounts are approved for production plumbing **without** activating for customers yet:

1. Deploy Firestore rules slice that includes `promotionalCampaigns*` (full rules file review first).  
2. Deploy campaign-related functions (`previewPromotionalCampaign` and the ride path that already references `promotional_campaigns` — use the same approved commit that contains both).  
3. Leave `config/promotionalCampaigns.enabled = false`.  
4. Admin smoke: create paused campaign, pause/resume/stop, verify rules allow pricing/overview admins, verify customer booking shows **no** discount while switch off.

**Rollback C:**

- Immediate: set `config/promotionalCampaigns.enabled = false` (and campaign `status: stopped` if any were activated by mistake).  
- Rules: redeploy previous rules file revision.  
- Functions: redeploy previous revision for campaign/ride exports.  
- Do **not** delete historical `promotionalCampaignAudits` / reservations unless a separate data ticket says so.

### Phase D — Campaign activation (separate ticket)

Requires explicit “activate campaigns” approval. Not part of admin Hosting go-live.

---

## What not to deploy with this admin go-live

- Mobile app store builds or Codemagic public submit for 1.1.4  
- Mandatory update / maintenance mode  
- Full Functions dump of unrelated WIP from other branches  
- Turning on fare escalation jobs without its own approval  

---

## Rollback quick reference

| Failure | Action |
|---------|--------|
| Admin UI broken after Hosting promote | Hosting rollback to previous release |
| Driver password / phone callable buggy | Redeploy prior function versions; leave Hosting as-is if UI fail-closed is acceptable |
| Campaigns discount customers unexpectedly | Disable master switch; stop active campaigns; then Functions/rules rollback if needed |
| Wrong Firestore rules | Redeploy previous `firestore.rules` revision immediately |
| Need to abandon redesign entirely | Keep production Hosting on last good admin build; archive branch; restore from Desktop backup if source needed |

### Never use as rollback

- Deleting customer/driver accounts  
- Zeroing wallets without ledger reverse entries  
- Force-push to production branches  
- Disabling Auth for all users  
- Resetting production rides  

---

## Compatibility matrix after successful Phases A–B

| Surface | Expectation |
|---------|-------------|
| Published Android/iOS 1.1.3 | Unchanged |
| Mobile 1.1.4 candidate | Unchanged |
| Customer password admin assist | Continues working |
| Driver password + phone admin assist | Becomes available |
| Campaigns for riders | Still **off** until Phase D |
| Cancellation monitor | Continues read-only real data |

---

## Post-go-live handoff

After admin publish is approved and Phases A–B complete:

1. File any residual admin bugs (matched filter, cost monitoring, orphan nav).  
2. **Return immediately to mobile 1.1.4 issue fixes** on the mobile candidate branch — do not start design iterations on admin.

---

## Approval signature

| Role | Name | Date | Decision |
|------|------|------|----------|
| Reviewer | | | Approve / Reject / Approve with limits |
| Limits (if any) | | | e.g. Phase A only; no Phase C |

**No production Hosting promote, Functions deploy, rules deploy, or campaign activation has been performed while preparing this plan.**
