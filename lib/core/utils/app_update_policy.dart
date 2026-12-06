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

  // Enforce only after the admin confirms the release and the store listing
  // for this country reports that version. A failed lookup does not block.
  if (!confirmed || storeListsVersion != true) return AppUpdateDecision.none;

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
    storeUrl: storeUrl,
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
