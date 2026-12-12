import 'dart:async';

typedef PlacesRows = List<Map<String, Object>>;

/// The published count is part of the version contract, including zero.
class IosPlacesManifest {
  const IosPlacesManifest._(this.version, this.count, this.updatedAt);

  factory IosPlacesManifest.fromData(
    Map<String, dynamic>? data, {
    DateTime? updatedAt,
  }) {
    final version = data?['version'];
    final count = data?['publishedCount'];
    if (version is! int || version <= 0 || count is! int || count < 0) {
      throw const FormatException('Invalid Places version or published count');
    }
    return IosPlacesManifest._(version, count, updatedAt);
  }

  final int version;
  final int count;
  final DateTime? updatedAt;

  bool isBefore(int otherVersion, DateTime? otherUpdatedAt) =>
      version < otherVersion ||
      (version == otherVersion &&
          otherUpdatedAt != null &&
          (updatedAt?.isBefore(otherUpdatedAt) ?? false));

  @override
  bool operator ==(Object other) =>
      other is IosPlacesManifest &&
      version == other.version &&
      count == other.count &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(version, count, updatedAt);
}

class IosPublishedPlace {
  const IosPublishedPlace(this.id, this.data, {this.updatedAt});

  final String id;
  final Map<String, dynamic> data;
  final DateTime? updatedAt;

  Map<String, Object> toRow() {
    final nameAr = _text(data['nameAr']);
    final nameEn = _text(data['nameEn']);
    final latitude = data['lat'];
    final longitude = data['lng'];
    if (id.isEmpty ||
        data['published'] != true ||
        (nameAr.isEmpty && nameEn.isEmpty) ||
        !_inRange(latitude, 90) ||
        !_inRange(longitude, 180)) {
      throw const FormatException('Invalid published Places row');
    }
    final aliases = data['aliases'];
    return Map.unmodifiable({
      'id': id,
      'nameAr': nameAr.isEmpty ? nameEn : nameAr,
      'nameEn': nameEn.isEmpty ? nameAr : nameEn,
      'keywords': List<String>.unmodifiable(
        [
          if (aliases is List)
            ...aliases.whereType<String>().map((alias) => alias.trim()),
          _text(data['category']),
        ].where((text) => text.isNotEmpty),
      ),
      'lat': (latitude as num).toDouble(),
      'lon': (longitude as num).toDouble(),
      'areaId': _text(data['areaId']),
    });
  }

  static String _text(Object? value) => value is String ? value.trim() : '';

  static bool _inRange(Object? value, int limit) =>
      value is num && value.isFinite && value >= -limit && value <= limit;
}

class IosPlacesSnapshot {
  IosPlacesSnapshot(this.manifest, List<IosPublishedPlace> places)
    : rows = _validate(manifest, places);

  final IosPlacesManifest manifest;
  final PlacesRows rows;

  static PlacesRows _validate(
    IosPlacesManifest manifest,
    List<IosPublishedPlace> places,
  ) {
    if (places.length != manifest.count) {
      throw StateError(
        'Expected ${manifest.count} published places, got ${places.length}',
      );
    }
    final seen = <String>{};
    final publishedAt = manifest.updatedAt;
    return List.unmodifiable([
      for (final place in places)
        if (!seen.add(place.id))
          throw const FormatException('Duplicate published Places ID')
        else if (publishedAt != null &&
            (place.updatedAt?.isAfter(publishedAt) ?? false))
          throw StateError('A Places edit is newer than the catalog version')
        else
          place.toRow(),
    ]);
  }
}

/// A pre-upgrade catalog can still be searched offline but is not a verified
/// snapshot and must be replaced on the next successful server refresh.
typedef IosStoredPlaces = ({
  int? verifiedVersion,
  DateTime? publishedAt,
  PlacesRows? rows,
});

/// Owns the single iOS refresh loop. Search never calls this coordinator.
class IosPlacesRefresh {
  IosPlacesRefresh({
    required this.readManifest,
    required this.readPublished,
    required this.readStore,
    required this.replaceStore,
    required this.onApplied,
    required this.onError,
    this.retryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 16),
      Duration(seconds: 30),
    ],
  });

  final Future<IosPlacesManifest> Function() readManifest;
  final Future<List<IosPublishedPlace>> Function() readPublished;
  final Future<IosStoredPlaces> Function() readStore;
  final Future<void> Function(IosPlacesSnapshot) replaceStore;
  final void Function(IosStoredPlaces, {required bool replaced}) onApplied;
  final void Function(Object) onError;
  final List<Duration> retryDelays;

  Future<void>? _inFlight;
  Timer? _timer;
  var _attempt = 0;
  var _epoch = 0;
  var _enabled = false;
  var _pending = false;
  IosPlacesManifest? _observed;

  /// Stops scheduled retries on sign-out; permits the next signed-in session
  /// to refresh even if a request from the old session is still unwinding.
  void setEnabled(bool enabled) {
    if (_enabled == enabled) return;
    _enabled = enabled;
    _epoch++;
    _timer?.cancel();
    _timer = null;
    _attempt = 0;
    _observed = null;
    _pending = enabled && _inFlight != null;
  }

  Future<void> observe(IosPlacesManifest manifest) {
    if (!_enabled || manifest == _observed) return Future<void>.value();
    _observed = manifest;
    _pending = _inFlight != null;
    // A genuinely new publication can restart an exhausted retry series.
    // It doesn't cut short an already scheduled backoff.
    if (_timer == null && _inFlight == null) _attempt = 0;
    return request();
  }

  Future<void> request({bool restart = false}) {
    if (!_enabled) return Future<void>.value();
    final current = _inFlight;
    if (current != null) return current;
    if (_timer != null) return Future<void>.value();
    if (restart) _attempt = 0;
    if (_attempt > retryDelays.length) return Future<void>.value();

    final epoch = _epoch;
    _pending = false;
    final run = _refresh(epoch).then<void>((_) {
      _inFlight = null;
      if (!_enabled) return;
      if (_pending && _timer == null) {
        if (_attempt > retryDelays.length) _attempt = 0;
        unawaited(request());
      }
    });
    _inFlight = run;
    return run;
  }

  Future<void> _refresh(int epoch) async {
    try {
      final stored = await readStore();
      if (epoch != _epoch) return;
      final manifest = await readManifest();
      if (epoch != _epoch) return;
      _observed ??= manifest;
      if (_observed == manifest) _pending = false;
      final version = stored.verifiedVersion;
      if (version != null && manifest.isBefore(version, stored.publishedAt)) {
        throw StateError('Server Places version is older than the local copy');
      }
      if (_hasNewerObservation(manifest)) {
        throw StateError('A newer Places version is already available');
      }
      if (version == manifest.version &&
          stored.publishedAt == manifest.updatedAt &&
          stored.rows?.length == manifest.count) {
        _attempt = 0;
        onApplied(stored, replaced: false);
        return;
      }

      final snapshot = IosPlacesSnapshot(manifest, await readPublished());
      if (epoch != _epoch) return;
      final confirmed = await readManifest();
      if (epoch != _epoch) return;
      if (manifest != confirmed || _hasNewerObservation(manifest)) {
        throw StateError('Places version changed during download');
      }
      await replaceStore(snapshot);
      if (epoch != _epoch) return;
      _attempt = 0;
      onApplied((
        verifiedVersion: manifest.version,
        publishedAt: manifest.updatedAt,
        rows: snapshot.rows,
      ), replaced: true);
    } catch (error) {
      if (epoch != _epoch) return;
      onError(error);
      final attempt = _attempt++;
      if (attempt < retryDelays.length) {
        _timer = Timer(retryDelays[attempt], () {
          _timer = null;
          unawaited(request());
        });
      }
    }
  }

  bool _hasNewerObservation(IosPlacesManifest manifest) {
    final observed = _observed;
    return observed != null &&
        manifest.isBefore(observed.version, observed.updatedAt);
  }
}
