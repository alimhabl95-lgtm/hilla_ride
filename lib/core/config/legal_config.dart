import 'package:flutter/foundation.dart';

/// Public legal document URLs (Firebase Hosting).
class LegalConfig {
  LegalConfig._();

  static const String _host = 'https://hello-tiktok-57dc5.web.app';

  /// iOS is published by HELLOX TECHNOLOGIES LTD and uses its own documents.
  static bool get usesCompanyDocuments =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static String _lang(String languageCode) => languageCode == 'ar' ? 'ar' : 'en';

  static String privacyPolicyUrl({String languageCode = 'en'}) =>
      usesCompanyDocuments
          ? '$_host/legal/hellox-privacy.html?lang=${_lang(languageCode)}'
          : '$_host/legal/privacy.html?lang=${_lang(languageCode)}';

  static String termsOfServiceUrl({String languageCode = 'en'}) =>
      usesCompanyDocuments
          ? '$_host/legal/hellox-terms.html?lang=${_lang(languageCode)}'
          : '$_host/legal/terms.html?lang=${_lang(languageCode)}';
}
