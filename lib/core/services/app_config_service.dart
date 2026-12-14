import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_config_models.dart';
import 'package:hilla_ride/core/models/app_models.dart';

class AppConfigService {
  AppConfigService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  static const _docPath = 'config/app';

  Stream<AppRemoteConfig> watchConfig() {
    return _firestore.doc(_docPath).snapshots().map(
          (snapshot) => AppRemoteConfig.fromMap(snapshot.data()),
        );
  }

  Future<AppRemoteConfig> getConfig() async {
    try {
      final snapshot = await _firestore.doc(_docPath).get();
      return AppRemoteConfig.fromMap(snapshot.data());
    } catch (_) {
      return AppRemoteConfig.defaults;
    }
  }

  Future<void> saveAppConfig(
    AppRemoteConfig config, {
    AppUser? adminUser,
  }) async {
    final payload = {
      ...config.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    try {
      await _functions.httpsCallable('saveAppConfig').call(payload);
      await _persistGpsAccuracy(config.customerGpsAccuracyMeters);
      return;
    } catch (error, stackTrace) {
      debugPrint('saveAppConfig callable failed: $error\n$stackTrace');
    }

    final canWriteDirect = adminUser != null &&
        (adminUser.isOwnerManager ||
            adminUser.hasAdminPermission('appSettings'));
    if (!canWriteDirect) {
      throw StateError('Unable to save app config.');
    }

    await _firestore.doc(_docPath).set(payload, SetOptions(merge: true));
  }

  Future<void> _persistGpsAccuracy(int meters) async {
    try {
      await _firestore.doc(_docPath).set({
        'customerGpsAccuracyMeters': meters,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Stream<List<Announcement>> watchActiveBanners(String audience) {
    final aliases = switch (audience) {
      'customers' || 'customer' || 'allCustomers' => const [
          'customers',
          'customer',
          'allCustomers',
        ],
      'drivers' || 'driver' || 'allDrivers' => const [
          'drivers',
          'driver',
          'allDrivers',
        ],
      _ => [audience],
    };
    if (aliases.length == 1) {
      return _watchAudience(aliases.first);
    }
    return Stream<List<Announcement>>.multi((controller) {
      final latest = <String, List<Announcement>>{
        for (final a in aliases) a: const [],
      };
      final subs = <StreamSubscription>[];
      void emit() {
        final merged = <String, Announcement>{};
        for (final items in latest.values) {
          for (final item in items) {
            merged[item.id] = item;
          }
        }
        final list = merged.values.toList()
          ..sort((a, b) {
            final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });
        controller.add(list.take(5).toList());
      }

      for (final a in aliases) {
        subs.add(_watchAudience(a).listen((items) {
          latest[a] = items;
          emit();
        }, onError: controller.addError));
      }
      controller.onCancel = () async {
        for (final s in subs) {
          await s.cancel();
        }
      };
    });
  }

  Stream<List<Announcement>> _watchAudience(String audience) {
    return _firestore
        .collection('announcements')
        .where('audience', isEqualTo: audience)
        .limit(20)
        .snapshots()
        .map((snapshot) {
      final now = DateTime.now();
      final items = snapshot.docs
          .map((doc) => Announcement.fromMap(doc.id, doc.data()))
          .where((item) => item.isLiveAt(now))
          .toList();
      items.sort((a, b) {
        final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime);
      });

      return items.take(5).toList();
    });
  }
}
