import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/config/legal_config.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('iOS opens HELLOX documents in the app language', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      LegalConfig.privacyPolicyUrl(languageCode: 'ar'),
      'https://hello-tiktok-57dc5.web.app/legal/hellox-privacy.html?lang=ar',
    );
    expect(
      LegalConfig.termsOfServiceUrl(languageCode: 'en'),
      'https://hello-tiktok-57dc5.web.app/legal/hellox-terms.html?lang=en',
    );
    debugDefaultTargetPlatformOverride = null;
  });

  test('Android keeps its existing documents', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(
      LegalConfig.privacyPolicyUrl(languageCode: 'ar'),
      'https://hello-tiktok-57dc5.web.app/legal/privacy.html?lang=ar',
    );
    debugDefaultTargetPlatformOverride = null;
  });
}
