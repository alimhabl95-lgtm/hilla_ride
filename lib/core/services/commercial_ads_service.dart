import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/models/commercial_ad.dart';
import 'package:hilla_ride/core/services/commercial_ad_policy.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One catalog listener. The home screen reads the cached list and does not
/// query Firestore on every rebuild.
class CommercialAdsController extends ChangeNotifier {
  CommercialAdsController._();

  static final instance = CommercialAdsController._();

  static const _cacheKey = 'commercial_ads_cache_v1';
  static const _versionKey = 'commercial_ads_version_v1';
  static const _countsKey = 'commercial_ad_counts_v1';

  final shownPopups = <String>{};
  final visibleBanners = <String>{};
  final dismissed = <String>{};
  final _counted = <String>{};
  final _serverCounts = <String, int>{};
  final _baseline = <String, int>{};

  List<CommercialAd> ads = const [];
  StreamSubscription<User?>? _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _catalogSub;
  var _started = false;
  var _refreshing = false;

  void start() {
    if (_started) return;
    _started = true;
    unawaited(_loadCache());
    _authSub ??= FirebaseAuth.instance.authStateChanges().listen((user) {
      _listen(user != null);
    });
  }

  /// Reattach the catalog listener when the app returns. A pause, edit, or
  /// deletion made while the phone was locked is applied without a restart.
  void resume() {
    start();
    _listen(FirebaseAuth.instance.currentUser != null);
    unawaited(refresh(force: true));
  }

  void _listen(bool signedIn) {
    unawaited(_catalogSub?.cancel());
    _catalogSub = null;
    if (!signedIn) return;
    _catalogSub = FirebaseFirestore.instance
        .doc('config/commercialAdsCatalog')
        .snapshots()
        .listen((_) => unawaited(refresh()), onError: (_) {});
  }

  Future<void> _loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final now = DateTime.now().toUtc();
      ads = [
        for (final item in list)
          if (item is Map)
            CommercialAd.fromMap(
              '${item['id'] ?? ''}',
              Map<String, dynamic>.from(item),
            ),
      ].where((ad) => ad.id.isNotEmpty && commercialAdMayRemainCached(ad, now)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> refresh({bool force = false}) async {
    if (_refreshing || FirebaseAuth.instance.currentUser == null) return;
    _refreshing = true;
    try {
      final remote = await FirebaseFirestore.instance
          .doc('config/commercialAdsCatalog')
          .get(const GetOptions(source: Source.serverAndCache));
      final version = (remote.data()?['version'] as num?)?.toInt() ?? 0;
      final prefs = await SharedPreferences.getInstance();
      final cachedVersion = prefs.getInt(_versionKey) ?? 0;
      if (!force &&
          version > 0 &&
          cachedVersion == version &&
          ads.isNotEmpty) {
        return;
      }
      final snap = await FirebaseFirestore.instance
          .collection('commercial_ads')
          .where('status', isEqualTo: 'active')
          .limit(40)
          .get(const GetOptions(source: Source.serverAndCache));
      final now = DateTime.now().toUtc();
      ads = [
        for (final doc in snap.docs) CommercialAd.fromMap(doc.id, doc.data()),
      ].where((ad) => commercialAdMayRemainCached(ad, now)).toList()
        ..sort((a, b) {
          final left = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final right = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return right.compareTo(left);
        });
      await prefs.setString(
        _cacheKey,
        jsonEncode([for (final ad in ads) ad.toCache()]),
      );
      if (version > 0) {
        await prefs.setInt(_versionKey, version);
      } else {
        await prefs.remove(_versionKey);
      }
      notifyListeners();
    } catch (_) {
    } finally {
      _refreshing = false;
    }
  }

  /// The count from before this app session, so a banner and a popup can both
  /// appear once the customer is still under the daily limit.
  Future<int> baselineImpressions(String uid, String adId) async {
    final existing = _baseline[adId];
    if (existing != null) return existing;
    final count = await impressionsToday(uid, adId);
    _baseline[adId] = count;
    return count;
  }

  Future<int> impressionsToday(String uid, String adId) async {
    final day = commercialAdIraqDay(DateTime.now().toUtc());
    final memoryKey = '$uid:$adId:$day';
    final remembered = _serverCounts[memoryKey];
    if (remembered != null) return remembered;
    final local = await _localCount(uid, adId, day);
    try {
      final snap = await FirebaseFirestore.instance
          .collection('commercial_ad_daily')
          .doc('${uid}_${day}_$adId')
          .get();
      final server = (snap.data()?['count'] as num?)?.toInt() ?? 0;
      final count = server > local ? server : local;
      _serverCounts[memoryKey] = count;
      if (count != local) await _writeLocal(uid, adId, day, count);
      return count;
    } catch (_) {
      _serverCounts[memoryKey] = local;
      return local;
    }
  }

  Future<void> noteImpression(String uid, CommercialAd ad) async {
    if (!_counted.add('${ad.id}:impression')) return;
    final day = commercialAdIraqDay(DateTime.now().toUtc());
    final next = await _localCount(uid, ad.id, day) + 1;
    await _writeLocal(uid, ad.id, day, next);
    _serverCounts['$uid:${ad.id}:$day'] = next;
    unawaited(_record(ad.id, 'impression'));
  }

  Future<void> noteClick(String adId) async {
    if (!_counted.add('$adId:click')) return;
    unawaited(_record(adId, 'click'));
  }

  Future<void> notePopupClosed(String adId) async {
    if (!_counted.add('$adId:dismissal')) return;
    unawaited(_record(adId, 'dismissal'));
  }

  Future<void> noteDismissal(String adId) async {
    dismissed.add(adId);
    if (!_counted.add('$adId:dismissal')) return;
    unawaited(_record(adId, 'dismissal'));
    notifyListeners();
  }

  Future<int> _localCount(String uid, String adId, String day) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('${_countsKey}_$uid');
    if (raw == null || raw.isEmpty) return 0;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['day'] != day) return 0;
      final counts = data['counts'];
      if (counts is! Map) return 0;
      return (counts[adId] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _writeLocal(String uid, String adId, String day, int count) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('${_countsKey}_$uid');
    final counts = <String, int>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        if (data['day'] == day && data['counts'] is Map) {
          for (final entry in (data['counts'] as Map).entries) {
            counts['${entry.key}'] = (entry.value as num?)?.toInt() ?? 0;
          }
        }
      } catch (_) {}
    }
    counts[adId] = count;
    await prefs.setString(
      '${_countsKey}_$uid',
      jsonEncode({'day': day, 'counts': counts}),
    );
  }

  Future<void> _record(String adId, String type) async {
    try {
      await FirebaseFunctions.instance.httpsCallable('recordCommercialAdEvent').call({
        'adId': adId,
        'type': type,
        'day': commercialAdIraqDay(DateTime.now().toUtc()),
      });
    } catch (_) {}
  }
}
