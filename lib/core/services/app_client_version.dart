import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Build identity sent with a booking. Web and a failed lookup send nothing,
/// which keeps the current published apps on the existing booking path.
Future<Map<String, Object>> appClientVersionPayload() async {
  if (kIsWeb) return const {};
  try {
    final info = await PackageInfo.fromPlatform();
    final build = int.tryParse(info.buildNumber) ?? 0;
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => '',
    };
    if (platform.isEmpty || build <= 0) return const {};
    return {
      'appPlatform': platform,
      'appBuild': build,
    };
  } catch (_) {
    return const {};
  }
}
