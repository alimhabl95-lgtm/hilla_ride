# Driver-only mandatory updates (disabled by default)

## Behaviour

| Audience | Config keys | Backend | Mobile UI |
|----------|-------------|---------|-----------|
| **Customers** | Existing `androidUpdateMode`, `iosUpdateMode`, `minAndroidBuild`, `minIosBuild` | `assertClientVersionAllowed` on `createRide` only | `decideAppUpdate` in `AppGate` |
| **Drivers** | New section + `driverUpdateEnforcementEnabled` (**default false**) | `assertDriverBuildAllowed` on `acceptRide`; filter in `assignNearestDriver` | `decideDriverAppUpdate` when enforcement on |

When **`driverUpdateEnforcementEnabled` is false** (default):

- No change to production behaviour.
- Existing global minimums (**222 / 221**) are **not** modified by this feature.

When **enabled** on staging:

- Set customer modes to **optional** (or off) with mins **≤ 222 / 221** so published customers keep booking.
- Set driver modes **mandatory** with `driverMinAndroidBuild` / `driverMinIosBuild` (e.g. 223 / 224).
- Drivers below minimum: no offers, `acceptRide` → `driver_update_required`.
- Drivers on an **active trip**: mandatory prompt **deferred** (`AppUpdatePrompt.deferred`).

**Kill switch:** Admin → disable **Enable driver update enforcement** and save, or use **Turn mandatory updates off now**.

## Files (this branch)

- `functions/driver_version_gate.js`
- `functions/rides.js` (`acceptRide`, `assignNearestDriver`)
- `functions/index.js` (`saveAppConfig` new fields)
- `lib/core/models/app_config_models.dart`
- `lib/core/utils/app_update_policy.dart` (`decideDriverAppUpdate`)
- `lib/features/shared/widgets/app_gate.dart`
- `lib/features/admin/widgets/admin_app_updates_page.dart`

## Staging test plan (required before production)

**Project:** `hilla-ride-stg-209` only until approved.

1. Deploy **only** affected functions: `saveAppConfig`, `createRide`, `acceptRide`, `assignNearestDriver` (or rides module bundle used by staging).
2. Confirm `config/app` has `driverUpdateEnforcementEnabled: false` after deploy.
3. **Customer 222 / 221:** book ride → **PASS** with enforcement off; with customer optional and mins unchanged → **PASS**.
4. Enable enforcement; driver min 223 / 224; customer optional:
   - Old driver build → no offer / cannot accept → **PASS**.
   - Target build → offer + accept → **PASS**.
5. Disable enforcement → immediate return to prior behaviour → **PASS**.
6. **Do not** deploy to `hello-tiktok-57dc5` or enable enforcement in prod without approval.

## Rollback

1. Set `driverUpdateEnforcementEnabled: false` in Firestore `config/app`.
2. Redeploy previous functions revision if needed.
3. Leave published store builds on 222 / 221.

## Production safety (explicit)

- **Not deployed** by this documentation task.
- **Does not** raise existing `minAndroidBuild` / `minIosBuild` in production.
- Integrate mobile admin UI into release only after staging PASS.