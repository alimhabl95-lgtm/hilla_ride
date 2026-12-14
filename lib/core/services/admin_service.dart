import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/constants/hilla_constants.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/driver_directory.dart';
import 'package:hilla_ride/core/utils/geohash.dart';
import 'package:uuid/uuid.dart';

/// Profile photo is optional. An identity document is never sent from this form.
Map<String, Object> adminApprovedDriverPhotoFields({Uint8List? profilePhoto}) {
  if (profilePhoto == null || profilePhoto.isEmpty) return const {};
  return {'profilePhotoBase64': base64Encode(profilePhoto)};
}

class AdminService {
  AdminService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  Stream<List<DriverProfile>> watchAllDrivers({
    int limit = 1000,
    bool liveLocation = false,
  }) {
    final stream = _firestore
        .collection('drivers')
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final drivers = snapshot.docs
          .map((doc) => DriverProfile.fromMap(doc.id, doc.data()))
          .where((driver) => !driver.isRemoved)
          .toList();
      drivers.sort((a, b) => a.uid.compareTo(b.uid));
      return drivers;
    });
    if (liveLocation) return stream;
    return _ignoreLocationChurn(stream);
  }

  /// Saved `drivers` documents only. No status, online, or limit filter.
  Stream<List<DriverProfile>> watchDriverRecords() {
    return _ignoreLocationChurn(
      _firestore.collection('drivers').snapshots().map((snapshot) {
        return _sortedForAdmin(_recordsFromSnapshot(snapshot));
      }),
    );
  }

  /// Saved driver files plus older accounts whose role is driver but who never
  /// got a `drivers/{uid}` document. Either snapshot updates the list.
  Stream<List<DriverProfile>> watchDriverDirectory() {
    return _ignoreLocationChurn(Stream.multi((controller) {
      QuerySnapshot<Map<String, dynamic>>? records;
      QuerySnapshot<Map<String, dynamic>>? users;

      void emit() {
        if (records == null || users == null) return;
        if (controller.isClosed) return;
        controller.add(
          _sortedForAdmin(
            mergeDriverDirectory(
              records: _recordsFromSnapshot(records!),
              roleUsers: [
                for (final doc in users!.docs)
                  if (_driverRole(doc.data()))
                    DriverProfile.fromUserAccount(doc.id, doc.data()),
              ],
            ),
          ),
        );
      }

      final recordSub = _firestore.collection('drivers').snapshots().listen(
        (snapshot) {
          records = snapshot;
          emit();
        },
        onError: controller.addError,
      );
      final userSub = _firestore
          .collection('users')
          .where('role', isEqualTo: UserRole.driver.value)
          .snapshots()
          .listen(
        (snapshot) {
          users = snapshot;
          emit();
        },
        onError: controller.addError,
      );
      controller.onCancel = () {
        recordSub.cancel();
        userSub.cancel();
      };
    }));
  }

  List<DriverProfile> _sortedForAdmin(List<DriverProfile> drivers) {
    final sorted = List<DriverProfile>.of(drivers);
    sorted.sort((a, b) => a.uid.compareTo(b.uid));
    return sorted;
  }

  /// Drops snapshots that only moved a driver's GPS pin.
  Stream<List<DriverProfile>> _ignoreLocationChurn(
    Stream<List<DriverProfile>> source,
  ) {
    return source.distinct((previous, next) {
      if (previous.length != next.length) return false;
      for (var i = 0; i < previous.length; i++) {
        if (previous[i].adminListSignature() != next[i].adminListSignature()) {
          return false;
        }
      }
      return true;
    });
  }

  List<DriverProfile> _recordsFromSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final drivers = <DriverProfile>[];
    for (final doc in snapshot.docs) {
      try {
        final driver = DriverProfile.fromMap(doc.id, doc.data());
        if (!driver.isRemoved) drivers.add(driver);
      } catch (_) {
        drivers.add(
          DriverProfile(
            uid: doc.id,
            phone: '',
            name: doc.id,
            vehicleType: '',
            vehiclePlate: '',
            licenseNumber: '',
            approvalStatus: DriverApprovalStatusX.fromString(
              doc.data()['approvalStatus']?.toString(),
            ),
            isOnline: false,
          ),
        );
      }
    }
    return drivers;
  }

  bool _driverRole(Map<String, dynamic> data) {
    return data['role']?.toString().trim().toLowerCase() == 'driver';
  }

  Stream<List<Ride>> watchActiveRides({int limit = 150}) {
    return _firestore
        .collection('rides')
        .where('status', whereIn: [
          RideStatus.searching.value,
          RideStatus.matched.value,
          RideStatus.accepted.value,
          RideStatus.inProgress.value,
          RideStatus.awaitingCashPayment.value,
        ])
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final rides = snapshot.docs
          .map((doc) => Ride.fromMap(doc.id, doc.data()))
          .toList();
      rides.sort((a, b) => (b.createdAt ?? DateTime.now())
          .compareTo(a.createdAt ?? DateTime.now()));
      return rides;
    });
  }

  Stream<List<Ride>> watchRecentRides({int limit = 50}) {
    return _firestore
        .collection('rides')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => Ride.fromMap(doc.id, doc.data()))
          .toList();
    });
  }

  Stream<List<Map<String, dynamic>>> watchRideAcceptanceEvents(String rideId) {
    if (rideId.trim().isEmpty) return Stream.value(const []);
    return _firestore
        .collection('rideAcceptanceEvents')
        .where('rideId', isEqualTo: rideId)
        .limit(20)
        .snapshots()
        .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
  }

  Stream<List<Ride>> watchRidesSince(DateTime start, {int limit = 500}) {
    return _firestore
        .collection('rides')
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Ride.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  Stream<List<Ride>> watchCompletedRidesSince(
    DateTime start, {
    int limit = 500,
  }) {
    return _firestore
        .collection('rides')
        .where('status', isEqualTo: RideStatus.completed.value)
        .where('completedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .orderBy('completedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Ride.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  /// Recent cancelled rides, newest first. Who cancelled is filtered in the UI.
  Stream<List<Ride>> watchCancelledRides({int limit = 300}) {
    return _firestore
        .collection('rides')
        .where('status', isEqualTo: RideStatus.cancelled.value)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Ride.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  Stream<List<Ride>> watchCancelledRidesSince(
    DateTime start, {
    int limit = 300,
  }) {
    return _firestore
        .collection('rides')
        .where('status', isEqualTo: RideStatus.cancelled.value)
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Ride.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  Stream<List<Announcement>> watchRecentAnnouncements({int limit = 40}) {
    return _firestore
        .collection('announcements')
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final items = snapshot.docs
          .map((doc) => Announcement.fromMap(doc.id, doc.data()))
          .toList();
      items.sort((a, b) {
        final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime);
      });
      return items;
    });
  }

  Stream<List<Announcement>> watchDriverDashboardAnnouncementsAdmin() {
    return _firestore.collection('announcements').limit(100).snapshots().map(
      (snapshot) {
        final items = snapshot.docs
            .map((doc) => Announcement.fromMap(doc.id, doc.data()))
            .where(
              (item) =>
                  item.showOnDriverDashboard &&
                  (item.audience == 'drivers' ||
                      item.audience == 'allDrivers'),
            )
            .toList();
        items.sort((a, b) {
          final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return bTime.compareTo(aTime);
        });
        return items;
      },
    );
  }

  Future<String> createDriverDashboardAnnouncement({
    required String title,
    required String body,
    required bool isActive,
    DateTime? startsAt,
    DateTime? expiresAt,
    String? imageUrl,
    String? iconKey,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in required.');

    final doc = await _firestore.collection('announcements').add({
      'audience': 'drivers',
      'title': title.trim(),
      'body': body.trim(),
      'showOnDriverDashboard': true,
      'isActive': isActive,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
      if (startsAt != null) 'startsAt': Timestamp.fromDate(startsAt),
      if (expiresAt != null) 'expiresAt': Timestamp.fromDate(expiresAt),
      if (imageUrl != null && imageUrl.trim().isNotEmpty)
        'imageUrl': imageUrl.trim(),
      'iconKey': (iconKey != null && iconKey.isNotEmpty) ? iconKey : 'directions_car',
      'showAsBanner': false,
    });
    return doc.id;
  }

  Future<void> updateDriverDashboardAnnouncement({
    required String id,
    required String title,
    required String body,
    required bool isActive,
    DateTime? startsAt,
    DateTime? expiresAt,
    String? imageUrl,
    String? iconKey,
    bool clearStartsAt = false,
    bool clearExpiresAt = false,
  }) async {
    final payload = <String, dynamic>{
      'title': title.trim(),
      'body': body.trim(),
      'isActive': isActive,
      'showOnDriverDashboard': true,
      'audience': 'drivers',
    };
    if (clearStartsAt) {
      payload['startsAt'] = FieldValue.delete();
    } else if (startsAt != null) {
      payload['startsAt'] = Timestamp.fromDate(startsAt);
    }
    if (clearExpiresAt) {
      payload['expiresAt'] = FieldValue.delete();
    } else if (expiresAt != null) {
      payload['expiresAt'] = Timestamp.fromDate(expiresAt);
    }
    if (imageUrl == null || imageUrl.trim().isEmpty) {
      payload['imageUrl'] = FieldValue.delete();
    } else {
      payload['imageUrl'] = imageUrl.trim();
    }
    payload['iconKey'] =
        (iconKey != null && iconKey.isNotEmpty) ? iconKey : 'directions_car';
    payload['showAsBanner'] = false;
    await _firestore.collection('announcements').doc(id).update(payload);
  }

  Future<void> deleteDriverDashboardAnnouncement(String id) async {
    await deleteAnnouncement(id);
  }

  Future<void> saveAnnouncement({
    required String id,
    required String title,
    required String body,
    required bool isActive,
  }) async {
    await _firestore.collection('announcements').doc(id).update({
      'title': title.trim(),
      'body': body.trim(),
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> setAnnouncementActive({
    required String id,
    required bool isActive,
  }) async {
    await _firestore.collection('announcements').doc(id).update({
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteAnnouncement(String id) async {
    final ref = _firestore.collection('announcements').doc(id);
    final snap = await ref.get();
    final promotionId = '${snap.data()?['promotionId'] ?? ''}'.trim();
    await ref.delete();
    if (promotionId.isEmpty) return;
    try {
      await _firestore.collection('promotions').doc(promotionId).update({
        'homeAd.enabled': false,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Stream<List<Announcement>> watchCustomerHomeAnnouncementsAdmin() {
    return _firestore.collection('announcements').limit(100).snapshots().map(
      (snapshot) {
        final items = snapshot.docs
            .map((doc) => Announcement.fromMap(doc.id, doc.data()))
            .where(
              (item) =>
                  !item.showOnDriverDashboard &&
                  (item.audience == 'customers' ||
                      item.audience == 'allCustomers' ||
                      item.audience == 'customer'),
            )
            .toList();
        items.sort((a, b) {
          final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return bTime.compareTo(aTime);
        });
        return items;
      },
    );
  }

  Future<String> createCustomerHomeAnnouncement({
    required String title,
    required String body,
    required bool isActive,
    String iconKey = 'local_offer',
    String? imageUrl,
    DateTime? startsAt,
    DateTime? expiresAt,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in required.');
    final doc = await _firestore.collection('announcements').add({
      'audience': 'customers',
      'title': title.trim(),
      'body': body.trim(),
      'showAsBanner': true,
      'showOnDriverDashboard': false,
      'iconKey': iconKey,
      'isActive': isActive,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
      if (imageUrl != null && imageUrl.trim().isNotEmpty) 'imageUrl': imageUrl.trim(),
      if (startsAt != null) 'startsAt': Timestamp.fromDate(startsAt),
      if (expiresAt != null) 'expiresAt': Timestamp.fromDate(expiresAt),
    });
    return doc.id;
  }

  Future<void> updateCustomerHomeAnnouncement({
    required String id,
    required String title,
    required String body,
    required bool isActive,
    String? iconKey,
    String? imageUrl,
    DateTime? startsAt,
    DateTime? expiresAt,
    bool clearStartsAt = false,
    bool clearExpiresAt = false,
  }) async {
    final payload = <String, dynamic>{
      'title': title.trim(),
      'body': body.trim(),
      'isActive': isActive,
      'audience': 'customers',
      'showAsBanner': true,
      'showOnDriverDashboard': false,
    };
    if (iconKey != null && iconKey.isNotEmpty) {
      payload['iconKey'] = iconKey;
    }
    if (imageUrl != null) {
      if (imageUrl.trim().isEmpty) {
        payload['imageUrl'] = FieldValue.delete();
      } else {
        payload['imageUrl'] = imageUrl.trim();
      }
    }
    if (clearStartsAt) {
      payload['startsAt'] = FieldValue.delete();
    } else if (startsAt != null) {
      payload['startsAt'] = Timestamp.fromDate(startsAt);
    }
    if (clearExpiresAt) {
      payload['expiresAt'] = FieldValue.delete();
    } else if (expiresAt != null) {
      payload['expiresAt'] = Timestamp.fromDate(expiresAt);
    }
    await _firestore.collection('announcements').doc(id).update(payload);
  }

  Future<void> deleteCustomerHomeAnnouncement(String id) async {
    await _firestore.collection('announcements').doc(id).delete();
  }

  Stream<List<Ride>> watchRidesByStatus(
    RideStatus status, {
    int limit = 40,
  }) {
    return _firestore
        .collection('rides')
        .where('status', isEqualTo: status.value)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => Ride.fromMap(doc.id, doc.data()))
          .toList();
    });
  }

  Stream<List<Ride>> watchRidesForDriver(String driverId, {int limit = 200}) {
    return _firestore
        .collection('rides')
        .where('driverId', isEqualTo: driverId)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => Ride.fromMap(doc.id, doc.data()))
          .toList();
    });
  }

  Stream<List<AppUser>> watchCustomers({int limit = 1000}) {
    return _firestore
        .collection('users')
        .where('role', isEqualTo: UserRole.customer.value)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final users = snapshot.docs
          .map((doc) => AppUser.fromMap(doc.id, doc.data()))
          .toList();
      users.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      return users;
    });
  }

  Future<void> setCustomerBlocked({
    required String userId,
    required bool blocked,
  }) async {
    await _firestore.collection('users').doc(userId).update({
      'isBlocked': blocked,
      'blockedAt': blocked ? FieldValue.serverTimestamp() : null,
    });
  }

  /// Admin-assisted customer password reset. Password is sent only to Auth; never stored in Firestore.
  Future<void> resetCustomerPassword({
    required String customerId,
    required String newPassword,
    required String confirmPassword,
    required String reason,
  }) async {
    await _functions.httpsCallable('adminResetCustomerPassword').call({
      'customerId': customerId,
      'newPassword': newPassword,
      'confirmPassword': confirmPassword,
      'reason': reason.trim(),
    });
  }

  /// Admin-assisted driver password reset (callable not deployed until approval).
  Future<void> resetDriverPassword({
    required String driverId,
    required String newPassword,
    required String confirmPassword,
    required String reason,
    bool mustChangePassword = false,
  }) async {
    await _functions.httpsCallable('adminResetDriverPassword').call({
      'driverId': driverId,
      'newPassword': newPassword,
      'confirmPassword': confirmPassword,
      'reason': reason.trim(),
      if (mustChangePassword) 'mustChangePassword': true,
    });
  }

  /// Issues a temporary driver password from the server (not deployed until approval).
  Future<String?> resetDriverPasswordTemporary({
    required String driverId,
    required String reason,
  }) async {
    final result = await _functions.httpsCallable('adminResetDriverPassword').call({
      'driverId': driverId,
      'reason': reason.trim(),
      'generateTemporaryPassword': true,
    });
    final data = result.data;
    if (data is Map) {
      return data['temporaryPassword'] as String?;
    }
    return null;
  }

  /// Admin-assisted phone change for customer or driver; preserves Auth uid.
  Future<void> updateUserPhone({
    required String userId,
    required String newPhone,
    required String reason,
    String? role,
  }) async {
    await _functions.httpsCallable('adminUpdateUserPhone').call({
      'userId': userId,
      'newPhone': newPhone.trim(),
      'reason': reason.trim(),
      if (role != null && role.isNotEmpty) 'role': role,
    });
  }

  Future<void> adminCancelActiveRide({
    required String rideId,
    required String reason,
  }) async {
    await _functions.httpsCallable('adminCancelActiveRide').call({
      'rideId': rideId.trim(),
      'reason': reason.trim(),
    });
  }

  Future<void> updateCustomerProfile({
    required String userId,
    required String name,
  }) async {
    await _firestore.collection('users').doc(userId).set({
      'name': name.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<AppUser?> getUser(String uid) async {
    final doc = await _firestore.collection('users').doc(uid).get();
    if (!doc.exists || doc.data() == null) return null;
    return AppUser.fromMap(doc.id, doc.data()!);
  }

  Future<DriverProfile?> getDriver(String uid, {bool fromServer = false}) async {
    final doc = await _firestore.collection('drivers').doc(uid).get(
          fromServer ? const GetOptions(source: Source.server) : null,
        );
    if (!doc.exists || doc.data() == null) return null;
    return DriverProfile.fromMap(doc.id, doc.data()!);
  }

  Stream<DriverProfile?> watchDriver(String driverId) {
    return _firestore.collection('drivers').doc(driverId).snapshots().map(
      (snapshot) {
        if (!snapshot.exists || snapshot.data() == null) return null;
        return DriverProfile.fromMap(snapshot.id, snapshot.data()!);
      },
    );
  }

  Future<void> markProfitsReceived({
    required String driverId,
    required String receivedByUid,
  }) async {
    final ref = _firestore.collection('drivers').doc(driverId);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists || snapshot.data() == null) {
        throw StateError('driver_not_found');
      }

      final data = snapshot.data()!;
      final outstanding = data.containsKey('outstandingPlatformCommissionIqd')
          ? (data['outstandingPlatformCommissionIqd'] as num?)?.toInt() ?? 0
          : (data['totalPlatformCommissionIqd'] as num?)?.toInt() ?? 0;
      if (outstanding <= 0) return;

      final outstandingDriverEarnings =
          data.containsKey('outstandingDriverEarningsIqd')
              ? (data['outstandingDriverEarningsIqd'] as num?)?.toInt() ?? 0
              : (data['totalDriverEarningsIqd'] as num?)?.toInt() ?? 0;

      final settlementRef = ref.collection('profit_settlements').doc();
      transaction.set(settlementRef, {
        'amountIqd': outstanding,
        'driverEarningsIqd': outstandingDriverEarnings,
        'receivedAt': FieldValue.serverTimestamp(),
        'receivedBy': receivedByUid,
      });
      transaction.update(ref, {
        'outstandingPlatformCommissionIqd': 0,
        'outstandingDriverEarningsIqd': 0,
        'lastProfitReceivedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Stream<List<DriverBonus>> watchAllDriverBonuses({int limit = 100}) {
    return _firestore
        .collectionGroup('bonuses')
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final bonuses = snapshot.docs.map((doc) {
        return DriverBonus.fromMap(
          doc.id,
          doc.reference.parent.parent?.id ?? '',
          doc.data(),
        );
      }).toList();
      bonuses.sort(
        (a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
      );
      return bonuses;
    });
  }

  Future<void> grantDriverBonus({
    required String driverId,
    required int amountIqd,
    required String reason,
    required String grantedByUid,
  }) async {
    if (amountIqd <= 0) {
      throw ArgumentError.value(amountIqd, 'amountIqd', 'Must be positive');
    }

    final driverRef = _firestore.collection('drivers').doc(driverId);
    final bonusRef = driverRef.collection('bonuses').doc();
    final batch = _firestore.batch();

    batch.set(bonusRef, {
      'amountIqd': amountIqd,
      'reason': reason.trim(),
      'createdBy': grantedByUid,
      'createdAt': FieldValue.serverTimestamp(),
      'isPaid': false,
    });
    batch.update(driverRef, {
      'pendingBonusIqd': FieldValue.increment(amountIqd),
      'totalBonusGrantedIqd': FieldValue.increment(amountIqd),
    });

    await batch.commit();
  }

  Future<void> markBonusPaid({
    required String driverId,
    required String bonusId,
  }) async {
    final driverRef = _firestore.collection('drivers').doc(driverId);
    final bonusRef = driverRef.collection('bonuses').doc(bonusId);

    await _firestore.runTransaction((transaction) async {
      final bonusSnap = await transaction.get(bonusRef);
      if (!bonusSnap.exists || bonusSnap.data() == null) {
        throw StateError('bonus_not_found');
      }

      final data = bonusSnap.data()!;
      if (data['isPaid'] as bool? ?? false) return;

      final amount = (data['amountIqd'] as num?)?.toInt() ?? 0;
      transaction.update(bonusRef, {
        'isPaid': true,
        'paidAt': FieldValue.serverTimestamp(),
      });
      transaction.update(driverRef, {
        'pendingBonusIqd': FieldValue.increment(-amount),
      });
    });
  }

  Stream<List<Ride>> watchDriverReviews({int limit = 100}) {
    return _firestore
        .collection('rides')
        .orderBy('completedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => Ride.fromMap(doc.id, doc.data()))
          .where((ride) => ride.driverRating != null)
          .toList();
    });
  }

  Stream<List<DriverProfile>> watchOnlineDrivers() {
    return _firestore
        .collection('drivers')
        .where('isOnline', isEqualTo: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => DriverProfile.fromMap(doc.id, doc.data()))
          .where(
            (driver) =>
                driver.isApproved && !driver.isBlocked && !driver.isRemoved,
          )
          .toList();
    });
  }

  Future<void> deleteUserAccount(String userId) async {
    if (userId.startsWith('fake_')) {
      await _deleteUserAccountLocally(userId);
      return;
    }

    final userRef = _firestore.collection('users').doc(userId);
    final driverRef = _firestore.collection('drivers').doc(userId);
    final userDoc = await userRef.get();
    final driverDoc = await driverRef.get();

    if (!userDoc.exists && !driverDoc.exists) {
      return;
    }

    final userData = userDoc.data();
    final driverData = driverDoc.data();
    var role = userData?['role'] as String? ?? '';
    var phone = (userData?['phone'] as String? ?? '').trim();

    if (role.isEmpty && driverDoc.exists) {
      role = UserRole.driver.value;
    }
    if (phone.isEmpty && driverData != null) {
      phone = (driverData['phone'] as String? ?? '').trim();
    }

    if (role == UserRole.manager.value || role == UserRole.assistant.value) {
      throw StateError('admin_account_protected');
    }
    if (role.isEmpty) {
      throw StateError('account_role_missing');
    }

    FirebaseFunctionsException? cloudError;
    try {
      final result = await _functions
          .httpsCallable(
            'deleteUserAccount',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 45)),
          )
          .call({
        'userId': userId,
        'phone': phone,
        'role': role,
      });
      if (_callableSucceeded(result.data)) {
        return;
      }
      cloudError = FirebaseFunctionsException(
        code: 'failed-precondition',
        message: 'Delete did not complete. Try again.',
      );
    } on FirebaseFunctionsException catch (error) {
      cloudError = error;
    }

    if (await _accountDocsGone(userRef, driverRef)) {
      return;
    }

    try {
      await _deleteUserAccountLocally(userId);
    } catch (_) {
      if (await _accountDocsGone(userRef, driverRef)) {
        return;
      }
      throw cloudError;
    }

    if (phone.isNotEmpty) {
      try {
        await _functions.httpsCallable('cleanupReleasedPhoneAuth').call({
          'phone': phone,
        });
      } catch (_) {
        // The profile is already gone. Login cleanup can be retried later.
      }
    }
  }

  Future<bool> _accountDocsGone(
    DocumentReference<Map<String, dynamic>> userRef,
    DocumentReference<Map<String, dynamic>> driverRef,
  ) async {
    final user = await userRef.get();
    final driver = await driverRef.get();
    return !user.exists && !driver.exists;
  }

  bool _callableSucceeded(dynamic data) {
    if (data is! Map) return false;
    final payload = Map<String, dynamic>.from(data);
    return payload['ok'] == true;
  }

  Future<void> syncDriverDocumentsFromStorage(String driverId) async {
    await _functions.httpsCallable('syncDriverDocumentsFromStorage').call({
      'driverId': driverId,
    });
  }

  Future<void> _deleteCollection(CollectionReference<Map<String, dynamic>> ref) async {
    while (true) {
      final snapshot = await ref.limit(200).get();
      if (snapshot.docs.isEmpty) {
        return;
      }

      final batch = _firestore.batch();
      for (final doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
  }

  Future<void> _deleteDriverLocally(String driverId) async {
    final driverRef = _firestore.collection('drivers').doc(driverId);
    final driverDoc = await driverRef.get();
    if (!driverDoc.exists) {
      return;
    }

    try {
      await _deleteCollection(driverRef.collection('bonuses'));
    } catch (_) {}
    try {
      await _deleteCollection(driverRef.collection('profit_settlements'));
    } catch (_) {}
    await driverRef.delete();
  }

  Future<void> _deleteUserAccountLocally(String userId) async {
    if (userId.startsWith('fake_')) {
      await _deleteDriverLocally(userId);
      return;
    }

    final userRef = _firestore.collection('users').doc(userId);
    final driverRef = _firestore.collection('drivers').doc(userId);
    final userDoc = await userRef.get();
    final driverDoc = await driverRef.get();
    if (!userDoc.exists && !driverDoc.exists) {
      return;
    }

    var phone = '';
    if (userDoc.exists && userDoc.data() != null) {
      final data = userDoc.data()!;
      final role = data['role'] as String? ?? '';
      if (role == UserRole.manager.value || role == UserRole.assistant.value) {
        throw StateError('admin_account_protected');
      }
      phone = (data['phone'] as String? ?? '').trim();
    }
    if (phone.isEmpty && driverDoc.data() != null) {
      phone = (driverDoc.data()?['phone'] as String? ?? '').trim();
    }

    if (userDoc.exists) {
      try {
        await _deleteCollection(userRef.collection('saved_places'));
      } catch (_) {
        // Continue even if saved places cannot be listed/deleted.
      }
    }

    if (driverDoc.exists) {
      await _deleteDriverLocally(userId);
    }

    if (userDoc.exists) {
      await userRef.delete();
    }

    if (phone.isNotEmpty) {
      final phoneKey = phone.replaceAll(RegExp(r'\D'), '');
      await _firestore.collection('released_phones').doc(phoneKey).set({
        'phone': phone,
        'previousUid': userId,
        'releasedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> removeCustomer(String userId) => deleteUserAccount(userId);

  /// Creates an approved driver who can sign in with [phone] and [password].
  ///
  /// Promotional balance uses the existing registration-bonus credit and stays
  /// locked from withdrawal. A zero amount creates the account with no credit.
  Future<String> createApprovedDriver({
    required String name,
    required String phone,
    required String password,
    required int age,
    required String vehicleColor,
    String vehicleColorNote = '',
    required String vehiclePlate,
    required String provinceId,
    required String districtId,
    required String subDistrictId,
    Uint8List? profilePhoto,
    required int promotionalBalanceIqd,
  }) async {
    final result = await _functions
        .httpsCallable(
          'createApprovedDriver',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
        )
        .call({
          'name': name.trim(),
          'phone': phone.trim(),
          'password': password,
          'age': age,
          'vehicleColor': vehicleColor.trim(),
          if (vehicleColorNote.trim().isNotEmpty)
            'vehicleColorNote': vehicleColorNote.trim(),
          'vehiclePlate': vehiclePlate.trim(),
          'provinceId': provinceId,
          'districtId': districtId,
          'subDistrictId': subDistrictId,
          ...adminApprovedDriverPhotoFields(profilePhoto: profilePhoto),
          'promotionalBalanceIqd': promotionalBalanceIqd,
        });
    final data = Map<String, dynamic>.from(result.data as Map);
    final uid = data['uid'] as String? ?? '';
    if (uid.isEmpty) {
      throw StateError('driver_create_failed');
    }
    return uid;
  }

  /// Replaces only the driver's profile photo. Identity documents stay as they are.
  Future<void> setDriverProfilePhoto({
    required String driverId,
    required Uint8List profilePhoto,
  }) async {
    if (profilePhoto.isEmpty) {
      throw ArgumentError.value(profilePhoto, 'profilePhoto', 'Photo is empty');
    }
    await _functions
        .httpsCallable(
          'adminSetDriverProfilePhoto',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
        )
        .call({
          'driverId': driverId,
          'profilePhotoBase64': base64Encode(profilePhoto),
        });
  }

  Future<void> removeDriver(String driverId) => deleteUserAccount(driverId);

  /// Hides the driver from dispatch and the admin list.
  ///
  /// The account, wallet, and ride history stay in Firestore.
  Future<void> archiveDriver(String driverId) async {
    final driverRef = _firestore.collection('drivers').doc(driverId);
    final userRef = _firestore.collection('users').doc(driverId);
    final driverDoc = await driverRef.get();
    final userDoc = await userRef.get();
    if (!driverDoc.exists && !userDoc.exists) {
      throw StateError('account_not_found');
    }
    if (userDoc.exists) {
      final role = userDoc.data()?['role'] as String? ?? '';
      if (role == UserRole.manager.value || role == UserRole.assistant.value) {
        throw StateError('admin_account_protected');
      }
    }
    if (driverDoc.exists) {
      await driverRef.update({
        'isRemoved': true,
        'isOnline': false,
        'removedAt': FieldValue.serverTimestamp(),
      });
    }
    if (userDoc.exists) {
      await userRef.update({
        'isRemoved': true,
        'removedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<DriverProfile> createFakeDriver({
    required String name,
    required String vehiclePlate,
    required String vehicleType,
    required String createdByUid,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Name is required');
    }

    const uuid = Uuid();
    final driverId = 'fake_${uuid.v4()}';
    final ref = _firestore.collection('drivers').doc(driverId);
    final workDistrict = BabilRegions.customerDistrict;
    final workSub = workDistrict.subDistricts.first;
    final lat = workSub.center.latitude;
    final lng = workSub.center.longitude;
    final data = {
      'name': trimmedName,
      'phone': '',
      'vehicleType': vehicleType.trim().isEmpty ? 'Tuk-Tuk' : vehicleType.trim(),
      'vehiclePlate': vehiclePlate.trim(),
      'vehicleColor': '',
      'licenseNumber': 'FAKE',
      'approvalStatus': DriverApprovalStatus.approved.value,
      'isOnline': false,
      'isBlocked': false,
      'isRemoved': false,
      'isFakeDriver': true,
      'autoAcceptRides': true,
      'createdBy': createdByUid,
      'assignedDistrictId': workDistrict.id,
      'assignedSubDistrictId': workSub.id,
      'latitude': lat,
      'longitude': lng,
      'geohash': Geohash.encode(lat, lng),
      'locationUpdatedAt': FieldValue.serverTimestamp(),
      'cancelledRidesCount': 0,
      'completedRidesCount': 0,
      'createdAt': FieldValue.serverTimestamp(),
    };

    await ref.set(data);
    final snapshot = await ref.get();
    return DriverProfile.fromMap(driverId, snapshot.data()!);
  }

  Future<void> setFakeDriverOnline({
    required String driverId,
    required bool isOnline,
  }) async {
    final ref = _firestore.collection('drivers').doc(driverId);
    final snapshot = await ref.get();
    if (!snapshot.exists || snapshot.data() == null) {
      throw StateError('driver_not_found');
    }

    final data = snapshot.data()!;
    if ((data['isFakeDriver'] as bool?) != true) {
      throw StateError('not_fake_driver');
    }
    if (data['isRemoved'] as bool? ?? false) {
      throw StateError('removed');
    }
    if (data['isBlocked'] as bool? ?? false) {
      throw StateError('blocked');
    }

    if (isOnline) {
      final districtId = data['assignedDistrictId'] as String? ?? '';
      final subDistrictId = data['assignedSubDistrictId'] as String? ?? '';
      double lat = (data['latitude'] as num?)?.toDouble() ??
          HillaConstants.cityCenter.latitude;
      double lng = (data['longitude'] as num?)?.toDouble() ??
          HillaConstants.cityCenter.longitude;
      if (districtId.isNotEmpty) {
        final sub = BabilRegions.subDistrictById(
          districtId,
          subDistrictId.isNotEmpty
              ? subDistrictId
              : BabilRegions.districtById(districtId).subDistricts.first.id,
        );
        lat = sub.center.latitude;
        lng = sub.center.longitude;
      }
      await ref.update({
        'isOnline': true,
        'latitude': lat,
        'longitude': lng,
        'geohash': Geohash.encode(lat, lng),
        'locationUpdatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await ref.update({'isOnline': false});
    }
  }

  Future<void> setDriverWorkDistrict({
    required String driverId,
    required String districtId,
    String? subDistrictId,
  }) async {
    final district = BabilRegions.districtById(districtId);
    final sub = subDistrictId == null || subDistrictId.isEmpty
        ? district.subDistricts.first
        : BabilRegions.subDistrictById(districtId, subDistrictId);
    final lat = sub.center.latitude;
    final lng = sub.center.longitude;

    final ref = _firestore.collection('drivers').doc(driverId);
    final existing = await ref.get();
    if (!existing.exists) {
      throw StateError('driver_profile_missing');
    }
    await ref.update({
      'assignedDistrictId': district.id,
      'assignedSubDistrictId': sub.id,
      'latitude': lat,
      'longitude': lng,
      'geohash': Geohash.encode(lat, lng),
      'locationUpdatedAt': FieldValue.serverTimestamp(),
      'hasActiveRide': false,
    });
  }
}
