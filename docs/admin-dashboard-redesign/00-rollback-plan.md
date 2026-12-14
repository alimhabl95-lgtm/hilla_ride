# Stage A — Rollback Plan (Admin Dashboard Redesign)

> **Superseded for final go-live:** use [`04-deployment-rollback-plan.md`](./04-deployment-rollback-plan.md) and [`03-final-verification-report.md`](./03-final-verification-report.md). This Stage A note remains for early redesign abandon / preview rollback.

## Scope of this project

- Flutter **web admin** UI redesign and Phase 2 management features.  
- Isolated Git branch: `dev/admin-dashboard-redesign`.  
- Staging / preview hosting only until explicitly approved.  
- **No** production Cloud Functions deploy, **no** Firestore rules change, **no** mobile store release as part of this project.

## Backups

| Asset | Location |
|-------|----------|
| Admin Flutter source snapshot | `C:\Users\Bi\Desktop\hilla_ride_admin_source_backup_before_redesign` |
| Manifest | same folder `BACKUP_MANIFEST.txt` |
| Git base | commit `f970918924292776c0b1b73b9adae164316e5fb0` |
| Mobile WIP (unrelated) | git stash on `dev/1.1.4-customer-campaigns`: `wip: mobile button fix 200 and lookup rate-limit source` |

Production Firebase data was **not** exported in Stage A. Do not reset accounts, wallets, or rides. If a later stage needs a data backup, export only after separate approval.

## How to abandon UI work (no production impact)

If the redesign branch is never hosted to production:

1. Stop using the preview URL.  
2. Keep published admin hosting on the last approved admin build.  
3. Delete or archive `dev/admin-dashboard-redesign` after copying any approved pieces.  
4. Restore files from the Desktop backup folder if needed.

```text
git checkout dev/1.1.4-customer-campaigns
# or restore specific files from Desktop backup
```

## How to roll back a preview Hosting release (if preview was deployed)

1. Firebase Console → Hosting → previous release → **Rollback**.  
2. Or redeploy the last known-good admin web build from an approved commit.  
3. Do **not** redeploy unrelated Functions as part of rollback.

## How to roll back a Functions change (only if a later stage was approved and deployed)

1. Redeploy **only** the previously approved function versions by commit SHA.  
2. Prefer feature flags / config masters (`config/promotionalCampaigns.enabled`, update policy) over deleting data.  
3. Never bulk-delete `users`, `drivers`, `rides`, wallet ledgers, or `accountLookupLimits` to “undo” admin work.

## What must never be used as rollback

- Deleting customer or driver accounts.  
- Resetting wallet balances without ledger reverse entries.  
- Force-pushing `master` / production branches.  
- Disabling authentication for all users.  
- Turning on mandatory updates or maintenance mode without approval.

## Compatibility

| Surface | Rollback expectation |
|---------|----------------------|
| Published Android 1.1.3 (190) | Untouched by this project |
| Published iOS 1.1.3 (189) | Untouched by this project |
| Mobile candidate 199 + lookup function | Separate from admin redesign |
| Existing admin pages | Inventory in `00-stage-a-inventory.md` — all must remain reachable |
