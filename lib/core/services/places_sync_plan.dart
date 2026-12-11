/// iOS keeps a full published copy. An incremental query can stamp the catalog
/// version and skip a new or edited place when the phone clock or the query
/// misses it. Android keeps its incremental sync.
bool iosNeedsFullPlaceSync({
  required int? localVersion,
  required int remoteVersion,
  required int? completedFullVersion,
}) {
  if (remoteVersion <= 0) return false;
  if (localVersion != remoteVersion) return true;
  return completedFullVersion != remoteVersion;
}

class IosPlaceSyncPlan {
  const IosPlaceSyncPlan({
    required this.fullReplace,
    required this.mergeChanges,
  });

  /// Download every published place from the server.
  final bool fullReplace;

  /// Read places the catalog names individually when the full download
  /// cannot replace the local copy.
  final bool mergeChanges;
}

/// A short local copy is not treated as finished, even when a previous sync
/// stored the current catalog version. That is what left شارع سعيدة out.
IosPlaceSyncPlan planIosPlaceSync({
  required int? localVersion,
  required int remoteVersion,
  required int? completedFullVersion,
  required int localCount,
  required int? expectedCount,
}) {
  if (remoteVersion <= 0) {
    return const IosPlaceSyncPlan(fullReplace: false, mergeChanges: false);
  }
  final countShort = expectedCount != null &&
      expectedCount > 0 &&
      localCount != expectedCount;
  final full = iosNeedsFullPlaceSync(
        localVersion: localVersion,
        remoteVersion: remoteVersion,
        completedFullVersion: completedFullVersion,
      ) ||
      countShort;
  return IosPlaceSyncPlan(
    fullReplace: full,
    mergeChanges: full || localVersion != remoteVersion,
  );
}
