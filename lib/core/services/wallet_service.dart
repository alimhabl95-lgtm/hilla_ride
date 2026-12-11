import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:uuid/uuid.dart';

class WalletService {
  WalletService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    FirebaseStorage? storage,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1'),
        _storage = storage ?? FirebaseStorage.instance;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  final FirebaseStorage _storage;

  Stream<WalletConfig> watchConfig() {
    return _firestore.collection('config').doc('wallet').snapshots().map(
          (doc) => WalletConfig.fromMap(doc.data()),
        );
  }

  Future<WalletConfig> fetchConfig() async {
    final doc = await _firestore.collection('config').doc('wallet').get();
    return WalletConfig.fromMap(doc.data());
  }

  Stream<List<WalletLedgerEntry>> watchLedger(String driverId, {int limit = 50}) {
    return _firestore
        .collection('walletLedger')
        .where('driverId', isEqualTo: driverId)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => snap.docs.map(WalletLedgerEntry.fromDoc).toList(),
        );
  }

  Stream<List<WalletRechargeRequest>> watchMyRechargeRequests(String driverId) {
    return _firestore
        .collection('walletRechargeRequests')
        .where('driverId', isEqualTo: driverId)
        .orderBy('createdAt', descending: true)
        .limit(40)
        .snapshots()
        .map(
          (snap) => snap.docs.map(WalletRechargeRequest.fromDoc).toList(),
        );
  }

  Stream<List<WalletRechargeRequest>> watchPendingRechargeRequests() {
    return _firestore
        .collection('walletRechargeRequests')
        .where('status', isEqualTo: WalletRechargeStatus.pending.value)
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map(
          (snap) => snap.docs.map(WalletRechargeRequest.fromDoc).toList(),
        );
  }

  Stream<List<WalletWithdrawalRequest>> watchMyWithdrawalRequests(
    String driverId,
  ) {
    return _firestore
        .collection('walletWithdrawalRequests')
        .where('driverId', isEqualTo: driverId)
        .orderBy('createdAt', descending: true)
        .limit(40)
        .snapshots()
        .map(
          (snap) => snap.docs.map(WalletWithdrawalRequest.fromDoc).toList(),
        );
  }

  Stream<List<WalletWithdrawalRequest>> watchWithdrawalRequests({
    String? status,
    int limit = 100,
  }) {
    Query<Map<String, dynamic>> query =
        _firestore.collection('walletWithdrawalRequests');
    if (status != null && status.isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    }
    return query
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => snap.docs.map(WalletWithdrawalRequest.fromDoc).toList(),
        );
  }

  Stream<List<WalletRechargeRequest>> watchRecentRechargeRequests({
    int limit = 200,
  }) {
    return _firestore
        .collection('walletRechargeRequests')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map(WalletRechargeRequest.fromDoc).toList());
  }

  Stream<List<WalletWithdrawalRequest>> watchRecentWithdrawalRequests({
    int limit = 200,
  }) {
    return _firestore
        .collection('walletWithdrawalRequests')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => snap.docs.map(WalletWithdrawalRequest.fromDoc).toList(),
        );
  }

  Future<({String requestId, String referenceId})> submitWithdrawalRequest({
    required int amountIqd,
    required String method,
    required String destinationName,
    required String destinationAccount,
  }) async {
    final result =
        await _functions.httpsCallable('submitWalletWithdrawalRequest').call({
      'amountIqd': amountIqd,
      'method': method,
      'destinationName': destinationName.trim(),
      'destinationAccount': destinationAccount.trim(),
    });
    final data = Map<String, dynamic>.from(result.data as Map? ?? {});
    return (
      requestId: data['requestId'] as String? ?? '',
      referenceId: data['referenceId'] as String? ?? '',
    );
  }

  Future<void> cancelWithdrawalRequest(String requestId) async {
    await _functions.httpsCallable('cancelWalletWithdrawalRequest').call({
      'requestId': requestId,
    });
  }

  Future<void> reviewWithdrawalRequest({
    required String requestId,
    required String action,
    String adminNote = '',
    String rejectionReason = '',
  }) async {
    await _functions.httpsCallable('reviewWalletWithdrawalRequest').call({
      'requestId': requestId,
      'action': action,
      'adminNote': adminNote.trim(),
      'rejectionReason': rejectionReason.trim(),
    });
  }

  Future<void> processWithdrawalRequest({
    required String requestId,
    String adminNote = '',
  }) async {
    await _functions.httpsCallable('processWalletWithdrawalRequest').call({
      'requestId': requestId,
      'adminNote': adminNote.trim(),
    });
  }

  Future<void> completeWithdrawalRequest({
    required String requestId,
    String adminNote = '',
    String receiptStoragePath = '',
  }) async {
    await _functions.httpsCallable('completeWalletWithdrawalRequest').call({
      'requestId': requestId,
      'adminNote': adminNote.trim(),
      'receiptStoragePath': receiptStoragePath.trim(),
    });
  }

  Future<void> uploadAndCompleteWithdrawal({
    required String requestId,
    required String driverId,
    required Uint8List bytes,
    String contentType = 'image/jpeg',
    String adminNote = '',
  }) async {
    if (bytes.isEmpty) {
      throw StateError('Transfer receipt is required.');
    }
    final type = contentType.startsWith('image/') ? contentType : 'image/jpeg';
    final ext = type.contains('png')
        ? 'png'
        : type.contains('webp')
            ? 'webp'
            : 'jpg';
    final path = 'wallet_withdrawals/$driverId/$requestId.$ext';
    await _storage.ref(path).putData(
          bytes,
          SettableMetadata(contentType: type),
        );
    await completeWithdrawalRequest(
      requestId: requestId,
      adminNote: adminNote,
      receiptStoragePath: path,
    );
  }

  Future<Uint8List> loadReceiptBytes(String storagePath) async {
    final path = storagePath.trim();
    if (!path.startsWith('wallet_withdrawals/')) {
      throw StateError('Receipt not found.');
    }
    final data = await _storage.ref(path).getData(10 * 1024 * 1024);
    if (data == null || data.isEmpty) {
      throw StateError('Receipt not found.');
    }
    return data;
  }

  Future<({String cardNumber, String cardLast4, String cardholderName})>
      getWithdrawalCardForAdmin(String requestId) async {
    final result =
        await _functions.httpsCallable('getWithdrawalCardForAdmin').call({
      'requestId': requestId,
    });
    final data = Map<String, dynamic>.from(result.data as Map? ?? {});
    return (
      cardNumber: data['cardNumber'] as String? ?? '',
      cardLast4: data['cardLast4'] as String? ?? '',
      cardholderName: data['cardholderName'] as String? ?? '',
    );
  }

  Future<String> uploadRechargeScreenshot({
    required String driverId,
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    final id = const Uuid().v4();
    final ref = _storage
        .ref()
        .child('wallet_recharges')
        .child(driverId)
        .child('$id.jpg');
    await ref.putData(bytes, SettableMetadata(contentType: contentType));
    return ref.getDownloadURL();
  }

  Future<void> submitRechargeRequest({
    required int amountIqd,
    required WalletRechargeMethod method,
    required String screenshotUrl,
    String referenceNumber = '',
    String notes = '',
  }) async {
    await _functions.httpsCallable('submitWalletRechargeRequest').call({
      'amountIqd': amountIqd,
      'method': method.value,
      'screenshotUrl': screenshotUrl,
      'referenceNumber': referenceNumber.trim(),
      'notes': notes.trim(),
    });
  }

  Stream<List<WalletLedgerEntry>> watchRecentLedger({int limit = 500}) {
    return _firestore
        .collection('walletLedger')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => snap.docs.map(WalletLedgerEntry.fromDoc).toList(),
        );
  }

  Future<void> reviewRechargeRequest({
    required String requestId,
    required bool approve,
    String rejectionReason = '',
    int? approvedAmountIqd,
  }) async {
    await _functions.httpsCallable('reviewWalletRechargeRequest').call({
      'requestId': requestId,
      'approve': approve,
      'rejectionReason': rejectionReason.trim(),
      if (approvedAmountIqd != null) 'approvedAmountIqd': approvedAmountIqd,
    });
  }

  Future<Map<String, dynamic>> adjustWallet({
    required String driverId,
    required int amountIqd,
    required String note,
    bool promotional = false,
    String idempotencyKey = '',
  }) async {
    final key = idempotencyKey.trim().isNotEmpty
        ? idempotencyKey.trim()
        : const Uuid().v4();
    final result = await _functions.httpsCallable('adjustDriverWallet').call({
      'driverId': driverId,
      'amountIqd': amountIqd,
      'note': note.trim(),
      'idempotencyKey': key,
      if (promotional) 'promotional': true,
    });
    return Map<String, dynamic>.from(result.data as Map? ?? const {});
  }

  Future<void> saveConfig(WalletConfig config) async {
    await _functions.httpsCallable('saveWalletConfig').call(config.toMap());
  }

  /// Backfill `walletBalanceIqd` / `walletStatus` on drivers missing them.
  Future<({int updated, int total})> ensureDriverWallets() async {
    final result =
        await _functions.httpsCallable('ensureDriverWallets').call();
    final data = Map<String, dynamic>.from(result.data as Map? ?? {});
    return (
      updated: (data['updated'] as num?)?.toInt() ?? 0,
      total: (data['total'] as num?)?.toInt() ?? 0,
    );
  }
}
