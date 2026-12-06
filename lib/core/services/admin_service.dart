import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/constants/hilla_constants.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/utils/geohash.dart';
import 'package:uuid/uuid.dart';

class AdminService {
  AdminService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  Stream<List<DriverProfile>> watchAllDrivers({int limit = 1000}) {
    return _firestore
        .collection('drivers')
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => DriverProfile.fromMap(doc.id, doc.data()))
          .where((driver) => !driver.isRemoved)
          .toList();
    });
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

  Stream<List<Ride>> watchRidesForDriver(String driverId) {
    return _firestore
        .collection('rides')
        .where('driverId', isEqualTo: driverId)
        .snapshots()
        .map((snapshot) {
      final rides = snapshot.docs
          .map((doc) => Ride.fromMap(doc.id, doc.data()))
          .toList();
      rides.sort(
        (a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
      );
      return rides;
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

  Future<AppUser?> getUser(String uid) async {
    final doc = await _firestore.collection('users').doc(uid).get();
    if (!doc.exists || doc.data() == null) return null;
    return AppUser.fromMap(doc.id, doc.data()!);
  }

  Future<DriverProfile?> getDriver(String uid) async {
    final doc = await _firestore.collection('drivers').doc(uid).get();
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
      throw StateError('account_not_found');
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
      final result = await _functions.httpsCallable('deleteUserAccount').call({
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

    try {
      await _deleteUserAccountLocally(userId);
    } catch (_) {
      throw cloudError ??
          FirebaseFunctionsException(
            code: 'failed-precondition',
            message: 'Could not delete this account.',
          );
    }

    if (phone.isNotEmpty) {
      try {
        await _functions.httpsCallable('cleanupReleasedPhoneAuth').call({
          'phone': phone,
        });
      } catch (_) {
        // Auth cleanup may still require cloud function permissions.
      }
    }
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
      throw StateError('driver_not_found');
    }

    await _deleteCollection(driverRef.collection('bonuses'));
    await _deleteCollection(driverRef.collection('profit_settlements'));
    await driverRef.delete();
  }

  Future<void> _deleteUserAccountLocally(String userId) async {
    if (userId.startsWith('fake_')) {
      await _deleteDriverLocally(userId);
      return;
    }

    final userRef = _firestore.collection('users').doc(userId);
    final userDoc = await userRef.get();
    if (!userDoc.exists || userDoc.data() == null) {
      throw StateError('account_not_found');
    }

    final data = userDoc.data()!;
    final role = data['role'] as String? ?? '';
    if (role == UserRole.manager.value || role == UserRole.assistant.value) {
      throw StateError('admin_account_protected');
    }

    final phone = (data['phone'] as String? ?? '').trim();

    try {
      await _deleteCollection(userRef.collection('saved_places'));
    } catch (_) {
      // Continue even if saved places cannot be listed/deleted.
    }

    try {
      final driverRef = _firestore.collection('drivers').doc(userId);
      if ((await driverRef.get()).exists) {
        await _deleteDriverLocally(userId);
      }
    } catch (_) {
      // Continue if driver cleanup fails; user profile removal is primary.
    }

    await userRef.delete();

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

  Future<void> removeDriver(String driverId) => deleteUserAccount(driverId);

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

    await _firestore.collection('drivers').doc(driverId).update({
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
