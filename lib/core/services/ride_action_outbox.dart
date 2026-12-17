import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/ride_offline_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Persists driver arrival / start / complete / cash actions and replays
/// them in enqueue order after a reconnect or process restart.
class RideActionOutbox with WidgetsBindingObserver {
  RideActionOutbox({
    Future<SharedPreferences> Function()? prefs,
    Future<void> Function(String rideId, List<RideQueuedAction> actions)? send,
  })  : _prefs = prefs ?? SharedPreferences.getInstance,
        _send = send;

  static const _storageKey = 'ride_action_outbox_v1';
  static final RideActionOutbox instance = RideActionOutbox();

  final Future<SharedPreferences> Function() _prefs;
  final Future<void> Function(String rideId, List<RideQueuedAction> actions)?
      _send;
  final ValueNotifier<int> revision = ValueNotifier(0);
  final List<RideQueuedAction> _pending = [];
  Future<void>? _loadJob;
  Future<void>? _flushJob;
  var _observing = false;
  var _seq = 0;
  Future<void> Function(String rideId, List<RideQueuedAction> actions)? sender;

  List<RideQueuedAction> get pending => List.unmodifiable(_pending);

  Future<void> ensureStarted() async {
    if (!_observing) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observing = true;
      } catch (_) {}
    }
    await _load();
    unawaited(flush());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(flush());
  }

  bool has(String rideId, RideOfflineAction action) {
    return _pending.any((item) => item.rideId == rideId && item.action == action);
  }

  bool hasPending(String rideId) {
    return _pending.any((item) => item.rideId == rideId);
  }

  bool hasUnsynced(String rideId) {
    return _pending.any((item) => item.rideId == rideId && !item.synced);
  }

  Ride overlay(Ride ride) {
    final actions = _pending
        .where((item) => item.rideId == ride.id)
        .map((item) => item.action)
        .toList();
    final next = overlayRideStatus(
      ride.status,
      pending: actions,
      customerReportedCompleted: ride.customerReportedTripCompleted,
    );
    final cash = ride.cashCollectedByDriver ||
        actions.contains(RideOfflineAction.cash);
    if (next == ride.status && cash == ride.cashCollectedByDriver) {
      return ride;
    }
    return ride.copyWith(status: next, cashCollectedByDriver: cash);
  }

  /// Drop locally-acked overlay only after Firestore shows the ride closed.
  void acknowledgeRideClosed(String rideId) {
    final before = _pending.length;
    _pending.removeWhere((item) => item.rideId == rideId && item.synced);
    if (_pending.length != before) {
      unawaited(_persistSoon());
      revision.value++;
    }
  }

  /// Immediate in-memory enqueue so the Start/Complete/Cash buttons can
  /// advance the local overlay without waiting for disk or the network.
  void enqueueNow(String rideId, RideOfflineAction action) {
    _enqueueMemory(rideId, action);
    unawaited(_persistSoon());
    unawaited(flush());
  }

  Future<void> enqueue(String rideId, RideOfflineAction action) async {
    _enqueueMemory(rideId, action);
    await _persistSoon();
    await flush();
  }

  void _enqueueMemory(String rideId, RideOfflineAction action) {
    if (has(rideId, action)) {
      revision.value++;
      return;
    }
    _seq += 1;
    _pending.add(
      RideQueuedAction(
        rideId: rideId,
        action: action,
        clientEventId: const Uuid().v4(),
        atMs: DateTime.now().millisecondsSinceEpoch,
        seq: _seq,
      ),
    );
    revision.value++;
  }

  Future<void> _persistSoon() async {
    await _load();
    await _persist();
  }

  Future<void> flush() {
    final previous = _flushJob ?? Future.value();
    final current = previous.then((_) => _flushOnce());
    _flushJob = current.whenComplete(() {
      if (identical(_flushJob, current)) _flushJob = null;
    });
    return current;
  }

  Future<void> _flushOnce() async {
    await _load();
    if (_pending.isEmpty) return;
    final send = sender ?? _send;
    if (send == null) return;
    final rides = {for (final item in _pending) item.rideId};
    for (final rideId in rides) {
      while (true) {
        final batch = _pending
            .where((item) => item.rideId == rideId && !item.synced)
            .toList()
          ..sort((a, b) => a.seq.compareTo(b.seq));
        if (batch.isEmpty) break;
        // One transition at a time. A later tap must not be marked saved
        // just because an earlier network call returned.
        final next = batch.first;
        try {
          await send(rideId, [next]).timeout(const Duration(seconds: 8));
          for (var i = 0; i < _pending.length; i++) {
            if (_pending[i].clientEventId == next.clientEventId) {
              _pending[i] = _pending[i].copyWith(synced: true);
            }
          }
          await _persist();
          revision.value++;
        } catch (error) {
          if (error is TimeoutException || isOfflineRideError(error)) return;
          final text = error.toString();
          if (text.contains('ride_cancelled') ||
              text.contains('Not your ride') ||
              text.contains('ride_not_found')) {
            _pending.removeWhere((item) => item.rideId == rideId);
            await _persist();
            revision.value++;
            break;
          }
          return;
        }
      }
    }
  }

  Future<void> _load() {
    return _loadJob ??= _doLoad();
  }

  Future<void> _doLoad() async {
    try {
      final prefs = await _prefs();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          for (final item in list) {
            if (item is! Map) continue;
            final parsed = RideQueuedAction.fromMap(
              Map<String, dynamic>.from(item),
            );
            if (parsed == null) continue;
            final exists = _pending.any(
              (pending) =>
                  pending.clientEventId == parsed.clientEventId ||
                  (pending.rideId == parsed.rideId &&
                      pending.action == parsed.action),
            );
            if (!exists) _pending.add(parsed);
          }
          _seq = _pending.fold<int>(
            0,
            (max, item) => item.seq > max ? item.seq : max,
          );
        }
      }
    } catch (_) {
      _loadJob = null;
    }
  }

  Future<void> _persist() async {
    try {
      await _load();
      final prefs = await _prefs();
      await prefs.setString(
        _storageKey,
        jsonEncode([for (final item in _pending) item.toMap()]),
      );
    } catch (_) {}
  }
}
