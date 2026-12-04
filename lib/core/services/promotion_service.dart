import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:hilla_ride/core/models/promotion_models.dart';

/// Admin access to Rewards & Promotions. All writes go through Cloud Functions.
class PromotionService {
  PromotionService({FirebaseFirestore? firestore, FirebaseFunctions? functions})
      : _db = firestore ?? FirebaseFirestore.instance,
        _functions = functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;

  Stream<List<Promotion>> watchPromotions(PromotionAudience audience) {
    return _db.collection('promotions').limit(300).snapshots().map((snap) {
      final list = snap.docs
          .map(Promotion.fromDoc)
          .whereType<Promotion>()
          .where((p) => p.audience == audience && p.status != PromotionStatus.deleted)
          .toList();
      int rank(PromotionStatus s) => switch (s) {
            PromotionStatus.active => 0,
            PromotionStatus.paused => 1,
            PromotionStatus.draft => 2,
            _ => 3,
          };
      list.sort((a, b) {
        final r = rank(a.status).compareTo(rank(b.status));
        if (r != 0) return r;
        return (b.updatedAt ?? DateTime(2000)).compareTo(a.updatedAt ?? DateTime(2000));
      });
      return list;
    });
  }

  Stream<int> watchActivePromotionCount() {
    return _db
        .collection('promotions')
        .where('status', isEqualTo: 'active')
        .snapshots()
        .map((s) => s.size);
  }

  Stream<PromotionExpenseStats> watchExpenses(String docId) {
    return _db
        .collection('promotionStats')
        .doc(docId)
        .snapshots()
        .map((s) => PromotionExpenseStats(s.data() ?? const {}));
  }

  Stream<List<PromotionGrant>> watchPayouts() {
    return _db
        .collection('promotionGrants')
        .where('rewardKind', isEqualTo: 'cash_payout')
        .orderBy('createdAt', descending: true)
        .limit(300)
        .snapshots()
        .map((s) => s.docs.map(PromotionGrant.fromDoc).toList());
  }

  Stream<List<PromotionGrant>> watchGrants(String promotionId) {
    return _db
        .collection('promotionGrants')
        .where('promotionId', isEqualTo: promotionId)
        .orderBy('createdAt', descending: true)
        .limit(200)
        .snapshots()
        .map((s) => s.docs.map(PromotionGrant.fromDoc).toList());
  }

  Stream<List<PromotionProgress>> watchProgress(String promotionId) {
    return _db
        .collection('promotionProgress')
        .where('promotionId', isEqualTo: promotionId)
        .orderBy('updatedAt', descending: true)
        .limit(200)
        .snapshots()
        .map((s) => s.docs.map(PromotionProgress.fromDoc).toList());
  }

  Stream<List<FlaggedRide>> watchFlaggedRides() {
    return _db
        .collection('promotionRides')
        .where('qualified', isEqualTo: false)
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map((s) => s.docs.map(FlaggedRide.fromDoc).toList());
  }

  Stream<PromotionRules> watchRules() {
    return _db
        .collection('config')
        .doc('promotion_rules')
        .snapshots()
        .map((s) => PromotionRules.fromMap(s.data()));
  }

  Stream<int> watchWelcomeCredit() {
    return _db.collection('config').doc('wallet').snapshots().map((s) {
      final v = s.data()?['registrationBonusIqd'];
      return v is num ? v.toInt() : 0;
    });
  }

  Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> data) async {
    final result = await _functions.httpsCallable(name).call(data);
    final raw = result.data;
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> savePromotion(Map<String, dynamic> payload) =>
      _call('savePromotion', payload);

  Future<Map<String, dynamic>> setStatus(String id, PromotionStatus status) =>
      _call('setPromotionStatus', {'id': id, 'status': status.name});

  Future<Map<String, dynamic>> applyNow(String id) => _call('applyPromotionNow', {'id': id});

  Future<Map<String, dynamic>> previewAudience(String id) =>
      _call('previewPromotionAudience', {'id': id});

  Future<Map<String, dynamic>> listStandings(String id, {int limit = 50}) =>
      _call('listPromotionStandings', {'id': id, 'limit': limit});

  Future<void> updatePayout(String grantId, String status, {String note = ''}) =>
      _call('updatePromotionPayout', {'grantId': grantId, 'status': status, 'note': note});

  Future<void> saveRules(PromotionRules rules) => _call('savePromotionRules', rules.toPayload());

  Future<void> saveWelcomeCredit(int amountIqd) =>
      _call('saveWelcomeCredit', {'amountIqd': amountIqd});
}
