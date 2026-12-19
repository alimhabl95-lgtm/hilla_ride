import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_config_models.dart';
import 'package:hilla_ride/core/utils/app_update_policy.dart';

void main() {
  const androidUrl =
      'https://play.google.com/store/apps/details?id=com.hillaride.hilla_ride';
  const iosUrl = 'https://apps.apple.com/app/id6786867377';

  AppRemoteConfig mandatoryRelease({
    bool android = true,
    bool confirmed = true,
    int minimum = 191,
  }) {
    return AppRemoteConfig(
      androidUpdateMode: android ? AppUpdateMode.mandatory : AppUpdateMode.off,
      iosUpdateMode: android ? AppUpdateMode.off : AppUpdateMode.mandatory,
      androidStoreConfirmed: android && confirmed,
      iosStoreConfirmed: !android && confirmed,
      minAndroidBuild: android ? minimum : 0,
      minIosBuild: android ? 0 : minimum,
      androidLatestVersion: '1.1.4',
      iosLatestVersion: '1.1.4',
      androidLatestBuild: 191,
      iosLatestBuild: 191,
      androidStoreUrl: androidUrl,
      iosStoreUrl: iosUrl,
    );
  }

  test('driver enforcement off does not mandate driver update', () {
    const config = AppRemoteConfig(
      driverUpdateEnforcementEnabled: false,
      driverAndroidUpdateMode: AppUpdateMode.mandatory,
      driverMinAndroidBuild: 223,
    );
    final decision = decideDriverAppUpdate(
      config: config,
      ios: false,
      currentBuild: 222,
      tripActive: false,
    );
    expect(decision.prompt, AppUpdatePrompt.none);
  });

  test('driver enforcement blocks below minimum until trip ends', () {
    const config = AppRemoteConfig(
      driverUpdateEnforcementEnabled: true,
      driverAndroidUpdateMode: AppUpdateMode.mandatory,
      driverMinAndroidBuild: 223,
      androidStoreUrl: androidUrl,
    );
    final blocked = decideDriverAppUpdate(
      config: config,
      ios: false,
      currentBuild: 222,
      tripActive: false,
    );
    expect(blocked.prompt, AppUpdatePrompt.mandatory);

    final deferred = decideDriverAppUpdate(
      config: config,
      ios: false,
      currentBuild: 222,
      tripActive: true,
    );
    expect(deferred.prompt, AppUpdatePrompt.deferred);
  });

  test('published 1.1.3 builds are asked to update only when required', () {
    for (final build in [189, 190]) {
      final android = decideAppUpdate(
        config: mandatoryRelease(),
        ios: false,
        currentBuild: build,
        tripActive: false,
        storeListsVersion: true,
      );
      expect(android.prompt, AppUpdatePrompt.mandatory);
      expect(android.storeUrl, androidUrl);

      final ios = decideAppUpdate(
        config: mandatoryRelease(android: false),
        ios: true,
        currentBuild: build,
        tripActive: false,
        storeListsVersion: true,
      );
      expect(ios.prompt, AppUpdatePrompt.mandatory);
      expect(ios.storeUrl, iosUrl);
    }

    final current = decideAppUpdate(
      config: mandatoryRelease(),
      ios: false,
      currentBuild: 191,
      tripActive: false,
      storeListsVersion: true,
    );
    expect(current.prompt, AppUpdatePrompt.none);
  });

  test('an active ride defers the mandatory screen', () {
    final decision = decideAppUpdate(
      config: mandatoryRelease(),
      ios: false,
      currentBuild: 190,
      tripActive: true,
      storeListsVersion: true,
    );
    expect(decision.prompt, AppUpdatePrompt.deferred);
  });

  test('a failed store lookup does not hide a confirmed mandatory update', () {
    final decision = decideAppUpdate(
      config: mandatoryRelease(),
      ios: false,
      currentBuild: 190,
      tripActive: false,
      storeListsVersion: null,
    );
    expect(decision.prompt, AppUpdatePrompt.mandatory);
  });

  test('an explicit not-listed result stays quiet', () {
    final decision = decideAppUpdate(
      config: mandatoryRelease(),
      ios: false,
      currentBuild: 190,
      tripActive: false,
      storeListsVersion: false,
    );
    expect(decision.prompt, AppUpdatePrompt.none);
  });

  test('optional updates stay independent and require a listed release', () {
    final listed = decideAppUpdate(
      config: const AppRemoteConfig(
        androidUpdateMode: AppUpdateMode.optional,
        androidStoreConfirmed: true,
        androidLatestBuild: 191,
        androidLatestVersion: '1.1.4',
        androidStoreUrl: androidUrl,
      ),
      ios: false,
      currentBuild: 190,
      tripActive: false,
      storeListsVersion: true,
    );
    expect(listed.prompt, AppUpdatePrompt.optional);

    final unconfirmed = decideAppUpdate(
      config: const AppRemoteConfig(
        iosUpdateMode: AppUpdateMode.mandatory,
        iosStoreConfirmed: false,
        minIosBuild: 191,
      ),
      ios: true,
      currentBuild: 189,
      tripActive: false,
      storeListsVersion: true,
    );
    expect(unconfirmed.prompt, AppUpdatePrompt.none);
  });

  test('builds 189 and 190 stay quiet when remote config is unavailable', () {
    for (final build in [189, 190]) {
      final decision = decideAppUpdate(
        config: AppRemoteConfig.defaults,
        ios: build == 189,
        currentBuild: build,
        tripActive: false,
        storeListsVersion: null,
      );
      expect(decision.prompt, AppUpdatePrompt.none);
    }
  });

  test('mandatory activation waits for both store listings', () {
    expect(
      canActivateMandatoryUpdate(
        androidMode: AppUpdateMode.mandatory,
        iosMode: AppUpdateMode.off,
        androidStoreConfirmed: true,
        iosStoreConfirmed: false,
      ),
      isFalse,
    );
    expect(
      canActivateMandatoryUpdate(
        androidMode: AppUpdateMode.mandatory,
        iosMode: AppUpdateMode.off,
        androidStoreConfirmed: true,
        iosStoreConfirmed: true,
      ),
      isTrue,
    );
    expect(
      canActivateMandatoryUpdate(
        androidMode: AppUpdateMode.optional,
        iosMode: AppUpdateMode.off,
        androidStoreConfirmed: false,
        iosStoreConfirmed: false,
      ),
      isTrue,
    );
  });

  test('build 196 is not prompted when it is the minimum', () {
    final decision = decideAppUpdate(
      config: mandatoryRelease(minimum: 196),
      ios: false,
      currentBuild: 196,
      tripActive: false,
      storeListsVersion: true,
    );
    expect(decision.prompt, AppUpdatePrompt.none);
  });
}
