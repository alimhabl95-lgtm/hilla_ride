import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/models/cross_area_pricing.dart';
import 'package:hilla_ride/core/models/fare_escalation_config.dart';
import 'package:hilla_ride/core/models/pricing_config.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/services/approved_service_areas.dart';
import 'package:hilla_ride/core/services/driving_distance_service.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/perf_trace.dart';
import 'package:hilla_ride/core/utils/ride_location_utils.dart';
import 'package:latlong2/latlong.dart';

class PricingService {
  PricingService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    DrivingDistanceService? drivingDistanceService,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ?? FirebaseFunctions.instance,
        _drivingDistanceService =
            drivingDistanceService ?? DrivingDistanceService();

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  final DrivingDistanceService _drivingDistanceService;
  static const _legacyDocPath = 'config/pricing';
  static const _legacySubcollection = 'cities';
  final Map<String, PricingConfig> _configCache = {};
  final Map<String, DateTime> _configCacheAt = {};
  final Map<String, ({PricingConfig? config, DateTime at})> _crossAreaCache = {};
  double? _globalMaxTripKm;
  DateTime? _globalMaxAt;
  FareEscalationConfig _fareEscalation = FareEscalationConfig.disabled;
  static const _configTtl = Duration(seconds: 90);

  FareEscalationConfig get cachedFareEscalation => _fareEscalation;

  String _configCacheKey(String districtId, String? subDistrictId) {
    final sub = subDistrictId?.trim();
    return '${districtId.trim()}|${sub ?? ''}';
  }

  void prefetchConfig({
    required String districtId,
    String? subDistrictId,
  }) {
    unawaited(
      getConfig(
        districtId: districtId,
        subDistrictId: subDistrictId,
        preferServer: false,
      ),
    );
  }

  RideQuote quickQuote({
    required LatLng pickup,
    required LatLng destination,
    required String districtId,
    String? subDistrictId,
    PricingConfig? config,
  }) {
    if (!RideLocationRules.areDistinct(pickup, destination)) {
      return const RideQuote(
        distanceKm: 0,
        durationMinutes: 0,
        outOfService: true,
      );
    }

    final pricingConfig = applyEffectiveMaxTripDistance(
      config ??
          _configCache[_configCacheKey(districtId, subDistrictId)] ??
          PricingConfig.defaults,
      globalMaxTripDistanceKm: _globalMaxTripKm,
    );
    final route = _drivingDistanceService.estimateRouteSync(pickup, destination);
    final quote = quoteFromDistanceKm(route.distanceKm, pricingConfig);
    if (quote.outOfService) {
      return RideQuote(
        distanceKm: route.distanceKm,
        durationMinutes: route.durationMinutes,
        outOfService: true,
        isEstimatedDistance: true,
      );
    }
    return RideQuote(
      distanceKm: route.distanceKm,
      durationMinutes: route.durationMinutes,
      fareIqd: quote.fareIqd,
      isEstimatedDistance: true,
    );
  }

  String _districtDocId(String districtId) => 'pricing_$districtId';

  String _subDistrictDocId(String districtId, String subDistrictId) =>
      'pricing_${districtId}_$subDistrictId';

  DocumentReference<Map<String, dynamic>> _districtDocRef(String districtId) {
    final id = districtId.trim();
    if (id.isEmpty || id.contains('/')) {
      throw ArgumentError.value(
        districtId,
        'districtId',
        'must be a non-empty document id',
      );
    }
    return _firestore.collection('config').doc(_districtDocId(id));
  }

  DocumentReference<Map<String, dynamic>> _subDistrictDocRef(
    String districtId,
    String subDistrictId,
  ) {
    final district = districtId.trim();
    final sub = subDistrictId.trim();
    if (district.isEmpty ||
        sub.isEmpty ||
        district.contains('/') ||
        sub.contains('/')) {
      throw ArgumentError(
        'districtId and subDistrictId must be non-empty document ids',
      );
    }
    return _firestore
        .collection('config')
        .doc(_subDistrictDocId(district, sub));
  }

  DocumentReference<Map<String, dynamic>> _pricingDocRef({
    required String districtId,
    String? subDistrictId,
  }) {
    final sub = subDistrictId?.trim();
    if (sub != null && sub.isNotEmpty) {
      return _subDistrictDocRef(districtId, sub);
    }
    return _districtDocRef(districtId);
  }

  DocumentReference<Map<String, dynamic>> _legacyCityDocRef(String districtId) {
    return _firestore
        .collection('config')
        .doc('pricing')
        .collection(_legacySubcollection)
        .doc(districtId.trim());
  }

  Stream<PricingConfig> watchConfig({
    required String districtId,
    String? subDistrictId,
  }) {
    late StreamSubscription<DocumentSnapshot<Map<String, dynamic>>> subscription;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? globalSub;
    final controller = StreamController<PricingConfig>();
    var disposed = false;

    Future<void> emitResolvedConfig() async {
      if (disposed || controller.isClosed) return;
      controller.add(
        await getConfig(
          districtId: districtId,
          subDistrictId: subDistrictId,
          preferServer: false,
        ),
      );
    }

    emitResolvedConfig();

    subscription = _pricingDocRef(
      districtId: districtId,
      subDistrictId: subDistrictId,
    ).snapshots().listen(
      (snapshot) {
        if (disposed || controller.isClosed) return;
        emitResolvedConfig();
      },
      onError: (Object error) {
        if (kDebugMode) {
          debugPrint(
            'Pricing watch error for $districtId/${subDistrictId ?? 'district'}: $error',
          );
        }
        emitResolvedConfig();
      },
    );

    globalSub = _firestore.doc(_legacyDocPath).snapshots().listen(
      (snapshot) {
        final n = (snapshot.data()?['maxTripDistanceKm'] as num?)?.toDouble();
        if (n != null && n > 0) _globalMaxTripKm = n;
        emitResolvedConfig();
      },
      onError: (_) => emitResolvedConfig(),
    );

    controller.onCancel = () async {
      disposed = true;
      await subscription.cancel();
      await globalSub?.cancel();
      await controller.close();
    };

    return controller.stream;
  }

  PricingConfig _withGlobalMax(PricingConfig config) {
    return applyEffectiveMaxTripDistance(
      config,
      globalMaxTripDistanceKm: _globalMaxTripKm,
    );
  }

  Future<double?> readGlobalMaxTripDistanceKm({bool preferServer = false}) async {
    if (!preferServer &&
        _globalMaxTripKm != null &&
        _globalMaxAt != null &&
        DateTime.now().difference(_globalMaxAt!) < _configTtl) {
      return _globalMaxTripKm;
    }
    try {
      final snapshot = await _firestore.doc(_legacyDocPath).get(
            preferServer
                ? const GetOptions(source: Source.server)
                : const GetOptions(),
          );
      final data = snapshot.data();
      final n = (data?['maxTripDistanceKm'] as num?)?.toDouble();
      if (n != null && n > 0) {
        _globalMaxTripKm = n;
      }
      final raw = data?['fareEscalation'];
      _fareEscalation = FareEscalationConfig.fromMap(
        raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
      _globalMaxAt = DateTime.now();
      if (n != null && n > 0) return n;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Global max trip distance read failed: $error');
      }
    }
    return _globalMaxTripKm;
  }

  Future<PricingConfig?> _readDoc(
    DocumentReference<Map<String, dynamic>> ref, {
    bool preferServer = false,
  }) async {
    try {
      if (preferServer) {
        try {
          final snapshot = await ref.get(const GetOptions(source: Source.server));
          if (snapshot.exists && snapshot.data() != null) {
            return PricingConfig.fromMap(snapshot.data()!);
          }
        } catch (error) {
          if (kDebugMode) {
            debugPrint('Pricing server read failed for ${ref.path}: $error');
          }
        }
      }

      final snapshot = await ref.get();
      if (snapshot.exists && snapshot.data() != null) {
        return PricingConfig.fromMap(snapshot.data()!);
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Pricing read failed for ${ref.path}: $error');
      }
    }
    return null;
  }

  Future<PricingConfig> getConfig({
    required String districtId,
    String? subDistrictId,
    bool? preferServer,
  }) async {
    final cacheKey = _configCacheKey(districtId, subDistrictId);
    final cached = _configCache[cacheKey];
    final cachedAt = _configCacheAt[cacheKey];
    final fresh = cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _configTtl;
    final useServer = preferServer ?? (!kIsWeb && !fresh);
    await readGlobalMaxTripDistanceKm(preferServer: useServer);
    if (!useServer && cached != null) {
      return _withGlobalMax(cached);
    }

    final sub = subDistrictId?.trim();
    final hasSubDistrict = sub != null && sub.isNotEmpty;

    try {
      final reads = <Future<PricingConfig?>>[
        if (hasSubDistrict)
          _readDoc(
            _subDistrictDocRef(districtId, sub),
            preferServer: useServer,
          ),
        _readDoc(
          _districtDocRef(districtId),
          preferServer: useServer,
        ),
        _readDoc(
          _legacyCityDocRef(districtId),
          preferServer: useServer,
        ),
      ];

      final results = await Future.wait(reads);
      var index = 0;
      if (hasSubDistrict) {
        final subConfig = results[index++];
        if (subConfig != null) {
          final resolved = _withGlobalMax(subConfig);
          _configCache[cacheKey] = resolved;
          _configCacheAt[cacheKey] = DateTime.now();
          return resolved;
        }
      }

      final districtConfig = results[index++];
      if (districtConfig != null) {
        final resolved = _withGlobalMax(districtConfig);
        _configCache[cacheKey] = resolved;
        _configCacheAt[cacheKey] = DateTime.now();
        return resolved;
      }

      final legacyCityConfig = results[index];
      if (legacyCityConfig != null) {
        final resolved = _withGlobalMax(legacyCityConfig);
        _configCache[cacheKey] = resolved;
        _configCacheAt[cacheKey] = DateTime.now();
        return resolved;
      }

      final legacySnapshot = await _firestore.doc(_legacyDocPath).get();
      if (legacySnapshot.exists && legacySnapshot.data() != null) {
        final legacyConfig = _withGlobalMax(
          PricingConfig.fromMap(legacySnapshot.data()!),
        );
        _configCache[cacheKey] = legacyConfig;
        _configCacheAt[cacheKey] = DateTime.now();
        return legacyConfig;
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Pricing config read failed, using defaults: $error');
      }
    }

    final fallback = _withGlobalMax(PricingConfig.defaults);
    _configCache[cacheKey] = fallback;
    _configCacheAt[cacheKey] = DateTime.now();
    return fallback;
  }

  Future<void> saveConfig({
    required String districtId,
    String? subDistrictId,
    required PricingConfig config,
  }) async {
    final sub = subDistrictId?.trim();
    final cacheKey = _configCacheKey(districtId, sub);
    final tableId = _pricingTableId(districtId, sub);
    final ref = _pricingDocRef(districtId: districtId, subDistrictId: sub);
    final payload = {
      'districtId': districtId,
      if (sub != null && sub.isNotEmpty) 'subDistrictId': sub,
      'maxDistanceKm': config.maxDistanceKm,
      'maxTripDistanceKm': config.maxDistanceKm,
      'brackets': config.brackets.map((b) => b.toMap()).toList(),
    };

    try {
      final callable = _functions.httpsCallable('savePricingConfig');
      await callable.call(payload);
      _configCache[cacheKey] = config;
      await _recordPricingHistory(
        tableId: tableId,
        category: 'local',
        config: config,
      );
      return;
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'unauthenticated') {
        rethrow;
      }
      // Deployed savePricingConfig validates + writes the area doc, then may
      // fail while syncing the global trip cap. Accept the area write when
      // the server document is present; do not skip security rules.
      if (error.code == 'failed-precondition' &&
          (error.message ?? '').contains('max_trip_distance_not_covered')) {
        final verify = await ref.get(const GetOptions(source: Source.server));
        if (verify.exists && verify.data() != null) {
          final saved = PricingConfig.fromMap(verify.data()!);
          _configCache[cacheKey] = saved;
          await _recordPricingHistory(
            tableId: tableId,
            category: 'local',
            config: saved,
          );
          return;
        }
      }
      if (kDebugMode) {
        debugPrint(
          'savePricingConfig function failed (${error.code}): ${error.message}. '
          'Trying Firestore write.',
        );
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('savePricingConfig call failed: $error. Trying Firestore write.');
      }
    }

    final firestorePayload = {
      ...config.toMap(),
      'districtId': districtId,
      if (sub != null && sub.isNotEmpty) 'subDistrictId': sub,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    try {
      await ref.set(firestorePayload);

      final verify = await ref.get(const GetOptions(source: Source.server));
      if (!verify.exists || verify.data() == null) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'not-found',
          message: 'Pricing was not saved to Firebase.',
        );
      }

      final saved = PricingConfig.fromMap(verify.data()!);
      if (saved.fingerprint != config.fingerprint && kDebugMode) {
        debugPrint(
          'Pricing verify mismatch. expected=${config.fingerprint} '
          'actual=${saved.fingerprint}',
        );
      }

      _configCache[cacheKey] = saved;
      await _recordPricingHistory(
        tableId: tableId,
        category: 'local',
        config: saved,
      );
    } on FirebaseException catch (error) {
      if (kDebugMode) {
        debugPrint('Pricing config save failed: ${error.code} ${error.message}');
      }
      rethrow;
    }
  }

  RideQuote quoteFromDistanceKm(double distanceKm, PricingConfig config) {
    return quoteForDistance(
      distanceKm,
      _withGlobalMax(config),
    );
  }

  /// Explicit pricing/cross-area doc ids only. Never list all of `config`
  /// (unreadable siblings such as `rideCounter` deny the whole query).
  static Set<String> buildKnownPricingTableIds({
    ServiceAreaCatalog? catalog,
  }) {
    final areas = catalog ?? ServiceAreaCatalog.instance;
    final ids = <String>{
      'pricing',
      'pricing_hilla',
      crossAreaDocId,
    };
    for (final district in areas.districtsForProvince(null)) {
      ids.add('pricing_${district.id}');
      for (final sub in areas.subsForDistrict(district.id)) {
        ids.add('pricing_${district.id}_${sub.id}');
        ids.add('cross_area_pricing_${sub.id}');
      }
    }
    for (final pair in standardDirectionalRoutePairs) {
      final id = crossAreaPairDocId(pair.$1, pair.$2);
      if (id.isNotEmpty) ids.add(id);
    }
    return ids;
  }

  Set<String> knownPricingTableIds() => buildKnownPricingTableIds();

  Future<Map<String, List<PricingBracket>>> loadPricingBracketTables({
    String? replaceTableId,
    List<PricingBracket>? replacement,
  }) async {
    final tables = <String, List<PricingBracket>>{};
    final ids = knownPricingTableIds();
    if (replaceTableId != null && replaceTableId.trim().isNotEmpty) {
      ids.add(replaceTableId.trim());
    }
    final reads = ids.map((id) async {
      try {
        final snap =
            await _firestore.collection('config').doc(id).get();
        if (!snap.exists || snap.data() == null) return;
        final raw = snap.data()!['brackets'];
        if (raw is! List || raw.isEmpty) return;
        final brackets = <PricingBracket>[];
        for (final item in raw) {
          if (item is! Map) continue;
          brackets.add(
            PricingBracket.fromMap(Map<String, dynamic>.from(item)),
          );
        }
        if (brackets.isNotEmpty) tables[id] = brackets;
      } catch (error) {
        if (kDebugMode) {
          debugPrint('Pricing table read failed for $id: $error');
        }
      }
    });
    await Future.wait(reads);
    if (replaceTableId != null && replacement != null) {
      tables[replaceTableId] = replacement;
    }
    return tables;
  }

  Future<List<PricingCoverageGap>> coverageGaps(
    double maxTripDistanceKm, {
    String? replaceTableId,
    List<PricingBracket>? replacement,
  }) async {
    final tables = await loadPricingBracketTables(
      replaceTableId: replaceTableId,
      replacement: replacement,
    );
    return uncoveredPricingTables(
      maxTripDistanceKm: maxTripDistanceKm,
      tables: tables,
    );
  }

  static const crossAreaDocId = 'cross_area_pricing';

  String _crossAreaOverrideId(String subDistrictId) =>
      'cross_area_pricing_${subDistrictId.trim()}';

  Future<PricingConfig?> getCrossAreaConfig({
    String? pickupSubDistrictId,
    String? destinationSubDistrictId,
  }) async {
    final origin = pickupSubDistrictId?.trim() ?? '';
    final destination = destinationSubDistrictId?.trim() ?? '';
    final cacheKey = '$origin|$destination';
    final cached = _crossAreaCache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _configTtl) {
      return cached.config;
    }
    final pairId = crossAreaPairDocId(origin, destination);
    final reads = <Future<PricingConfig?>>[
      if (pairId.isNotEmpty)
        _readDoc(_firestore.collection('config').doc(pairId)),
      if (origin.isNotEmpty)
        _readDoc(_firestore.collection('config').doc(_crossAreaOverrideId(origin))),
      _readDoc(_firestore.collection('config').doc(crossAreaDocId)),
    ];
    final results = await Future.wait(reads);
    final selected = selectCrossAreaPricing(
      directional: pairId.isNotEmpty ? results.first : null,
      areaOverride: origin.isNotEmpty
          ? results[pairId.isNotEmpty ? 1 : 0]
          : null,
      globalDefault: results.last,
    );
    _crossAreaCache[cacheKey] = (config: selected, at: DateTime.now());
    return selected;
  }

  Future<PricingConfig?> readCrossAreaDocument({
    String? pickupSubDistrictId,
    String? destinationSubDistrictId,
    bool preferServer = true,
  }) {
    return _readDoc(
      _firestore.collection('config').doc(
            _crossAreaDocId(
              pickupSubDistrictId: pickupSubDistrictId,
              destinationSubDistrictId: destinationSubDistrictId,
            ),
          ),
      preferServer: preferServer,
    );
  }

  String _crossAreaDocId({
    String? pickupSubDistrictId,
    String? destinationSubDistrictId,
  }) {
    final pair = crossAreaPairDocId(
      pickupSubDistrictId ?? '',
      destinationSubDistrictId ?? '',
    );
    if (pair.isNotEmpty) return pair;
    final sub = pickupSubDistrictId?.trim() ?? '';
    if (sub.isNotEmpty) return _crossAreaOverrideId(sub);
    return crossAreaDocId;
  }

  Future<void> saveCrossAreaConfig({
    required PricingConfig config,
    String? pickupSubDistrictId,
    String? destinationSubDistrictId,
  }) async {
    final globalMax = await readGlobalMaxTripDistanceKm(preferServer: true);
    final requiredMax = globalMax != null && globalMax > config.maxDistanceKm
        ? globalMax
        : config.maxDistanceKm;
    final issues = validatePricingBrackets(
      brackets: config.brackets,
      maxDistanceKm: requiredMax,
    );
    if (issues.isNotEmpty) {
      throw TripDistanceNotCovered([
        PricingCoverageGap(
          tableId: issues.join(','),
          coveredKm: fareBracketCoverageKm(config.brackets),
        ),
      ]);
    }
    final origin = pickupSubDistrictId?.trim() ?? '';
    final destination = destinationSubDistrictId?.trim() ?? '';
    final docId = _crossAreaDocId(
      pickupSubDistrictId: origin,
      destinationSubDistrictId: destination,
    );
    await _firestore.collection('config').doc(docId).set({
      ...config.toMap(),
      'kind': 'cross_area',
      if (origin.isNotEmpty) 'subDistrictId': origin,
      if (origin.isNotEmpty) 'originSubDistrictId': origin,
      if (destination.isNotEmpty && destination != origin)
        'destinationSubDistrictId': destination,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _recordPricingHistory(
      tableId: docId,
      category: 'cross_area',
      config: config,
    );
  }

  Stream<List<Map<String, dynamic>>> watchPricingHistory() {
    return _firestore
        .collection('pricingHistory')
        .orderBy('createdAt', descending: true)
        .limit(20)
        .snapshots()
        .map((snap) => snap.docs.map((doc) => doc.data()).toList());
  }

  String _pricingTableId(String districtId, String? subDistrictId) {
    final sub = subDistrictId?.trim();
    if (sub != null && sub.isNotEmpty) {
      return _subDistrictDocId(districtId, sub);
    }
    return _districtDocId(districtId);
  }

  Future<void> _recordPricingHistory({
    required String tableId,
    required String category,
    required PricingConfig config,
  }) async {
    try {
      await _firestore.collection('pricingHistory').add({
        'tableId': tableId,
        'category': category,
        'maxDistanceKm': config.maxDistanceKm,
        'brackets': config.brackets.map((bracket) => bracket.toMap()).toList(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Pricing history write failed: $error');
      }
    }
  }

  Future<void> saveMaxTripDistanceKm(double maxTripDistanceKm) async {
    if (!(maxTripDistanceKm > 0)) {
      throw ArgumentError.value(maxTripDistanceKm, 'maxTripDistanceKm');
    }
    final gaps = await coverageGaps(maxTripDistanceKm);
    if (gaps.isNotEmpty) throw TripDistanceNotCovered(gaps);

    try {
      final callable = _functions.httpsCallable('saveMaxTripDistanceKm');
      await callable.call({'maxTripDistanceKm': maxTripDistanceKm});
      _setCachedMaxTripDistance(maxTripDistanceKm);
      return;
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'unauthenticated') rethrow;
      if (kDebugMode) {
        debugPrint(
          'saveMaxTripDistanceKm function failed (${error.code}): ${error.message}. '
          'Trying Firestore write.',
        );
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('saveMaxTripDistanceKm call failed: $error. Trying Firestore write.');
      }
    }

    await _firestore.doc(_legacyDocPath).set(
      {
        'maxTripDistanceKm': maxTripDistanceKm,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    final localTableIds = knownPricingTableIds()
        .where((id) => id.startsWith('pricing_'))
        .toList();
    var batch = _firestore.batch();
    var ops = 0;
    for (final id in localTableIds) {
      final doc = await _firestore.collection('config').doc(id).get();
      if (!doc.exists) continue;
      if (doc.data()?['brackets'] is! List) continue;
      batch.set(
        doc.reference,
        {
          'maxDistanceKm': maxTripDistanceKm,
          'maxTripDistanceKm': maxTripDistanceKm,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      ops++;
      if (ops >= 400) {
        await batch.commit();
        batch = _firestore.batch();
        ops = 0;
      }
    }
    if (ops > 0) await batch.commit();
    _setCachedMaxTripDistance(maxTripDistanceKm);
  }

  void _setCachedMaxTripDistance(double maxTripDistanceKm) {
    _globalMaxTripKm = maxTripDistanceKm;
    for (final key in _configCache.keys.toList()) {
      final current = _configCache[key];
      if (current == null) continue;
      _configCache[key] = current.copyWith(maxDistanceKm: maxTripDistanceKm);
    }
  }

  /// Linear fare when a sub-district disables global pricing.
  RideQuote? quoteFromAreaRules(double distanceKm, AreaPricingRules rules) {
    if (rules.useGlobalPricing) return null;
    final maxKm = _withGlobalMax(PricingConfig.defaults).maxDistanceKm;
    if (distanceKm > maxKm + 1e-6) {
      return RideQuote(
        distanceKm: distanceKm,
        durationMinutes: 0,
        outOfService: true,
        block: RideQuoteBlock.distanceLimit,
      );
    }
    final base = rules.baseFareIqd ?? 1000;
    final perKm = rules.perKmIqd ?? 500;
    final minFare = rules.minimumFareIqd ?? base;
    final raw = base + (distanceKm * perKm).round();
    final fare = raw < minFare ? minFare : raw;
    return RideQuote(
      distanceKm: distanceKm,
      durationMinutes: 0,
      fareIqd: fare,
    );
  }

  Future<RideQuote> quoteRide({
    required LatLng pickup,
    required LatLng destination,
    required String districtId,
    String? subDistrictId,
    PricingConfig? config,
    bool preferFastEstimate = false,
  }) async {
    if (!RideLocationRules.areDistinct(pickup, destination)) {
      return const RideQuote(
        distanceKm: 0,
        durationMinutes: 0,
        outOfService: true,
      );
    }

    final straightKm = const Distance().as(
      LengthUnit.Kilometer,
      pickup,
      destination,
    );
    final areaError = await ApprovedServiceAreas.confirmUnsyncedArea(
      subDistrictId: subDistrictId?.trim() ?? '',
      catalogSynced: ServiceAreaCatalog.instance.hasSynced,
      catalogError: ServiceAreaCatalog.instance.validateForNewRide(
        districtId: districtId,
        subDistrictId: subDistrictId?.trim() ?? '',
        pickup: pickup,
        destination: destination,
      ),
      pickup: pickup,
      destination: destination,
    );
    if (areaError != null && (subDistrictId ?? '').trim().isNotEmpty) {
      return RideQuote(
        distanceKm: straightKm,
        durationMinutes: 0,
        outOfService: true,
        isEstimatedDistance: true,
        block: areaError == 'outside_area'
            ? RideQuoteBlock.outsideArea
            : RideQuoteBlock.areaUnavailable,
      );
    }

    final localConfig = config ??
        await getConfig(
          districtId: districtId,
          subDistrictId: subDistrictId,
        );
    final pickupArea = ServiceAreaCatalog.instance.activeSubForPoint(pickup);
    final destinationArea =
        ServiceAreaCatalog.instance.activeSubForPoint(destination);
    final category = pricingCategoryFor(
      pickupAreaId: pickupArea?.id ?? subDistrictId,
      destinationAreaId: destinationArea?.id,
    );
    final crossArea = category == RidePricingCategory.crossArea
        ? await getCrossAreaConfig(
            pickupSubDistrictId: pickupArea?.id ?? subDistrictId,
            destinationSubDistrictId: destinationArea?.id,
          )
        : null;
    final pricingConfig = category == RidePricingCategory.crossArea
        ? (crossArea ?? localConfig)
        : localConfig;

    if (preferFastEstimate) {
      return quickQuote(
        pickup: pickup,
        destination: destination,
        districtId: districtId,
        subDistrictId: subDistrictId,
        config: pricingConfig,
      );
    }

    // Build 206: live getDrivingRoute without purpose:fare, then brackets.
    DrivingRouteInfo route;
    try {
      route = await PerfTrace.runAsync(
        'fare.getDrivingRoute',
        () => _drivingDistanceService.getDrivingRoute(
          pickup,
          destination,
        ),
      );
    } catch (error) {
      final text = error.toString();
      if (text.contains('outside_area')) {
        return RideQuote(
          distanceKm: straightKm,
          durationMinutes: 0,
          outOfService: true,
          isEstimatedDistance: true,
          block: RideQuoteBlock.outsideArea,
        );
      }
      route = _drivingDistanceService.estimateRouteSync(pickup, destination);
    }

    final area = (subDistrictId != null && subDistrictId.trim().isNotEmpty)
        ? ServiceAreaCatalog.instance.subDistrictConfig(subDistrictId.trim())
        : null;
    final areaQuote = area == null
        ? null
        : quoteFromAreaRules(route.distanceKm, area.pricing);
    final quote = areaQuote ?? quoteFromDistanceKm(route.distanceKm, pricingConfig);
    if (quote.outOfService) {
      return RideQuote(
        distanceKm: route.distanceKm,
        durationMinutes: route.durationMinutes,
        outOfService: true,
        isEstimatedDistance: route.isEstimated,
        block: quote.block,
      );
    }

    return RideQuote(
      distanceKm: route.distanceKm,
      durationMinutes: route.durationMinutes,
      fareIqd: quote.fareIqd,
      isEstimatedDistance: route.isEstimated,
    );
  }

  String formatIqd(int amount, {String locale = 'en'}) {
    return const FareService().formatIqd(amount, locale: locale);
  }
}
