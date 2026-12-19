# Staging QA — investigation maps (temporary)

**Project:** `hilla-ride-stg-209` only. **Production was not touched.**

## Temporary administrator (use this account for map QA)

| Field | Value |
|--------|--------|
| **Admin URL** | https://hilla-ride-stg-209.web.app |
| **Phone** | `7700000299` |
| **Password** | `MapQA209Temp!` |
| **Auth email** (internal) | `9647700000299@hello-tiktok.app` |

This is a **new** staging manager account. It does not change the existing `7700000209` staging manager or any production admin.

**Cleanup:** Delete Auth user / `users/{uid}` for this QA manager and Firestore docs with prefix `staging_inv_maps_` when finished.

Re-seed: `node scripts/seed_staging_investigation_maps.js`

## Sample failed bookings

Open **Failed bookings** (or Support → failures). Look for these titles/records:

| Doc id | What to verify |
|--------|----------------|
| `staging_inv_maps_failure_with_coords` | Pickup + destination pins, labels, `appBuild` 209 / Android |
| `staging_inv_maps_failure_boundary_only` | No coords — red **service-area boundary** + explanation text |
| `staging_inv_maps_failure_client_stack` | Long client-style `reason`, iOS build 215 |

Customer on all three: **زبون اختبار الخرائط** / phone `7700000901`.

## Sample rides (ride history)

In **Ride history**, search or filter for ride numbers:

| Ride # | Doc id | Status | Map |
|--------|--------|--------|-----|
| **920901** | `staging_inv_maps_ride_completed` | Completed | Pickup/dest + **recorded route** (`routePoints`), 2 offered / 3 notified drivers |
| **920902** | `staging_inv_maps_ride_cancelled` | Cancelled | Pickup/dest, cancel reason, driver/customer blocks |

Both rides are `privateTesting: true` (excluded from production stats).

## Script output

Machine-readable summary: `tmp/staging_investigation_maps_qa.json` (local; do not commit passwords to public repos).