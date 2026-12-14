# Account management and administrative control

**Branch:** `dev/admin-dashboard-redesign`  
**Status:** Source complete. **Not deployed.** No Firestore rules change. No live balances or counters were modified.

## What administrators get

Search any customer or driver by name, phone, or ID (global search now opens the customer profile). Every customer and driver profile includes **إدارة الحساب**:

| Action | Callable | Notes |
|--------|----------|--------|
| Edit profile fields | `adminUpdateAccountProfile` | Whitelisted fields only |
| Change phone | `adminUpdateUserPhone` | Already deployed |
| Reset password | `adminResetCustomerPassword` / `adminResetDriverPassword` | Deployed |
| Add/deduct wallet | `adminSetWalletBalance` (`deltaIqd`) | Ledger delta, idempotent receipt |
| Set final balance | `adminSetWalletBalance` (`targetBalanceIqd`) | Stores before/after and posts only the difference |
| Reset reward counters | `adminResetRewardCounters` | Does not delete rides |
| Review rides | `adminReviewRides` | approved / rejected / excluded / restored. Ride status and earnings stay |
| Rewards | `adminReviewRewardGrant` | approve, reject, recover. Wallet credit/debit is idempotent |
| Competition progress | `adminResetCompetitionProgress` | Resets `paidRideCount` only |
| Reward eligibility | `adminSetRewardEligibility` | suspend or restore |
| Withdrawals | `adminSetWithdrawalFreeze` | `drivers.withdrawalsFrozen`; withdrawal callable checks it |
| Suspend / block / restore | `adminSetAccountAccess` | `active` / `suspended` / `blocked` |
| History | `adminAuditLogs` where `entityId` is the account | Shown on the profile |

New sidebar pages:

- **اعتماد الرحلات والمكافآت** — completed rides still complete; this queue only marks reward eligibility. Bulk approve, reject, exclude. Pending rewards approve/reject.
- **مراقبة الرحلات الوهمية والتلاعب** — cancelled-ride concentration and near-destination flags. Opens account controls. **No automatic penalty.**

No account ID is hardcoded.

## Security verification

| Control | Result |
|---------|--------|
| Admin permission gate | Every new callable uses `assertAdminPermissionAny` |
| Manager/assistant accounts | Profile and access changes rejected |
| Reason required | Minimum 3 characters |
| Wallet | Delta or target-minus-current through `applyWalletDelta` / ledger. Balance is not overwritten without a ledger row. Negative result rejected |
| Idempotency | `adminActionReceipts` plus wallet idempotency keys `ACCT-`, `GRANT-`, `RECOVER-` |
| Ride records | Merge flags only (`rewardApprovalStatus`, `rewardExcluded`). Fare, earnings, UID unchanged |
| Counters | `rewardEligibleRideCount` moves only when approval changes, floored at 0 |
| Auto punishment | None in the fraud page or helpers |
| Unit tests | `functions/test/admin_account_control.test.js` — 5 passed |
| Live money test | **Not run** |

## Compatibility

Published Android/iOS **1.1.3** is unchanged. The **1.1.4+200** candidate was stashed and not edited for this work (`wip mobile 1.1.4+200 candidate before account-control admin`).

Ride completion and booking paths were not changed, so review cannot delay the next booking. Reward counters used by the live apps today (`completedRidesCount`, campaign progress) are not rewritten until these callables are deployed and an admin uses them.

Withdrawal freeze is enforced only after `submitWalletWithdrawalRequest` is redeployed with the new check.

## Deployment plan (separate approval required)

Deploy **only** these callables, plus an update of `submitWalletWithdrawalRequest` if withdrawal freeze must be enforced:

`adminUpdateAccountProfile`, `adminSetWalletBalance`, `adminReviewRides`, `adminResetRewardCounters`, `adminSetAccountAccess`, `adminSetRewardEligibility`, `adminSetWithdrawalFreeze`, `adminReviewRewardGrant`, `adminResetCompetitionProgress`

Then promote Admin Hosting from this branch so the new pages are visible.

Do **not** deploy unrelated functions or change security rules in the same step. Rules already allow admin reads of rides and audit logs used by the pages; new writes go through callables (Admin SDK), not the client.

Rollback: redeploy the previous revisions of those functions. Do not delete ledger rows, rides, or accounts.

## Not yet live

Until the deploy above is approved, the new buttons fail closed (function not found). Phone and password actions that are already deployed keep working.
