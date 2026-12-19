enum AppUpdateMode { off, optional, mandatory }

AppUpdateMode appUpdateModeFrom(dynamic value) {
  switch ('$value') {
    case 'optional':
      return AppUpdateMode.optional;
    case 'mandatory':
      return AppUpdateMode.mandatory;
    default:
      return AppUpdateMode.off;
  }
}

class AppRemoteConfig {
  const AppRemoteConfig({
    this.maintenanceMode = false,
    this.maintenanceMessageEn = '',
    this.maintenanceMessageAr = '',
    this.minAndroidBuild = 0,
    this.minIosBuild = 0,
    this.forceUpdateMessageEn = '',
    this.forceUpdateMessageAr = '',
    this.androidStoreUrl = '',
    this.iosStoreUrl = '',
    this.androidUpdateMode = AppUpdateMode.off,
    this.iosUpdateMode = AppUpdateMode.off,
    this.androidLatestVersion = '',
    this.iosLatestVersion = '',
    this.androidLatestBuild = 0,
    this.iosLatestBuild = 0,
    this.androidStoreConfirmed = false,
    this.iosStoreConfirmed = false,
    this.androidOptionalMessageEn = '',
    this.androidOptionalMessageAr = '',
    this.iosOptionalMessageEn = '',
    this.iosOptionalMessageAr = '',
    this.androidMandatoryMessageEn = '',
    this.androidMandatoryMessageAr = '',
    this.iosMandatoryMessageEn = '',
    this.iosMandatoryMessageAr = '',
    this.aboutEn = '',
    this.aboutAr = '',
    this.contactEn = '',
    this.contactAr = '',
    this.privacyEn = '',
    this.privacyAr = '',
    this.termsEn = '',
    this.termsAr = '',
    this.referralEnabled = false,
    this.referralRewardReferrerIqd = 0,
    this.referralRewardNewUserIqd = 0,
    this.complaintFlagThreshold = 3,
    this.customerGpsAccuracyMeters = 150,
    this.driverUpdateEnforcementEnabled = false,
    this.driverAndroidUpdateMode = AppUpdateMode.off,
    this.driverIosUpdateMode = AppUpdateMode.off,
    this.driverMinAndroidBuild = 0,
    this.driverMinIosBuild = 0,
    this.driverMandatoryMessageEn = '',
    this.driverMandatoryMessageAr = '',
  });

  final bool maintenanceMode;
  final String maintenanceMessageEn;
  final String maintenanceMessageAr;
  final int minAndroidBuild;
  final int minIosBuild;
  final String forceUpdateMessageEn;
  final String forceUpdateMessageAr;
  final String androidStoreUrl;
  final String iosStoreUrl;
  final AppUpdateMode androidUpdateMode;
  final AppUpdateMode iosUpdateMode;
  final String androidLatestVersion;
  final String iosLatestVersion;
  final int androidLatestBuild;
  final int iosLatestBuild;
  final bool androidStoreConfirmed;
  final bool iosStoreConfirmed;
  final String androidOptionalMessageEn;
  final String androidOptionalMessageAr;
  final String iosOptionalMessageEn;
  final String iosOptionalMessageAr;
  final String androidMandatoryMessageEn;
  final String androidMandatoryMessageAr;
  final String iosMandatoryMessageEn;
  final String iosMandatoryMessageAr;
  final String aboutEn;
  final String aboutAr;
  final String contactEn;
  final String contactAr;
  final String privacyEn;
  final String privacyAr;
  final String termsEn;
  final String termsAr;
  final bool referralEnabled;
  final int referralRewardReferrerIqd;
  final int referralRewardNewUserIqd;
  final int complaintFlagThreshold;
  final int customerGpsAccuracyMeters;
  final bool driverUpdateEnforcementEnabled;
  final AppUpdateMode driverAndroidUpdateMode;
  final AppUpdateMode driverIosUpdateMode;
  final int driverMinAndroidBuild;
  final int driverMinIosBuild;
  final String driverMandatoryMessageEn;
  final String driverMandatoryMessageAr;

  static const defaults = AppRemoteConfig();

  String maintenanceMessageFor(String languageCode) =>
      languageCode.startsWith('ar') ? maintenanceMessageAr : maintenanceMessageEn;

  String forceUpdateMessageFor(String languageCode) =>
      languageCode.startsWith('ar') ? forceUpdateMessageAr : forceUpdateMessageEn;

  String aboutFor(String languageCode) =>
      languageCode.startsWith('ar') ? aboutAr : aboutEn;

  String contactFor(String languageCode) =>
      languageCode.startsWith('ar') ? contactAr : contactEn;

  String privacyFor(String languageCode) =>
      languageCode.startsWith('ar') ? privacyAr : privacyEn;

  String termsFor(String languageCode) =>
      languageCode.startsWith('ar') ? termsAr : termsEn;

  factory AppRemoteConfig.fromMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) return defaults;

    int readInt(dynamic value, int fallback) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('$value') ?? fallback;
    }

    bool readBool(dynamic value, bool fallback) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final text = '$value'.toLowerCase();
      if (text == 'true' || text == '1') return true;
      if (text == 'false' || text == '0') return false;
      return fallback;
    }

    String readString(dynamic value) => (value ?? '').toString();

    return AppRemoteConfig(
      maintenanceMode: readBool(data['maintenanceMode'], false),
      maintenanceMessageEn: readString(data['maintenanceMessageEn']),
      maintenanceMessageAr: readString(data['maintenanceMessageAr']),
      minAndroidBuild: readInt(data['minAndroidBuild'], 0),
      minIosBuild: readInt(data['minIosBuild'], 0),
      forceUpdateMessageEn: readString(data['forceUpdateMessageEn']),
      forceUpdateMessageAr: readString(data['forceUpdateMessageAr']),
      androidStoreUrl: readString(data['androidStoreUrl']),
      iosStoreUrl: readString(data['iosStoreUrl']),
      androidUpdateMode: appUpdateModeFrom(data['androidUpdateMode']),
      iosUpdateMode: appUpdateModeFrom(data['iosUpdateMode']),
      androidLatestVersion: readString(data['androidLatestVersion']),
      iosLatestVersion: readString(data['iosLatestVersion']),
      androidLatestBuild: readInt(data['androidLatestBuild'], 0),
      iosLatestBuild: readInt(data['iosLatestBuild'], 0),
      androidStoreConfirmed: readBool(data['androidStoreConfirmed'], false),
      iosStoreConfirmed: readBool(data['iosStoreConfirmed'], false),
      androidOptionalMessageEn: readString(data['androidOptionalMessageEn']),
      androidOptionalMessageAr: readString(data['androidOptionalMessageAr']),
      iosOptionalMessageEn: readString(data['iosOptionalMessageEn']),
      iosOptionalMessageAr: readString(data['iosOptionalMessageAr']),
      androidMandatoryMessageEn: readString(data['androidMandatoryMessageEn']),
      androidMandatoryMessageAr: readString(data['androidMandatoryMessageAr']),
      iosMandatoryMessageEn: readString(data['iosMandatoryMessageEn']),
      iosMandatoryMessageAr: readString(data['iosMandatoryMessageAr']),
      aboutEn: readString(data['aboutEn']),
      aboutAr: readString(data['aboutAr']),
      contactEn: readString(data['contactEn']),
      contactAr: readString(data['contactAr']),
      privacyEn: readString(data['privacyEn']),
      privacyAr: readString(data['privacyAr']),
      termsEn: readString(data['termsEn']),
      termsAr: readString(data['termsAr']),
      referralEnabled: readBool(data['referralEnabled'], false),
      referralRewardReferrerIqd: readInt(data['referralRewardReferrerIqd'], 0),
      referralRewardNewUserIqd: readInt(data['referralRewardNewUserIqd'], 0),
      complaintFlagThreshold: readInt(data['complaintFlagThreshold'], 3),
      customerGpsAccuracyMeters: () {
        final meters = readInt(data['customerGpsAccuracyMeters'], 150);
        if (meters < 30) return 30;
        if (meters > 1000) return 1000;
        return meters;
      }(),
      driverUpdateEnforcementEnabled: readBool(
        data['driverUpdateEnforcementEnabled'],
        false,
      ),
      driverAndroidUpdateMode: appUpdateModeFrom(data['driverAndroidUpdateMode']),
      driverIosUpdateMode: appUpdateModeFrom(data['driverIosUpdateMode']),
      driverMinAndroidBuild: readInt(data['driverMinAndroidBuild'], 0),
      driverMinIosBuild: readInt(data['driverMinIosBuild'], 0),
      driverMandatoryMessageEn: readString(data['driverMandatoryMessageEn']),
      driverMandatoryMessageAr: readString(data['driverMandatoryMessageAr']),
    );
  }

  Map<String, dynamic> toMap() => {
        'maintenanceMode': maintenanceMode,
        'maintenanceMessageEn': maintenanceMessageEn,
        'maintenanceMessageAr': maintenanceMessageAr,
        'minAndroidBuild': minAndroidBuild,
        'minIosBuild': minIosBuild,
        'forceUpdateMessageEn': forceUpdateMessageEn,
        'forceUpdateMessageAr': forceUpdateMessageAr,
        'androidStoreUrl': androidStoreUrl,
        'iosStoreUrl': iosStoreUrl,
        'androidUpdateMode': androidUpdateMode.name,
        'iosUpdateMode': iosUpdateMode.name,
        'androidLatestVersion': androidLatestVersion,
        'iosLatestVersion': iosLatestVersion,
        'androidLatestBuild': androidLatestBuild,
        'iosLatestBuild': iosLatestBuild,
        'androidStoreConfirmed': androidStoreConfirmed,
        'iosStoreConfirmed': iosStoreConfirmed,
        'androidOptionalMessageEn': androidOptionalMessageEn,
        'androidOptionalMessageAr': androidOptionalMessageAr,
        'iosOptionalMessageEn': iosOptionalMessageEn,
        'iosOptionalMessageAr': iosOptionalMessageAr,
        'androidMandatoryMessageEn': androidMandatoryMessageEn,
        'androidMandatoryMessageAr': androidMandatoryMessageAr,
        'iosMandatoryMessageEn': iosMandatoryMessageEn,
        'iosMandatoryMessageAr': iosMandatoryMessageAr,
        'aboutEn': aboutEn,
        'aboutAr': aboutAr,
        'contactEn': contactEn,
        'contactAr': contactAr,
        'privacyEn': privacyEn,
        'privacyAr': privacyAr,
        'termsEn': termsEn,
        'termsAr': termsAr,
        'referralEnabled': referralEnabled,
        'referralRewardReferrerIqd': referralRewardReferrerIqd,
        'referralRewardNewUserIqd': referralRewardNewUserIqd,
        'complaintFlagThreshold': complaintFlagThreshold,
        'customerGpsAccuracyMeters': customerGpsAccuracyMeters,
        'driverUpdateEnforcementEnabled': driverUpdateEnforcementEnabled,
        'driverAndroidUpdateMode': driverAndroidUpdateMode.name,
        'driverIosUpdateMode': driverIosUpdateMode.name,
        'driverMinAndroidBuild': driverMinAndroidBuild,
        'driverMinIosBuild': driverMinIosBuild,
        'driverMandatoryMessageEn': driverMandatoryMessageEn,
        'driverMandatoryMessageAr': driverMandatoryMessageAr,
      };

  AppRemoteConfig copyWith({
    bool? maintenanceMode,
    String? maintenanceMessageEn,
    String? maintenanceMessageAr,
    int? minAndroidBuild,
    int? minIosBuild,
    String? forceUpdateMessageEn,
    String? forceUpdateMessageAr,
    String? androidStoreUrl,
    String? iosStoreUrl,
    AppUpdateMode? androidUpdateMode,
    AppUpdateMode? iosUpdateMode,
    String? androidLatestVersion,
    String? iosLatestVersion,
    int? androidLatestBuild,
    int? iosLatestBuild,
    bool? androidStoreConfirmed,
    bool? iosStoreConfirmed,
    String? androidOptionalMessageEn,
    String? androidOptionalMessageAr,
    String? iosOptionalMessageEn,
    String? iosOptionalMessageAr,
    String? androidMandatoryMessageEn,
    String? androidMandatoryMessageAr,
    String? iosMandatoryMessageEn,
    String? iosMandatoryMessageAr,
    String? aboutEn,
    String? aboutAr,
    String? contactEn,
    String? contactAr,
    String? privacyEn,
    String? privacyAr,
    String? termsEn,
    String? termsAr,
    bool? referralEnabled,
    int? referralRewardReferrerIqd,
    int? referralRewardNewUserIqd,
    int? complaintFlagThreshold,
    int? customerGpsAccuracyMeters,
    bool? driverUpdateEnforcementEnabled,
    AppUpdateMode? driverAndroidUpdateMode,
    AppUpdateMode? driverIosUpdateMode,
    int? driverMinAndroidBuild,
    int? driverMinIosBuild,
    String? driverMandatoryMessageEn,
    String? driverMandatoryMessageAr,
  }) {
    return AppRemoteConfig(
      maintenanceMode: maintenanceMode ?? this.maintenanceMode,
      maintenanceMessageEn: maintenanceMessageEn ?? this.maintenanceMessageEn,
      maintenanceMessageAr: maintenanceMessageAr ?? this.maintenanceMessageAr,
      minAndroidBuild: minAndroidBuild ?? this.minAndroidBuild,
      minIosBuild: minIosBuild ?? this.minIosBuild,
      forceUpdateMessageEn: forceUpdateMessageEn ?? this.forceUpdateMessageEn,
      forceUpdateMessageAr: forceUpdateMessageAr ?? this.forceUpdateMessageAr,
      androidStoreUrl: androidStoreUrl ?? this.androidStoreUrl,
      iosStoreUrl: iosStoreUrl ?? this.iosStoreUrl,
      androidUpdateMode: androidUpdateMode ?? this.androidUpdateMode,
      iosUpdateMode: iosUpdateMode ?? this.iosUpdateMode,
      androidLatestVersion: androidLatestVersion ?? this.androidLatestVersion,
      iosLatestVersion: iosLatestVersion ?? this.iosLatestVersion,
      androidLatestBuild: androidLatestBuild ?? this.androidLatestBuild,
      iosLatestBuild: iosLatestBuild ?? this.iosLatestBuild,
      androidStoreConfirmed: androidStoreConfirmed ?? this.androidStoreConfirmed,
      iosStoreConfirmed: iosStoreConfirmed ?? this.iosStoreConfirmed,
      androidOptionalMessageEn:
          androidOptionalMessageEn ?? this.androidOptionalMessageEn,
      androidOptionalMessageAr:
          androidOptionalMessageAr ?? this.androidOptionalMessageAr,
      iosOptionalMessageEn: iosOptionalMessageEn ?? this.iosOptionalMessageEn,
      iosOptionalMessageAr: iosOptionalMessageAr ?? this.iosOptionalMessageAr,
      androidMandatoryMessageEn:
          androidMandatoryMessageEn ?? this.androidMandatoryMessageEn,
      androidMandatoryMessageAr:
          androidMandatoryMessageAr ?? this.androidMandatoryMessageAr,
      iosMandatoryMessageEn: iosMandatoryMessageEn ?? this.iosMandatoryMessageEn,
      iosMandatoryMessageAr: iosMandatoryMessageAr ?? this.iosMandatoryMessageAr,
      aboutEn: aboutEn ?? this.aboutEn,
      aboutAr: aboutAr ?? this.aboutAr,
      contactEn: contactEn ?? this.contactEn,
      contactAr: contactAr ?? this.contactAr,
      privacyEn: privacyEn ?? this.privacyEn,
      privacyAr: privacyAr ?? this.privacyAr,
      termsEn: termsEn ?? this.termsEn,
      termsAr: termsAr ?? this.termsAr,
      referralEnabled: referralEnabled ?? this.referralEnabled,
      referralRewardReferrerIqd:
          referralRewardReferrerIqd ?? this.referralRewardReferrerIqd,
      referralRewardNewUserIqd:
          referralRewardNewUserIqd ?? this.referralRewardNewUserIqd,
      complaintFlagThreshold:
          complaintFlagThreshold ?? this.complaintFlagThreshold,
      customerGpsAccuracyMeters:
          customerGpsAccuracyMeters ?? this.customerGpsAccuracyMeters,
      driverUpdateEnforcementEnabled: driverUpdateEnforcementEnabled ??
          this.driverUpdateEnforcementEnabled,
      driverAndroidUpdateMode:
          driverAndroidUpdateMode ?? this.driverAndroidUpdateMode,
      driverIosUpdateMode: driverIosUpdateMode ?? this.driverIosUpdateMode,
      driverMinAndroidBuild:
          driverMinAndroidBuild ?? this.driverMinAndroidBuild,
      driverMinIosBuild: driverMinIosBuild ?? this.driverMinIosBuild,
      driverMandatoryMessageEn:
          driverMandatoryMessageEn ?? this.driverMandatoryMessageEn,
      driverMandatoryMessageAr:
          driverMandatoryMessageAr ?? this.driverMandatoryMessageAr,
    );
  }
}
