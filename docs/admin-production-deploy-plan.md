# Production admin deployment plan (approval required)

Mobile is frozen at **Build 210**. This plan is for the admin dashboard, Firestore rules, and optional functions only. **Do not run it until you approve.**

**Do not** activate promotional campaigns or mandatory updates in the same step as a production deploy.

## Staging to approve first

| Item | Value |
| --- | --- |
| Staging admin | https://hilla-ride-stg-209.web.app |
| Isolated project | `hilla-ride-stg-209` |
| Login | phone `7700000209` / password `Staging209Hilla!` |
| Arabic guide | https://hilla-ride-stg-209.web.app/guide/index.html |
| Campaigns master | off |
| Mandatory updates | off |
| Eight directional tables | seeded on staging only (7100–7800 IQD) |

Production `hello-tiktok-57dc5` is unchanged by staging work.

## What production deploy would include (after approval)

1. **Firestore rules** from `firestore.rules` (campaign collections already in source: `promotionalCampaigns`, audits, reservations, `config/promotionalCampaigns`). Does not grant extra roles.
2. **Admin hosting** to `hello-tiktok-57dc5-admin` (`flutter build web -t lib/main_admin.dart` **without** `HILLA_STAGING`).
3. **Functions** only if you separately approve them: campaign consume/release, `syncDriverRideActions`, `reportCustomerTripCompleted`, `cancelRide` trip-completed path. Keep `config/promotionalCampaigns.enabled = false`.
4. **Not included:** live fare edits, campaign activation, mandatory update, store submit, iOS.

## Order after approval

```
# 1. Rules only
firebase deploy --only firestore:rules,firestore:indexes --project hello-tiktok-57dc5

# 2. Admin web (production Firebase, no HILLA_STAGING)
flutter build web --release -t lib/main_admin.dart -o build/web_admin --no-wasm-dry-run
firebase deploy --only hosting:admin --project hello-tiktok-57dc5

# 3. Functions — separate approval
# firebase deploy --only functions --project hello-tiktok-57dc5
```

Do **not** use `scripts/deploy_staging.ps1` against production (it hard-fails if the project is `hello-tiktok-57dc5`).

## After production admin is live

- Leave **تفعيل العروض** off.
- Leave Android/iOS update modes **off**.
- Do not save eight directional production fares until you approve the amounts.
- Mandatory update still requires both store confirmations (`canActivateMandatoryUpdate`).

## Rollback

| Surface | Rollback |
| --- | --- |
| Admin hosting | Firebase Hosting → previous release for `hello-tiktok-57dc5-admin` |
| Rules | Redeploy the previous `firestore.rules` |
| Functions | Redeploy the previous functions bundle |
| Campaigns | Keep master switch off; pause/stop any campaign |
| Mandatory update | **إيقاف التحديث الإجباري فوراً** |

Build 210 APK and published 1.1.3 do not depend on the admin hosting UI.
