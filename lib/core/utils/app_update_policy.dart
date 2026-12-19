import 'package:hilla_ride/core/models/app_config_models.dart';

enum AppUpdatePrompt { none, optional, mandatory, deferred }

class AppUpdateDecision {
  const AppUpdateDecision({
    required this.prompt,
    required this.storeUrl,
    required this.titleAr,
    required this.bodyAr,
    required this.titleEn,
    required this.bodyEn,
  });

  final AppUpdatePrompt prompt;
  final String storeUrl;
  final String titleAr;
  final String bodyAr;
  final String titleEn;
  final String bodyEn;

  static const none = AppUpdateDecision(
    prompt: AppUpdatePrompt.none,
    storeUrl: '',
    titleAr: '',
    bodyAr: '',
    titleEn: '',
    bodyEn: '',
  );
}

/// Mandatory enforcement is saved only after Play and App Store listings are
/// both confirmed. Optional prompts stay per platform. Active trips defer.
bool canActivateMandatoryUpdate({
  required AppUpdateMode androidMode,
  required AppUpdateMode iosMode,
  required bool androidStoreConfirmed,
  required bool iosStoreConfirmed,
}) {
  final wantsMandatory = androidMode == AppUpdateMode.mandatory ||
      iosMode == AppUpdateMode.mandatory;
  if (!wantsMandatory) return true;
  return androidStoreConfirmed && iosStoreConfirmed;
}

/// Pure update decision. [storeListsVersion] is true when the store page for
/// the device country shows the configured release, false when it does not,
/// and null when the lookup could not be completed.
AppUpdateDecision decideAppUpdate({
  required AppRemoteConfig config,
  required bool ios,
  required int? currentBuild,
  required bool tripActive,
  required bool? storeListsVersion,
}) {
  if (currentBuild == null) return AppUpdateDecision.none;
  final mode = ios ? config.iosUpdateMode : config.androidUpdateMode;
  final latestBuild = ios ? config.iosLatestBuild : config.androidLatestBuild;
  final minimumBuild = ios ? config.minIosBuild : config.minAndroidBuild;
  final confirmed = ios ? config.iosStoreConfirmed : config.androidStoreConfirmed;
  final storeUrl = ios ? config.iosStoreUrl : config.androidStoreUrl;

  final belowMinimum = minimumBuild > 0 && currentBuild < minimumBuild;
  final belowLatest = latestBuild > 0 && currentBuild < latestBuild;
  final mandatory = mode == AppUpdateMode.mandatory && belowMinimum;
  final optional = mode == AppUpdateMode.optional && belowLatest && !mandatory;
  if (!mandatory && !optional) return AppUpdateDecision.none;

  // The administrator must confirm the store release first. An explicit
  // "not listed" result still stays quiet. A failed lookup does not hide a
  // confirmed mandatory update, and it does not turn an optional update on.
  if (!confirmed || storeListsVersion == false) return AppUpdateDecision.none;
  if (!mandatory && storeListsVersion != true) return AppUpdateDecision.none;

  final mandatoryAr = ios
      ? config.iosMandatoryMessageAr
      : config.androidMandatoryMessageAr;
  final mandatoryEn = ios
      ? config.iosMandatoryMessageEn
      : config.androidMandatoryMessageEn;
  final optionalAr = ios
      ? config.iosOptionalMessageAr
      : config.androidOptionalMessageAr;
  final optionalEn = ios
      ? config.iosOptionalMessageEn
      : config.androidOptionalMessageEn;
  final fallbackAr = config.forceUpdateMessageAr;
  final fallbackEn = config.forceUpdateMessageEn;

  return AppUpdateDecision(
    prompt: mandatory
        ? (tripActive ? AppUpdatePrompt.deferred : AppUpdatePrompt.mandatory)
        : AppUpdatePrompt.optional,
    storeUrl: storeUrl.trim().isNotEmpty
        ? storeUrl
        : (ios
            ? 'https://apps.apple.com/iq/app/hello-tuk-tuk/id6786867377'
            : 'https://play.google.com/store/apps/details?id=com.hillaride.hilla_ride'),
    titleAr: mandatory ? 'تحديث مطلوب' : 'تحديث متوفر',
    titleEn: mandatory ? 'Update required' : 'Update available',
    bodyAr: (mandatory ? mandatoryAr : optionalAr).trim().isNotEmpty
        ? (mandatory ? mandatoryAr : optionalAr)
        : (fallbackAr.trim().isNotEmpty
            ? fallbackAr
            : 'يتوفر إصدار جديد من Hello Tuk-Tuk. حدّث التطبيق للمتابعة.'),
    bodyEn: (mandatory ? mandatoryEn : optionalEn).trim().isNotEmpty
        ? (mandatory ? mandatoryEn : optionalEn)
        : (fallbackEn.trim().isNotEmpty
            ? fallbackEn
            : 'A new Hello Tuk-Tuk version is available.'),
  );
}

/// Driver-only minimums when [AppRemoteConfig.driverUpdateEnforcementEnabled]
/// is true. Customers keep using [decideAppUpdate] on the global app settings.
AppUpdateDecision decideDriverAppUpdate({
  required AppRemoteConfig config,
  required bool ios,
  required int? currentBuild,
  required bool tripActive,
}) {
  if (!config.driverUpdateEnforcementEnabled) {
    return AppUpdateDecision.none;
  }
  if (currentBuild == null) return AppUpdateDecision.none;
  final mode = ios ? config.driverIosUpdateMode : config.driverAndroidUpdateMode;
  final minimumBuild =
      ios ? config.driverMinIosBuild : config.driverMinAndroidBuild;
  final storeUrl = ios ? config.iosStoreUrl : config.androidStoreUrl;
  final mandatory = mode == AppUpdateMode.mandatory &&
      minimumBuild > 0 &&
      currentBuild < minimumBuild;
  if (!mandatory) return AppUpdateDecision.none;

  final fallbackAr = config.driverMandatoryMessageAr.trim().isNotEmpty
      ? config.driverMandatoryMessageAr
      : config.forceUpdateMessageAr;
  final fallbackEn = config.driverMandatoryMessageEn.trim().isNotEmpty
      ? config.driverMandatoryMessageEn
      : config.forceUpdateMessageEn;

  return AppUpdateDecision(
    prompt: tripActive ? AppUpdatePrompt.deferred : AppUpdatePrompt.mandatory,
    storeUrl: storeUrl.trim().isNotEmpty
        ? storeUrl
        : (ios
            ? 'https://apps.apple.com/iq/app/hello-tuk-tuk/id6786867377'
            : 'https://play.google.com/store/apps/details?id=com.hillaride.hilla_ride'),
    titleAr: 'تحديث مطلوب للسائقين',
    titleEn: 'Driver update required',
    bodyAr: fallbackAr.trim().isNotEmpty
        ? fallbackAr
        : 'يلزم تحديث تطبيق السائق قبل استقبال طلبات جديدة.',
    bodyEn: fallbackEn.trim().isNotEmpty
        ? fallbackEn
        : 'Update the driver app before going online or accepting rides.',
  );
}

int compareVersionNames(String left, String right) {
  final a = left.split('.').map((part) => int.tryParse(part) ?? 0).toList();
  final b = right.split('.').map((part) => int.tryParse(part) ?? 0).toList();
  final length = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < length; i++) {
    final av = i < a.length ? a[i] : 0;
    final bv = i < b.length ? b[i] : 0;
    if (av != bv) return av.compareTo(bv);
  }
  return 0;
}
