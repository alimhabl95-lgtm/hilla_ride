import 'package:hilla_ride/core/models/app_models.dart';

/// Joins stored driver files with driver-role accounts that have no file.
///
/// A stored file always wins. Removed files stay hidden. Online state is ignored.
List<DriverProfile> mergeDriverDirectory({
  required List<DriverProfile> records,
  required List<DriverProfile> roleUsers,
}) {
  final byId = <String, DriverProfile>{};
  final removedIds = <String>{};
  for (final driver in records) {
    if (driver.isRemoved) {
      removedIds.add(driver.uid);
      continue;
    }
    byId[driver.uid] = driver;
  }
  for (final user in roleUsers) {
    if (user.isRemoved ||
        removedIds.contains(user.uid) ||
        byId.containsKey(user.uid)) {
      continue;
    }
    byId[user.uid] = user;
  }
  return byId.values.toList();
}
