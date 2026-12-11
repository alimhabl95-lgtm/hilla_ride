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
