import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/utils/app_update_policy.dart';

/// Confirms the configured release is listed in the device's store country.
/// Returns true, false, or null when the store could not be reached.
class StoreReleaseCheck {
  const StoreReleaseCheck();

  static const androidPackage = 'com.hillaride.hilla_ride';
  static const iosBundleId = 'com.hillaride.hillaRide';

  Future<bool?> isListed({
    required bool ios,
    required String latestVersion,
    required String countryCode,
  }) async {
    if (kIsWeb || latestVersion.trim().isEmpty) return null;
    final country = countryCode.trim().isEmpty ? 'iq' : countryCode.trim().toLowerCase();
    try {
      if (ios) return await _iosListed(latestVersion.trim(), country);
      return await _androidListed(latestVersion.trim(), country);
    } catch (_) {
      return null;
    }
  }

  Future<bool?> _iosListed(String latestVersion, String country) async {
    final uri = Uri.https('itunes.apple.com', '/lookup', {
      'bundleId': iosBundleId,
      'country': country,
    });
    final body = await _get(uri);
    if (body == null) return null;
    final json = jsonDecode(body);
    if (json is! Map) return null;
    final count = json['resultCount'];
    if (count == 0) return false;
    final results = json['results'];
    if (results is! List || results.isEmpty) return false;
    final version = '${(results.first as Map)['version'] ?? ''}'.trim();
    if (version.isEmpty) return null;
    return compareVersionNames(version, latestVersion) >= 0;
  }

  Future<bool?> _androidListed(String latestVersion, String country) async {
    final uri = Uri.https('play.google.com', '/store/apps/details', {
      'id': androidPackage,
      'hl': 'en',
      'gl': country.toUpperCase(),
    });
    final body = await _get(uri);
    if (body == null || body.length < 1000) return null;
    if (!body.contains(androidPackage)) return null;
    final software = RegExp('softwareVersion[^0-9]{0,40}([0-9]+(?:\\.[0-9]+)*)')
        .firstMatch(body);
    final listed = software?.group(1) ?? '';
    if (listed.isEmpty) {
      return body.contains(latestVersion) ? true : null;
    }
    return compareVersionNames(listed, latestVersion) >= 0;
  }

  Future<String?> _get(Uri uri) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 6));
      request.headers.set(HttpHeaders.userAgentHeader, 'HelloTukTuk');
      final response = await request.close().timeout(const Duration(seconds: 6));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      return await response.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }
}
