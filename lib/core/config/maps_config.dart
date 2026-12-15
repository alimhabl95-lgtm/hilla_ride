/// Google Maps + Places API keys for **Hello tiktok** (`hello-tiktok-57dc5`).
///
/// Manage keys: https://console.cloud.google.com/apis/credentials?project=hello-tiktok-57dc5
///
/// ## iOS key (Firebase) — map tiles on iPhone only
/// `AIzaSyDD4…` → native iOS `GMSApiKey` / `MapsConfig.mapRenderKey`
/// Application restrictions: **iOS apps** → `com.hillaride.hillaRide`
/// APIs: **Maps SDK for iOS** only is OK for this key
/// Do NOT use this Maps-only key in GoogleService-Info.plist (breaks login).
///
/// ## Android map tiles
/// Phone and admin maps use the native Maps SDK for Android (`GoogleMap`,
/// normal type, buildings on), the same street and landmark map as iOS.
/// The SDK key is the existing Android-restricted key in
/// `android/app/src/main/AndroidManifest.xml` (`com.google.android.geo.API_KEY`).
/// Do not edit that key or its restrictions from the app.
///
/// Dedicated Android-restricted key (optional later):
/// `AIzaSyATkDQ-s_PdP3rbRnrvkLs4XXrIAdzE7Q0`
/// Package: `com.hillaride.hilla_ride`
/// Release upload keystore SHA-1:
/// `40:52:5A:F2:4D:47:91:88:CF:CD:B2:6A:46:35:67:97:03:59:CB:23`
///
/// ## Browser key (Firebase) — Auth + web map tiles
/// [placesWebApiKey] remains the current unrestricted key. It is not restricted
/// or deleted here. Place search, in debug and release, calls the signed-in
/// Cloud Functions `placesAutocomplete`, `placesDetails`, and
/// `placesTextSearch`. Those functions read `GOOGLE_PLACES_SERVER_KEY`.
/// The app does not send that key, or this browser key, to Places.
/// Web Maps JavaScript still uses this browser key until a separate
/// referrer-restricted key is created. Android tiles use the manifest key.
/// APIs still required on this key for published builds: Identity Toolkit,
/// Maps JavaScript API, and Places API (New) until those builds are replaced.
class MapsConfig {
  MapsConfig._();

  /// Android map tiles use the default NORMAL Google Maps style (no Map ID,
  /// no JSON style). The Browser key must allow **Maps SDK for Android**.
  static const String androidMapApiKey = placesWebApiKeyEmbedded;

  /// Optional Android-apps-restricted Maps key (requires matching SHA-1).
  static const String androidRestrictedMapApiKey =
      'AIzaSyATkDQ-s_PdP3rbRnrvkLs4XXrIAdzE7Q0';

  /// Firebase Browser key — Places Text Search + web Maps JS.
  static const String placesWebApiKeyEmbedded =
      'AIzaSyAsgktwgQMXi9i5majam_z3Yion1_0qqLY';

  static const String googleMapsApiKey = String.fromEnvironment(
    'GOOGLE_MAPS_API_KEY',
    defaultValue: androidMapApiKey,
  );

  /// HTTP Places/Geocoding key. Override with --dart-define=GOOGLE_PLACES_WEB_API_KEY=...
  static String get placesWebApiKey {
    const fromEnv = String.fromEnvironment('GOOGLE_PLACES_WEB_API_KEY');
    if (fromEnv.isNotEmpty) return fromEnv;
    return placesWebApiKeyEmbedded;
  }

  static bool get useGooglePlacesHttp =>
      placesWebApiKey.isNotEmpty &&
      placesWebApiKey != 'YOUR_GOOGLE_MAPS_API_KEY';

  static bool get isConfigured =>
      googleMapsApiKey.isNotEmpty &&
      googleMapsApiKey != 'YOUR_GOOGLE_MAPS_API_KEY';

  /// Test-build only. Set with:
  /// `--dart-define=HILLA_TEST_ROUTE_MODE=walking`
  /// Default / unset keeps production Cloud Function driving routes.
  /// Release/AOT store builds always keep driving (never walking), even if a
  /// dart-define is accidentally passed — critical at million-user scale.
  static const String testRouteMode = String.fromEnvironment(
    'HILLA_TEST_ROUTE_MODE',
    defaultValue: '',
  );

  static bool get useWalkingRouteTest {
    const isProduct = bool.fromEnvironment('dart.vm.product');
    if (isProduct) return false;
    return testRouteMode.trim().toLowerCase() == 'walking';
  }
}
