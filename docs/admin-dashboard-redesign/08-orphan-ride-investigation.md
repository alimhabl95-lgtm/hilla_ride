# Orphan active ride investigation (read-only)

**Date:** 2026-12-14  
**Scope:** Production Firestore + Auth (no writes). Noor Yasser case; general orphan scan.

## Noor Yasser

- Query `users` where `name` ≥ `"Noor"` (Latin) with client filter for **Noor** + **Yasser**: **0 matches**.
- A deleted customer would not appear in `users`; search by name alone cannot confirm the historical account.
- **No ride was attributed to a surviving “Noor Yasser” profile** in this scan.

**Recommended management steps (not executed):**

1. Confirm deleted customer UID or phone from admin audit / `released_phones` / support records.
2. Query `rides` where `customerId == <uid>` OR `customerPhone == <normalized phone>`.
3. If an active ride exists, cancel via **`adminCancelActiveRide`** (after deploy) with documented reason; verify driver `hasActiveRide` cleared.

## Other orphaned active rides (production)

| Field | Value |
|-------|--------|
| **Ride ID (suffix)** | `…IsWwmjSqD3` (full id in Firestore `rides` collection) |
| **Status** | `inProgress` |
| **Created (UTC)** | 2026-12-14T15:49:59.222Z |
| **Customer `users` doc** | Present |
| **Driver `users` doc** | **Missing** (driver UID ends `…DYvI53`) |
| **Fare (IQD)** | 1,750 |
| **Platform commission (IQD)** | 263 (on ride doc; not settled — `earningsApplied: false`) |
| **Payment / wallet** | No earnings applied on ride document at time of scan |

This matches a **deleted or incomplete driver account** with an active ride reference still open.

## Proposed safe cleanup (approval required)

1. Deploy `adminCancelActiveRide` + account-delete `cancelActiveRidesForUser` guard.
2. Admin cancel the ride with mandatory reason (releases campaign/referral holds, sets `status: cancelled`, `cancelledBy: admin`, `adminCancelSource: admin_dashboard`, notifies customer/driver tokens if present).
3. Confirm customer has no `activeRide` lock (mobile uses ride stream; cancelled status is compatible with **1.1.3**).
4. Do **not** alter historical commission fields unless ride was completed and earnings applied (this ride was not).

## Prevention (in source, pending deploy)

- `deleteUserAccount` / `deleteMyAccount` call `cancelActiveRidesForUser` before profile deletion.
- Future account deletions should not leave `inProgress` rides when functions are deployed.