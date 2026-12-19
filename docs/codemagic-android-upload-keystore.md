# Codemagic — register Play upload keystore (one-time)

Use the **existing** Google Play upload keystore (same as local AAB/APK builds). Do **not** generate a new key.

## Verified upload key (Builds 222 / 223 / local release)

| Item | Value |
|------|--------|
| **Local keystore file** | `C:\Users\Bi\Projects\hilla_ride_hotfix_1.1.4\android\app\upload-keystore.jks` |
| **Gradle path** | `android/app/upload-keystore.jks` (via `android/key.properties` → `storeFile`) |
| **Key alias** | `upload` |
| **Certificate SHA-1** | `40:52:5A:F2:4D:47:91:88:CF:CD:B2:6A:46:35:67:97:03:59:CB:23` |
| **Certificate SHA-256** | `6A:A8:68:1E:9C:7B:E2:74:BE:A2:A5:24:90:FF:D5:47:BD:16:CB:05:04:BF:2B:16:D7:16:F2:E8:CB:BC:5A:08` |
| **Keystore file SHA-256** | `A3D92CC16E6B3D1F721030E2CF596416CE9207217AE11D183D3687F56FC62A56` (2,792 bytes) |

The SHA-1 matches `lib/core/config/maps_config.dart` (**Release upload keystore SHA-1**). Identical `.jks` copies exist in `hilla_ride` and `hilla_presence_223` worktrees (same file hash).

Passwords: only in local `android/key.properties` (gitignored). Never commit or paste in chat.

## Correct Codemagic account / team

Use the **same Codemagic team and app** that already builds this repo:

- **GitHub repo:** [github.com/alimhabl95-lgtm/hilla_ride](https://github.com/alimhabl95-lgtm/hilla_ride)
- **Codemagic:** [codemagic.io/apps](https://codemagic.io/apps) → app tied to **`hilla_ride`** (yaml workflows such as **Hello Tuk-Tuk Flutter iOS** / **Hello Tuk-Tuk Flutter Android Staging 225**)
- **Team settings** where **`hilla_ride_distribution`** (iOS) is already configured — add the Android keystore on **that same team**, not a different Codemagic account.

If you open Codemagic and do not see those workflows, you are in the wrong team or app; switch team (top-left) or open the app linked to `alimhabl95-lgtm/hilla_ride`.

## Register keystore (Android keystores was empty)

1. Sign in to Codemagic → **Teams** → select the team above → **codemagic.yaml settings** → **Code signing identities**.
2. Tab **Android keystores** → **Upload a keystore**.
3. **Keystore file:** browse to  
   `C:\Users\Bi\Projects\hilla_ride_hotfix_1.1.4\android\app\upload-keystore.jks`
4. **Keystore password / Key alias / Key password:** from your local `android/key.properties` only.
   - **Key alias** must be **`upload`** (not `upload-keystore`).
5. **Reference name:** **`upload-keystore`** (must match `android_signing` in `codemagic.yaml`).
6. **Add keystore** → confirm it appears under **Available keystores** as `upload-keystore`.

Do not change iOS **`hilla_ride_distribution`**.

## Retry Android Staging 225

**Start new build** → **Hello Tuk-Tuk Flutter Android Staging 225** → branch **`internal/staging-build-225`**.

Artifact: `hilla-staging-1.1.6-225.apk`