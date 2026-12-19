# Codemagic — register Play upload keystore (one-time)

Staging and production Android **release** builds must use the same **Play upload** keystore as local builds (`android/app/upload-keystore.jks`). This is **not** stored in git.

## Verify in Codemagic UI

1. [Codemagic](https://codemagic.io) → **Teams** → your team → **Code signing identities**.
2. Open **Android keystores**.
3. Under **Available keystores**, check for reference **`upload`**.
   - If it is listed, `codemagic.yaml` staging Android workflow is already aligned (`android_signing: upload`).
   - If the list is **empty** or only shows another name, register the keystore below (or tell us the existing reference name so we can match `codemagic.yaml`).

**iOS only:** `hilla_ride_distribution` is separate; do not change it for Android.

## Upload securely (one-time)

1. On your PC (already used for Play AABs), locate:
   - Keystore file: `android/app/upload-keystore.jks`
   - Credentials: `android/key.properties` (gitignored) — **do not paste passwords into chat or commit them.**
2. In Codemagic **Android keystores** → **Upload a keystore**:
   - **Keystore file:** `upload-keystore.jks`
   - **Keystore password:** from `storePassword` in `key.properties`
   - **Key alias:** `upload` (must match `keyAlias` in `key.properties`)
   - **Key password:** from `keyPassword` in `key.properties`
   - **Reference name:** `upload` ← must match `android_signing` in `codemagic.yaml`
3. **Add keystore**.

Codemagic cannot download the keystore back; keep your local `.jks` backup.

## Retry Build 225 Android staging

After `upload` appears under **Available keystores**:

1. **Start new build** → workflow **Hello Tuk-Tuk Flutter Android Staging 225**
2. Branch: `internal/staging-build-225`
3. Artifact: `hilla-staging-1.1.6-225.apk`

Or push any commit to that branch (iOS staging will **not** run on Android-only commits thanks to `when: changeset` on the iOS staging workflow).

## CI signing

On Codemagic, Gradle reads `CM_KEYSTORE_*` (see `android/app/build.gradle.kts`). Local builds still use `android/key.properties`.