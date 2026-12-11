import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/models/commission_config.dart';
import 'package:hilla_ride/core/models/commission_rate_history.dart';

class CommissionService {
  CommissionService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  static const _docPath = 'config/commission';

  Stream<List<CommissionRateHistoryEntry>> watchRateHistory({int limit = 50}) {
    return _firestore
        .collection('commissionRateHistory')
        .orderBy('effectiveAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map(CommissionRateHistoryEntry.fromDoc)
              .toList(growable: false),
        );
  }

  Stream<CommissionConfig> watchConfig() {
    return _firestore.doc(_docPath).snapshots().map((snapshot) {
      if (!snapshot.exists || snapshot.data() == null) {
        return CommissionConfig.defaults;
      }
      return CommissionConfig.fromMap(snapshot.data());
    }).transform(
      StreamTransformer<CommissionConfig, CommissionConfig>.fromHandlers(
        handleError: (error, stackTrace, sink) {
          if (kDebugMode) {
            debugPrint('Commission config listen failed, using defaults: $error');
          }
          sink.add(CommissionConfig.defaults);
        },
      ),
    );
  }

  CommissionConfig? _cachedConfig;
  DateTime? _cachedAt;

  Future<CommissionConfig> getConfig() async {
    final cached = _cachedConfig;
    final cachedAt = _cachedAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < const Duration(minutes: 30)) {
      return cached;
    }

    try {
      final snapshot = await _firestore.doc(_docPath).get();
      final config = !snapshot.exists || snapshot.data() == null
          ? CommissionConfig.defaults
          : CommissionConfig.fromMap(snapshot.data());
      _cachedConfig = config;
      _cachedAt = DateTime.now();
      return config;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Commission config read failed, using defaults: $error');
      }
      return _cachedConfig ?? CommissionConfig.defaults;
    }
  }

  Future<CommissionConfig> saveConfig(CommissionConfig config) async {
    final result = await _functions.httpsCallable('saveCommissionConfig').call({
      'platformPercent': config.platformPercent,
    });
    final data = Map<String, dynamic>.from(result.data as Map? ?? const {});
    final saved = (data['platformPercent'] as num?)?.toDouble() ??
        config.platformPercent;
    final next = CommissionConfig(platformPercent: saved);
    _cachedConfig = next;
    _cachedAt = DateTime.now();
    return next;
  }

  FareSplit splitFare(int fareIqd, double platformPercent) {
    final clampedPercent = platformPercent.clamp(0.0, 100.0);
    final commission = (fareIqd * clampedPercent / 100).round();
    return FareSplit(
      fareIqd: fareIqd,
      commissionPercent: clampedPercent,
      platformCommissionIqd: commission,
      driverEarningsIqd: fareIqd - commission,
    );
  }
}
