import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:hilla_ride/core/auth/auth_error_messages.dart';
import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/constants/map_presence_config.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/customer_account_lookup.dart';
import 'package:hilla_ride/core/models/ride_offline_sync.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/utils/android_location_disclosure.dart';
import 'package:hilla_ride/core/utils/perf_trace.dart';
import 'package:hilla_ride/core/utils/ride_location_utils.dart';
import 'package:hilla_ride/core/services/commission_service.dart';
import 'package:hilla_ride/core/services/monthly_prize_service.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:hilla_ride/core/services/app_client_version.dart';
import 'package:hilla_ride/core/services/driver_presence_foreground.dart';
import 'package:hilla_ride/core/services/driver_presence_publish.dart';
import 'package:hilla_ride/core/services/driver_presence_ready.dart';
import 'package:hilla_ride/core/services/approved_service_areas.dart';
import 'package:hilla_ride/core/services/customer_location_guard.dart';
import 'package:hilla_ride/core/services/local_places_service.dart';
import 'package:hilla_ride/core/services/pricing_service.dart';
import 'package:hilla_ride/core/services/promo_service.dart';
import 'package:hilla_ride/core/services/referral_service.dart';
import 'package:hilla_ride/core/services/ride_action_outbox.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/services/session_service.dart';
import 'package:hilla_ride/core/utils/geohash.dart';
import 'package:latlong2/latlong.dart';

class AuthService {
  AuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    SessionService? sessionService,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1'),
        _sessionService = sessionService ?? SessionService();

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  final SessionService _sessionService;

  SessionService get sessionService => _sessionService;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  Future<void> signOut() async {
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      await _sessionService.clearSession(uid);
    }
    await _auth.signOut();
  }

  /// Permanently deletes the signed-in customer or driver account and all data.
  Future<void> deleteMyAccount() async {
    if (_auth.currentUser == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'Not signed in.',
      );
    }
    await _functions.httpsCallable('deleteMyAccount').call();
    await signOut();
  }

  Future<UserCredential> signUpWithPhonePassword({
    required String phoneRaw,
    required String password,
    required String fullName,
    required UserRole role,
    String? email,
    int age = 18,
  }) async {
    if (!PhoneAuthCredentials.isValidPassword(password)) {
      throw FirebaseAuthException(
        code: 'weak-password',
        message: 'Password must be at least 6 characters.',
      );
    }

    final phone = PhoneAuthCredentials.normalizePhone(phoneRaw);
    final authEmail = PhoneAuthCredentials.toAuthEmail(phone);

    UserCredential credential;
    try {
      credential = await _auth.createUserWithEmailAndPassword(
        email: authEmail,
        password: password,
      );
    } on FirebaseAuthException catch (error) {
      if (error.code == 'email-already-in-use') {
        credential = await _retrySignupAfterReleasedPhone(
          phone: phone,
          authEmail: authEmail,
          password: password,
        );
      } else {
        rethrow;
      }
    }

    final user = credential.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'internal',
        message: 'Registration failed. Try again.',
      );
    }

    try {
      final trimmedName = fullName.trim();
      if (trimmedName.isNotEmpty && user.displayName != trimmedName) {
        await user.updateDisplayName(trimmedName);
      }

      await _createUserProfileAfterSignup(
        uid: user.uid,
        phone: phone,
        role: role,
        fullName: trimmedName,
        email: email,
        age: age,
      );
      await _sessionService.claimSession(user.uid);
    } catch (error) {
      try {
        await user.delete();
      } catch (_) {
        // Best effort cleanup if profile save fails.
      }
      if (error is FirebaseAuthException) {
        rethrow;
      }
      throw FirebaseAuthException(
        code: 'internal',
        message: 'Could not save account profile. Try again.',
      );
    }

    return credential;
  }

  Future<void> _createUserProfileAfterSignup({
    required String uid,
    required String phone,
    required UserRole role,
    required String fullName,
    String? email,
    int age = 18,
  }) async {
    final docRef = _firestore.collection('users').doc(uid);
    final existing = await docRef.get();
    if (existing.exists && existing.data() != null) {
      final data = existing.data()!;
      final patch = <String, dynamic>{};
      if (fullName.isNotEmpty && (data['name'] as String? ?? '').trim().isEmpty) {
        patch['name'] = fullName;
      }
      if (phone.isNotEmpty && (data['phone'] as String? ?? '').trim().isEmpty) {
        patch['phone'] = phone;
      }
      if (patch.isNotEmpty) {
        patch['role'] = role.value;
        if (role == UserRole.customer) {
          patch['age'] = (data['age'] as num?)?.toInt() ?? 0;
        }
        await docRef.set(patch, SetOptions(merge: true));
      }
      return;
    }

    await docRef.set({
      'phone': phone,
      'role': role.value,
      'name': fullName,
      'age': role == UserRole.customer ? 0 : age,
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      if (role == UserRole.customer) ...await _customerPromoFields(),
    });

    final phoneKey = phone.replaceAll(RegExp(r'\D'), '');
    if (phoneKey.isNotEmpty) {
      try {
        await _firestore.collection('released_phones').doc(phoneKey).delete();
      } catch (_) {
        // Best effort cleanup after successful registration.
      }
    }
  }

  Future<UserCredential> _retrySignupAfterReleasedPhone({
    required String phone,
    required String authEmail,
    required String password,
  }) async {
    final phoneKey = phone.replaceAll(RegExp(r'\D'), '');
    final released =
        await _firestore.collection('released_phones').doc(phoneKey).get();
    if (!released.exists) {
      throw FirebaseAuthException(
        code: 'email-already-in-use',
        message: 'An account with this phone number already exists.',
      );
    }

    try {
      await _functions.httpsCallable('cleanupReleasedPhoneAuth').call({
        'phone': phone,
      });
    } on FirebaseFunctionsException {
      throw FirebaseAuthException(
        code: 'email-already-in-use',
        message:
            'This phone number was deleted but is not ready for registration yet. Try again later.',
      );
    }

    try {
      return await _auth.createUserWithEmailAndPassword(
        email: authEmail,
        password: password,
      );
    } on FirebaseAuthException catch (error) {
      if (error.code == 'email-already-in-use') {
        throw FirebaseAuthException(
          code: 'email-already-in-use',
          message: 'An account with this phone number already exists.',
        );
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _customerPromoFields() async {
    final promoService = PromoService();
    await promoService.ensureFree3Exists();
    final config = await promoService.getPromoCode('FREE3');
    return promoService.signupPromoFields(config);
  }

  Future<void> _prepareWebAuthPersistence() async {
    if (!kIsWeb) return;
    try {
      await _auth.setPersistence(Persistence.INDEXED_DB);
    } catch (_) {
      try {
        await _auth.setPersistence(Persistence.LOCAL);
      } catch (_) {
        try {
          await _auth.setPersistence(Persistence.SESSION);
        } catch (_) {}
      }
    }
  }

  Future<UserCredential> signInWithPhonePassword({
    required String phoneRaw,
    required String password,
  }) async {
    final phone = PhoneAuthCredentials.normalizePhone(phoneRaw);
    final authEmail = PhoneAuthCredentials.toAuthEmail(phone);
    await _prepareWebAuthPersistence();
    final credential = await _auth.signInWithEmailAndPassword(
      email: authEmail,
      password: password,
    );

    final uid = credential.user?.uid;
    if (uid != null && !kIsWeb) {
      await _sessionService.claimSession(uid);
    }

    return credential;
  }

  /// Returns only a status. A failure is unavailable, never a new customer.
  Future<CustomerAccountStatus> lookupCustomerAccount(String phoneRaw) async {
    try {
      final result = await _functions
          .httpsCallable(
            'lookupCustomerAccount',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 12)),
          )
          .call({'phone': phoneRaw});
      final data = result.data;
      final status = data is Map ? data['status'] : null;
      return switch (status) {
        'customer' => CustomerAccountStatus.customer,
        'driver_only' => CustomerAccountStatus.driverOnly,
        'new' => CustomerAccountStatus.available,
        _ => CustomerAccountStatus.unavailable,
      };
    } catch (_) {
      return CustomerAccountStatus.unavailable;
    }
  }

  Future<void> sendPasswordResetEmail({required String email}) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> sendPasswordResetForPhone(String phoneRaw) async {
    final phone = PhoneAuthCredentials.normalizePhone(phoneRaw);
    final snapshot = await _firestore
        .collection('users')
        .where('phone', isEqualTo: phone)
        .limit(1)
        .get();

    if (snapshot.docs.isEmpty) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No account found for this phone number.',
      );
    }

    final authEmail = PhoneAuthCredentials.toAuthEmail(phone);
    await sendPasswordResetEmail(email: authEmail);
  }

  Future<String> requestPasswordResetLink(String phoneRaw) async {
    final phone = PhoneAuthCredentials.normalizePhone(phoneRaw);
    if (!PhoneAuthCredentials.isValidIraqiPhone(phoneRaw)) {
      throw FirebaseAuthException(
        code: 'invalid-phone',
        message: 'Enter a valid Iraqi phone number.',
      );
    }

    try {
      return await _requestPasswordResetLinkFromCallable(phone);
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'not-found') {
        throw FirebaseAuthException(
          code: 'user-not-found',
          message: error.message,
        );
      }
      rethrow;
    }
  }

  Future<void> resetPasswordByPhone({
    required String phoneRaw,
    required String newPassword,
  }) async {
    final phone = PhoneAuthCredentials.normalizePhone(phoneRaw);
    if (!PhoneAuthCredentials.isValidIraqiPhone(phoneRaw)) {
      throw FirebaseAuthException(
        code: 'invalid-phone',
        message: 'Enter a valid Iraqi phone number.',
      );
    }
    if (!PhoneAuthCredentials.isValidPassword(newPassword)) {
      throw FirebaseAuthException(
        code: 'weak-password',
        message: 'Password must be at least 6 characters.',
      );
    }

    try {
      final callable = _functions.httpsCallable('resetPasswordByPhone');
      await callable.call({
        'phone': phone,
        'newPassword': newPassword,
      });
    } on FirebaseFunctionsException catch (error) {
      throw authExceptionFromFunctions(error);
    }
  }

  Future<String> _requestPasswordResetLinkFromCallable(String phone) async {
    final callable = _functions.httpsCallable('requestPasswordReset');
    final result = await callable.call({'phone': phone});
    final data = Map<String, dynamic>.from(result.data as Map);
    final link = data['resetLink'] as String?;
    if (link == null || link.isEmpty) {
      throw FirebaseAuthException(
        code: 'reset-failed',
        message: 'Could not create password reset link.',
      );
    }
    return link;
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw StateError('Not signed in');
    }
    if (!PhoneAuthCredentials.isValidPassword(newPassword)) {
      throw FirebaseAuthException(
        code: 'weak-password',
        message: 'Password must be at least 6 characters.',
      );
    }

    final credential = EmailAuthProvider.credential(
      email: user.email!,
      password: currentPassword,
    );
    await user.reauthenticateWithCredential(credential);
    await user.updatePassword(newPassword);
  }

  Stream<bool> watchMustChangePassword(String uid) {
    return _firestore.collection('users').doc(uid).snapshots().map((doc) {
      return doc.data()?['mustChangePassword'] == true;
    });
  }

  /// Sets a new password for an admin-created driver on first sign-in.
  Future<void> completeRequiredPasswordChange(String newPassword) async {
    if (!PhoneAuthCredentials.isValidPassword(newPassword)) {
      throw FirebaseAuthException(
        code: 'weak-password',
        message: 'Password must be at least 6 characters.',
      );
    }
    await _functions.httpsCallable('completeRequiredPasswordChange').call({
      'newPassword': newPassword,
    });
  }

  Future<void> updateAccountPhone({
    required String currentPassword,
    required String newPhoneRaw,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw StateError('Not signed in');
    }

    final newPhone = PhoneAuthCredentials.normalizePhone(newPhoneRaw);

    final credential = EmailAuthProvider.credential(
      email: user.email!,
      password: currentPassword,
    );
    await user.reauthenticateWithCredential(credential);

    final callable = _functions.httpsCallable('updateAccountPhone');
    await callable.call({'newPhone': newPhone});
  }

  Future<void> updateUserProfileFields({
    required String name,
    int? age,
    String? gender,
    String? email,
    String? profilePhotoUrl,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Not signed in');
    }

    final payload = <String, dynamic>{
      'name': name.trim(),
      if (age != null) 'age': age,
      if (gender != null && gender.isNotEmpty) 'gender': gender,
      if (email != null) 'email': email.trim(),
      if (profilePhotoUrl != null && profilePhotoUrl.isNotEmpty)
        'profilePhotoUrl': profilePhotoUrl,
    };

    await _firestore.collection('users').doc(user.uid).set(
      payload,
      SetOptions(merge: true),
    );
  }

  Future<UserCredential> signInWithEmailPassword({
    required String email,
    required String password,
  }) async {
    return _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<AppUser?> getCurrentProfile() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    final doc = await _firestore.collection('users').doc(user.uid).get();
    if (!doc.exists || doc.data() == null) return null;
    return AppUser.fromMap(user.uid, doc.data()!);
  }

  Stream<AppUser?> watchCurrentProfile() {
    final user = _auth.currentUser;
    if (user == null) {
      return Stream.value(null);
    }

    return watchUser(user.uid);
  }

  Stream<AppUser?> watchUser(String uid) {
    if (uid.isEmpty) {
      return Stream.value(null);
    }

    return _firestore.collection('users').doc(uid).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return AppUser.fromMap(doc.id, doc.data()!);
    });
  }

  Future<void> saveUserProfile({
    required UserRole role,
    required String name,
    required int age,
    String? gender,
    String? phone,
    String? email,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Not signed in');
    }

    final doc = await _firestore.collection('users').doc(user.uid).get();
    final existingPhone = doc.data()?['phone'] as String?;

    await _firestore.collection('users').doc(user.uid).set({
      'phone': phone ?? existingPhone ?? _phoneFromAuthEmail(user.email ?? ''),
      'role': role.value,
      'name': name,
      'age': age,
      if (gender != null && gender.isNotEmpty) 'gender': gender,
      if (email != null && email.isNotEmpty) 'email': email,
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Recreates the Firestore profile when Firebase Auth still exists but
  /// `users/{uid}` was deleted from the database.
  Future<void> restoreMissingProfile({
    required UserRole role,
    required String name,
    String? phone,
    String? email,
    int age = 18,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Not signed in');
    }

    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Name is required');
    }

    final docRef = _firestore.collection('users').doc(user.uid);
    final existing = await docRef.get();
    if (existing.exists && existing.data() != null) {
      return;
    }

    final resolvedPhone = (phone ?? _phoneFromAuthEmail(user.email ?? '')).trim();
    final resolvedEmail = email ??
        (user.email != null &&
                user.email!.contains('@') &&
                !user.email!.endsWith('@hello-tiktok.app')
            ? user.email
            : null);

    await docRef.set({
      'phone': resolvedPhone,
      'role': role.value,
      'name': trimmedName,
      'age': age,
      if (resolvedEmail != null && resolvedEmail.trim().isNotEmpty)
        'email': resolvedEmail.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      if (role == UserRole.customer) ...await _customerPromoFields(),
    });
  }

  String _phoneFromAuthEmail(String authEmail) {
    if (!authEmail.endsWith('@hello-tiktok.app')) return '';
    final digits = authEmail.split('@').first.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    if (digits.startsWith('964')) return '+$digits';
    return '+964$digits';
  }
}

class DriverService {
  DriverService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1');

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  StreamSubscription<Position>? _locationSubscription;
  final _localFixes = StreamController<Position>.broadcast();
  String? _trackingDriverId;
  Future<void>? _locationStart;
  int _tripMapListeners = 0;
  int _listenGeneration = 0;
  DateTime? _lastLocationWriteAt;
  Position? _lastWrittenPosition;
  Position? _latestMeasuredPosition;
  Timer? _presenceHeartbeat;
  Timer? _stationaryGps;
  static const _presenceHeartbeatInterval = Duration(seconds: 75);
  static const _stationaryGpsInterval = Duration(seconds: 90);
  LatLng? _workAreaCenter;
  double _workAreaMaxGpsDriftKm = 35;
  var _publishBeyondWorkArea = false;

  /// During an accepted or ongoing ride, publish the real GPS even when it
  /// is outside the driver's selected work-area center.
  void setPublishesOutsideWorkArea(bool enabled) {
    _publishBeyondWorkArea = enabled;
  }

  /// Positions from the single driver GPS stream. Firestore writes stay
  /// throttled inside [_writeDriverLocation].
  Stream<Position> get localPositionFixes => _localFixes.stream;

  bool get isPublishingLocation => _trackingDriverId != null;

  /// Ask the shared GPS stream for the trip map's 5 m fixes.
  void retainTripMapFixes() {
    _tripMapListeners++;
    if (_tripMapListeners == 1 && _trackingDriverId != null) {
      unawaited(_retargetGps());
    }
  }

  void releaseTripMapFixes() {
    if (_tripMapListeners == 0) return;
    _tripMapListeners--;
    if (_tripMapListeners == 0 && _trackingDriverId != null) {
      unawaited(_retargetGps());
    }
  }

  Future<void> submitRegistration({
    required String uid,
    required String phone,
    required String name,
    required String vehicleType,
    String vehiclePlate = '',
    String vehicleColor = '',
    String vehicleColorNote = '',
    String vehiclePhotoUrl = '',
    String licenseNumber = '',
    required String idPhotoUrl,
    required String profilePhotoUrl,
    required String requestedDistrictId,
    required String requestedSubDistrictId,
  }) async {
    await _functions.httpsCallable('submitDriverRegistration').call({
      'phone': phone,
      'name': name,
      'vehicleType': vehicleType,
      'vehiclePlate': vehiclePlate,
      'vehicleColor': vehicleColor,
      if (vehicleColorNote.isNotEmpty) 'vehicleColorNote': vehicleColorNote,
      if (vehiclePhotoUrl.isNotEmpty) 'vehiclePhotoUrl': vehiclePhotoUrl,
      'licenseNumber': licenseNumber,
      'idPhotoUrl': idPhotoUrl,
      'profilePhotoUrl': profilePhotoUrl,
      'requestedDistrictId': requestedDistrictId,
      'requestedSubDistrictId': requestedSubDistrictId,
    });
  }

  Future<void> updateProfile({
    required String uid,
    required String name,
    String? vehicleType,
    String? vehiclePlate,
    String? licenseNumber,
    String? profilePhotoUrl,
  }) async {
    final payload = <String, dynamic>{
      'name': name.trim(),
      if (vehicleType != null) 'vehicleType': vehicleType.trim(),
      if (vehiclePlate != null) 'vehiclePlate': vehiclePlate.trim(),
      if (licenseNumber != null) 'licenseNumber': licenseNumber.trim(),
      if (profilePhotoUrl != null && profilePhotoUrl.isNotEmpty)
        'profilePhotoUrl': profilePhotoUrl,
    };

    await _firestore.collection('drivers').doc(uid).set(
      payload,
      SetOptions(merge: true),
    );

    await _firestore.collection('users').doc(uid).set(
      {'name': name.trim()},
      SetOptions(merge: true),
    );
  }

  /// Colour, plate, and tuk-tuk photo. Does not change wallet or approval.
  Future<void> updateVehicleDetails({
    required String uid,
    required String vehicleColor,
    String vehicleColorNote = '',
    String? vehiclePlate,
    String? vehiclePhotoUrl,
  }) async {
    await _firestore.collection('drivers').doc(uid).set(
      {
        'vehicleColor': vehicleColor.trim(),
        'vehicleColorNote': vehicleColorNote.trim(),
        if (vehiclePlate != null) 'vehiclePlate': vehiclePlate.trim(),
        if (vehiclePhotoUrl != null && vehiclePhotoUrl.isNotEmpty)
          'vehiclePhotoUrl': vehiclePhotoUrl,
      },
      SetOptions(merge: true),
    );
  }

  Stream<DriverProfile?> watchDriver(String uid) {
    return _firestore.collection('drivers').doc(uid).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return DriverProfile.fromMap(uid, doc.data()!);
    });
  }

  Stream<List<DriverProfile>> watchPendingDrivers() {
    return _firestore
        .collection('drivers')
        .where('approvalStatus', isEqualTo: DriverApprovalStatus.pending.value)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => DriverProfile.fromMap(doc.id, doc.data()))
          .where((driver) => !driver.isRemoved)
          .toList();
    });
  }

  Future<void> setApprovalStatus({
    required String driverId,
    required DriverApprovalStatus status,
    int? promotionalBalanceIqd,
    String? provinceId,
    String? districtId,
    String? subDistrictId,
  }) async {
    try {
      await _functions.httpsCallable('setDriverApprovalStatus').call({
        'driverId': driverId,
        'status': status.value,
        'promotionalBalanceIqd': ?promotionalBalanceIqd,
        if (provinceId != null && provinceId.isNotEmpty) 'provinceId': provinceId,
        if (districtId != null && districtId.isNotEmpty) 'districtId': districtId,
        if (subDistrictId != null && subDistrictId.isNotEmpty)
          'subDistrictId': subDistrictId,
      });
    } on FirebaseFunctionsException catch (error) {
      throw StateError(error.message ?? error.code);
    }
  }

  Future<void> setDriverBlocked({
    required String driverId,
    required bool blocked,
  }) async {
    final ref = _firestore.collection('drivers').doc(driverId);
    final existing = await ref.get();
    if (!existing.exists) {
      throw StateError('driver_profile_missing');
    }
    await ref.update({
      'isBlocked': blocked,
      'blockedAt': blocked ? FieldValue.serverTimestamp() : null,
      if (blocked) 'isOnline': false,
    });
  }

  Future<void> setOnlineStatus({
    required String driverId,
    required bool isOnline,
  }) async {
    if (isOnline) {
      final driverDoc = await _firestore.collection('drivers').doc(driverId).get();
      final data = driverDoc.data();
      if (data == null) return;
      if (data['isBlocked'] as bool? ?? false) {
        throw StateError('blocked');
      }
      if (data['isRemoved'] as bool? ?? false) {
        throw StateError('removed');
      }
      if (data['approvalStatus'] != DriverApprovalStatus.approved.value) {
        throw StateError('not_approved');
      }

      await _repairStaleActiveRideFlag(driverId);

      final walletStatus = data['walletStatus'] as String? ?? 'active';
      final walletBalance = (data['walletBalanceIqd'] as num?)?.toInt() ?? 0;
      final walletConfig = await _fetchWalletConfig();
      final minBalance = walletConfig.minBalanceIqd < 1
          ? 1
          : walletConfig.minBalanceIqd;
      if (walletStatus == 'blocked' ||
          walletBalance <= 0 ||
          walletBalance < minBalance) {
        throw StateError('wallet_blocked');
      }

      final districtId = data['assignedDistrictId'] as String? ?? '';
      final subDistrictId = data['assignedSubDistrictId'] as String? ?? '';
      if (districtId.isEmpty || subDistrictId.isEmpty) {
        throw StateError('work_area_required');
      }

      final sub = BabilRegions.subDistrictById(districtId, subDistrictId);
      _workAreaCenter = sub.center;
      _workAreaMaxGpsDriftKm = sub.searchRadiusKm + 12;

      try {
        final position = await _prepareDriverPresence(driverId);
        await _firestore.collection('drivers').doc(driverId).update({
          'isOnline': true,
          'hasActiveRide': false,
          'operationalStatus': DriverOperationalStatus.available.value,
          'onlineSince': FieldValue.serverTimestamp(),
          'lastSeenAt': FieldValue.serverTimestamp(),
        });
        await _writeDriverLocation(driverId, position, force: true);
        await _startLocationUpdates(driverId);
      } catch (error) {
        await _firestore.collection('drivers').doc(driverId).update({
          'isOnline': false,
          'operationalStatus': DriverOperationalStatus.offline.value,
          'onlineSince': null,
        });
        await _stopLocationUpdates();
        rethrow;
      } finally {
        AndroidLocationDisclosure.clearPendingConsent();
      }
      return;
    }

    _workAreaCenter = null;
    final existing = await _firestore.collection('drivers').doc(driverId).get();
    final onTrip = existing.data()?['hasActiveRide'] == true;
    await _firestore.collection('drivers').doc(driverId).update({
      'isOnline': false,
      'operationalStatus': onTrip
          ? DriverOperationalStatus.onTrip.value
          : DriverOperationalStatus.offline.value,
      'onlineSince': null,
      'lastSeenAt': FieldValue.serverTimestamp(),
    });
    // Going offline must not drop GPS for a ride already in progress.
    if (!onTrip) {
      await _stopLocationUpdates();
    } else {
      _stopPresenceHeartbeat();
    }
  }

  Future<void> changeWorkArea({required String subDistrictId}) async {
    final sub = ServiceAreaCatalog.instance.subDistrictConfig(subDistrictId);
    if (sub == null || !sub.supportsRide) {
      throw StateError('area_inactive');
    }
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) throw StateError('unauthenticated');
    final driverSnap = await _firestore.collection('drivers').doc(uid).get();
    final driver = driverSnap.data() ?? const <String, dynamic>{};
    if (driver['hasActiveRide'] == true) {
      throw StateError('ride_in_progress');
    }
    if (driver['approvalStatus'] != 'approved' || driver['isBlocked'] == true) {
      throw StateError('not_approved');
    }

    double? lat;
    double? lng;
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 12),
        ),
      );
      lat = position.latitude;
      lng = position.longitude;
    } catch (_) {}

    if (lat != null && lng != null) {
      try {
        await _functions.httpsCallable('setDriverWorkArea').call({
          'subDistrictId': sub.id,
          'latitude': lat,
          'longitude': lng,
        });
        _workAreaCenter = sub.center;
        _workAreaMaxGpsDriftKm = sub.searchRadiusKm + 12;
        return;
      } on FirebaseFunctionsException catch (error) {
        final code = _workAreaFailureCode(error);
        if (code == 'ride_in_progress' ||
            code == 'area_inactive' ||
            code == 'not_approved' ||
            code == 'driver_missing') {
          throw StateError(code);
        }
        // outside_area and internal failures still save the admin area id.
        // Dispatch already matches rides by assignedSubDistrictId. The callable
        // rejects a switch until the phone is inside the new polygon, which
        // blocks moving from Shomali to Madhatiya before the driver arrives.
      }
    }

    await _firestore.collection('drivers').doc(uid).set({
      'assignedDistrictId': sub.districtId,
      'assignedSubDistrictId': sub.id,
      'workAreaUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    _workAreaCenter = sub.center;
    _workAreaMaxGpsDriftKm = sub.searchRadiusKm + 12;
  }

  String _workAreaFailureCode(FirebaseFunctionsException error) {
    final message = (error.message ?? '').trim();
    const known = [
      'outside_area',
      'area_inactive',
      'ride_in_progress',
      'not_approved',
      'driver_missing',
    ];
    for (final code in known) {
      if (message == code || message.endsWith(' $code') || message.endsWith(code)) {
        return code;
      }
    }
    return error.code;
  }

  Future<void> refreshOnlineMatchingProfile(String driverId) async {
    final driverDoc = await _firestore.collection('drivers').doc(driverId).get();
    final data = driverDoc.data();
    if (data == null || data['isOnline'] != true) return;
    if (data['approvalStatus'] != DriverApprovalStatus.approved.value) return;
    if (data['isBlocked'] as bool? ?? false) return;
    if (data['isRemoved'] as bool? ?? false) return;

    await _repairStaleActiveRideFlag(driverId);

    final districtId = data['assignedDistrictId'] as String? ?? '';
    final subDistrictId = data['assignedSubDistrictId'] as String? ?? '';
    if (districtId.isEmpty || subDistrictId.isEmpty) return;

    final sub = BabilRegions.subDistrictById(districtId, subDistrictId);
    _workAreaCenter = sub.center;
    _workAreaMaxGpsDriftKm = sub.searchRadiusKm + 12;

  }

  Future<void> _repairStaleActiveRideFlag(String driverId) async {
    final driverDoc = await _firestore.collection('drivers').doc(driverId).get();
    if (driverDoc.data()?['hasActiveRide'] != true) return;

    final activeRide = await _firestore
        .collection('rides')
        .where('driverId', isEqualTo: driverId)
        .where('status', whereIn: [
          RideStatus.matched.value,
          RideStatus.accepted.value,
          RideStatus.inProgress.value,
          RideStatus.awaitingCashPayment.value,
        ])
        .limit(1)
        .get();

    if (activeRide.docs.isEmpty) {
      final isOnline = driverDoc.data()?['isOnline'] as bool? ?? false;
      await _firestore.collection('drivers').doc(driverId).update({
        'hasActiveRide': false,
        'operationalStatus': isOnline
            ? DriverOperationalStatus.available.value
            : DriverOperationalStatus.offline.value,
      });
    }
  }

  /// Writes a real GPS fix and a heartbeat after the OS resumes a suspended
  /// driver. Eligibility still follows the 60-minute GPS window; this only
  /// refreshes it. A coordinate is written only when the device just measured it.
  Future<void> recoverPresence(String driverId) async {
    try {
      if (_trackingDriverId != driverId || _locationSubscription == null) {
        await ensureLocationUpdates(driverId);
        return;
      }
      if (_presenceHeartbeat == null) {
        _startPresenceHeartbeat(driverId);
      }
      await DriverPresenceForeground.start(driverId: driverId);
      await _writePresenceHeartbeat(driverId);
      await _refreshStationaryGps(driverId);
    } catch (error) {
      debugPrint('driver presence recovery failed: $error');
    }
  }

  Future<void> ensureLocationUpdates(String driverId) async {
    if (_trackingDriverId == driverId && _locationStart != null) {
      await _locationStart;
      return;
    }
    if (_trackingDriverId == driverId && _locationSubscription != null) {
      return;
    }
    _trackingDriverId = driverId;
    final gate = Completer<void>();
    _locationStart = gate.future;
    try {
      await _startLocationUpdates(driverId);
      if (!gate.isCompleted) gate.complete();
    } catch (error, stack) {
      if (!gate.isCompleted) gate.completeError(error, stack);
      rethrow;
    } finally {
      if (identical(_locationStart, gate.future)) _locationStart = null;
    }
  }

  Future<void> _ensureDriverLocationPermissionGranted() async {
    if (kIsWeb) return;
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('location_disabled');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.always) return;

    if (AndroidLocationDisclosure.applies) {
      if (!await AndroidLocationDisclosure.ensureUserConsent()) {
        throw StateError('location_disclosure_declined');
      }
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      await Geolocator.requestPermission();
      permission = await Geolocator.checkPermission();
    }
    if (permission == LocationPermission.whileInUse) {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await Permission.locationAlways.request();
      } else {
        await Geolocator.requestPermission();
      }
      permission = await Geolocator.checkPermission();
    }
    if (permission != LocationPermission.always) {
      throw StateError('location_permission_denied');
    }
  }

  Future<Position> _prepareDriverPresence(String driverId) async {
    await _ensureDriverLocationPermissionGranted();
    final permission = await Geolocator.checkPermission();
    final position = await _readFreshDriverPosition();
    final blocked = DriverPresenceReady.blockReason(
      locationServiceEnabled: await Geolocator.isLocationServiceEnabled(),
      permission: permission.name,
      backgroundRequired: !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS),
      backgroundGranted: permission == LocationPermission.always,
      measuredAt: position.timestamp,
    );
    if (blocked != null) throw StateError(blocked);
    try {
      await DriverPresenceForeground.start(driverId: driverId);
    } on PlatformException catch (error) {
      final message = error.message ?? '';
      if (message.contains('location_disabled')) {
        throw StateError('location_disabled');
      }
      if (message.contains('location_permission_denied')) {
        throw StateError('location_permission_denied');
      }
      throw StateError('location_unavailable');
    }
    return position;
  }

  Future<Position> _readFreshDriverPosition() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: _currentFixSettings(),
      );
      if (!DriverPresencePublish.isFreshMeasurement(
        position.timestamp,
        DateTime.now(),
      )) {
        throw StateError('location_unavailable');
      }
      return position;
    } on StateError {
      rethrow;
    } catch (_) {
      throw StateError('location_unavailable');
    }
  }

  Future<void> _startLocationUpdates(String driverId) async {
    _trackingDriverId = driverId;
    await _cancelListen();
    _lastLocationWriteAt = null;
    _lastWrittenPosition = null;
    _latestMeasuredPosition = null;

    try {
      await _ensureDriverLocationPermissionGranted();
    } finally {
      AndroidLocationDisclosure.clearPendingConsent();
    }
    if (_trackingDriverId != driverId) return;
    try {
      await DriverPresenceForeground.start(driverId: driverId);
    } on PlatformException catch (error) {
      throw StateError(error.message ?? 'location_unavailable');
    }

    try {
      final position = await _readFreshDriverPosition();
      if (!_localFixes.isClosed) _localFixes.add(position);
      await _writeDriverLocation(driverId, position, force: true);
    } catch (_) {}

    if (_trackingDriverId != driverId) return;
    _startPresenceHeartbeat(driverId);
    await _retargetGps();
  }

  Future<void> _cancelListen() async {
    _listenGeneration++;
    final previous = _locationSubscription;
    _locationSubscription = null;
    await previous?.cancel();
  }

  Future<void> _retargetGps() async {
    final driverId = _trackingDriverId;
    if (driverId == null) return;
    final generation = ++_listenGeneration;
    final filter = MapPresenceConfig.gpsDistanceFilterMeters(
      tripMapAttached: _tripMapListeners > 0,
    );
    unawaited(_ensureTripLocationPermission());
    final next = Geolocator.getPositionStream(
      locationSettings: _tripLocationSettings(filter),
    ).listen((position) async {
      if (!_localFixes.isClosed) _localFixes.add(position);
      _latestMeasuredPosition = position;
      if (!_shouldPublishStreamFix(position)) return;
      await _writeDriverLocation(driverId, position);
    }, onError: (Object _) {
      final failedGeneration = generation;
      unawaited(Future<void>.delayed(const Duration(seconds: 5), () {
        if (_trackingDriverId == driverId &&
            _listenGeneration == failedGeneration) {
          unawaited(_retargetGps());
        }
      }));
    });
    if (generation != _listenGeneration || _trackingDriverId != driverId) {
      await next.cancel();
      return;
    }
    final previous = _locationSubscription;
    _locationSubscription = next;
    if (previous != null && !identical(previous, next)) {
      await previous.cancel();
    }
  }

  Future<void> _ensureTripLocationPermission() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final always = await Permission.locationAlways.status;
      if (!always.isGranted) {
        await Permission.locationAlways.request();
      }
    }
  }

  LocationSettings _tripLocationSettings(int distanceFilter) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilter,
        intervalDuration: MapPresenceConfig.locationPublishMinInterval,
        // Owned by the location service so updates survive the activity being
        // destroyed. The visible notification and radio lock are separate.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Hello Tuk-Tuk',
          notificationText: 'أنت متصل ومستعد لاستقبال المشاوير',
          enableWakeLock: true,
          enableWifiLock: true,
          setOngoing: true,
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // A 10 m filter emits nothing while the phone is still. iOS then
      // suspends the process and both presence timers stop. Distance 0 keeps
      // the session awake. Firestore writes stay on the moving and 90 s rules.
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    }
    return LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: distanceFilter,
    );
  }

  Future<void> _writeDriverLocation(
    String driverId,
    Position position, {
    bool force = false,
  }) async {
    if (!DriverPresencePublish.isFreshMeasurement(
      position.timestamp,
      DateTime.now(),
    )) {
      return;
    }
    if (_workAreaCenter != null && !_publishBeyondWorkArea) {
      const distance = Distance();
      final driftKm = distance.as(
        LengthUnit.Kilometer,
        _workAreaCenter!,
        LatLng(position.latitude, position.longitude),
      );
      if (driftKm > _workAreaMaxGpsDriftKm) {
        return;
      }
    }

    if (!force &&
        _lastLocationWriteAt != null &&
        _lastWrittenPosition != null) {
      final elapsed = DateTime.now().difference(_lastLocationWriteAt!);
      final movedMeters = Geolocator.distanceBetween(
        _lastWrittenPosition!.latitude,
        _lastWrittenPosition!.longitude,
        position.latitude,
        position.longitude,
      );
      if (elapsed < MapPresenceConfig.locationPublishMinInterval &&
          movedMeters < MapPresenceConfig.locationPublishMinMoveMeters) {
        return;
      }
    }

    _lastLocationWriteAt = DateTime.now();
    _lastWrittenPosition = position;

    final heading = position.heading.isFinite && position.heading >= 0
        ? position.heading
        : 0.0;

    await _firestore.collection('drivers').doc(driverId).update({
      'latitude': position.latitude,
      'longitude': position.longitude,
      'heading': heading,
      'geohash': Geohash.encode(position.latitude, position.longitude),
      'locationUpdatedAt': FieldValue.serverTimestamp(),
      'lastSeenAt': FieldValue.serverTimestamp(),
      if (position.accuracy.isFinite) 'accuracyM': position.accuracy,
      'supportsFareEscalation': true,
    });
  }

  /// Presence only. Does not write coordinates or locationUpdatedAt.
  void _startPresenceHeartbeat(String driverId) {
    _presenceHeartbeat?.cancel();
    _stationaryGps?.cancel();
    _presenceHeartbeat = Timer.periodic(_presenceHeartbeatInterval, (_) {
      unawaited(_writePresenceHeartbeat(driverId));
    });
    _stationaryGps = Timer.periodic(_stationaryGpsInterval, (_) {
      unawaited(_refreshStationaryGps(driverId));
    });
    unawaited(_writePresenceHeartbeat(driverId));
  }

  void _stopPresenceHeartbeat() {
    _presenceHeartbeat?.cancel();
    _presenceHeartbeat = null;
    _stationaryGps?.cancel();
    _stationaryGps = null;
  }

  bool _shouldPublishStreamFix(Position position) {
    final previous = _lastWrittenPosition;
    final since = _lastLocationWriteAt == null
        ? const Duration(days: 1)
        : DateTime.now().difference(_lastLocationWriteAt!);
    final moved = previous == null
        ? 0.0
        : Geolocator.distanceBetween(
            previous.latitude,
            previous.longitude,
            position.latitude,
            position.longitude,
          );
    return DriverPresencePublish.shouldWriteFix(
      highFrequencyStream: defaultTargetPlatform == TargetPlatform.iOS,
      tripMapAttached: _tripMapListeners > 0,
      movedMeters: moved,
      sinceLastWrite: since,
      speedMps: position.speed,
      hasPreviousFix: previous != null,
    );
  }

  LocationSettings _currentFixSettings() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 12),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
        timeLimit: const Duration(seconds: 12),
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 12),
    );
  }

  /// Real device GPS. Never writes a coordinate that was not just measured.
  Future<void> _refreshStationaryGps(String driverId) async {
    if (_trackingDriverId != driverId) return;
    final latest = _latestMeasuredPosition;
    if (latest != null &&
        DriverPresencePublish.isFreshMeasurement(
          latest.timestamp,
          DateTime.now(),
        )) {
      try {
        if (_trackingDriverId != driverId) return;
        await _writeDriverLocation(driverId, latest, force: true);
      } catch (_) {}
      return;
    }
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: _currentFixSettings(),
      );
      if (_trackingDriverId != driverId) return;
      _latestMeasuredPosition = position;
      await _writeDriverLocation(driverId, position, force: true);
    } catch (_) {}
  }

  Future<void> _writePresenceHeartbeat(String driverId) async {
    if (_trackingDriverId != driverId) return;
    try {
      final version = await appClientVersionPayload();
      await _firestore.collection('drivers').doc(driverId).update({
        'lastSeenAt': FieldValue.serverTimestamp(),
        'presenceVersion': 2,
        if (version.isNotEmpty) ...version,
      });
    } catch (_) {}
  }

  Future<void> _stopLocationUpdates() async {
    _trackingDriverId = null;
    _latestMeasuredPosition = null;
    _stopPresenceHeartbeat();
    await _cancelListen();
    await DriverPresenceForeground.stop();
  }

  Stream<DriverProfile?> watchDriverLocation(String driverId) {
    return watchDriver(driverId);
  }

  Future<List<DriverProfile>> getAvailableDriversNear(
    LatLng pickup, {
    Set<String> excludeDriverIds = const {},
  }) async {
    final prefixes = Geohash.searchPrefixes(pickup.latitude, pickup.longitude);
    final seenDriverIds = <String>{};
    final candidates = <DriverProfile>[];

    Future<void> collectFromQuery(Query<Map<String, dynamic>> query) async {
      final snapshot = await query.get();
      for (final doc in snapshot.docs) {
        if (seenDriverIds.contains(doc.id)) continue;
        seenDriverIds.add(doc.id);
        candidates.add(DriverProfile.fromMap(doc.id, doc.data()));
      }
    }

    for (final prefix in prefixes) {
      await collectFromQuery(
        _firestore
            .collection('drivers')
            .where('approvalStatus', isEqualTo: DriverApprovalStatus.approved.value)
            .where('isOnline', isEqualTo: true)
            .where('geohash', isGreaterThanOrEqualTo: prefix)
            .where('geohash', isLessThan: Geohash.upperBound(prefix))
            .limit(DriverSearchConfig.perPrefixQueryLimit),
      );
      if (candidates.length >= DriverSearchConfig.maxCandidates) break;
    }

    if (candidates.isEmpty) {
      await collectFromQuery(
        _firestore
            .collection('drivers')
            .where('approvalStatus', isEqualTo: DriverApprovalStatus.approved.value)
            .where('isOnline', isEqualTo: true)
            .limit(DriverSearchConfig.maxCandidates),
      );
    }

    final distance = const Distance();
    final drivers = candidates
        .where(
          (driver) =>
              driver.isAvailableForRides &&
              !excludeDriverIds.contains(driver.uid),
        )
        .where((driver) {
          final km = distance.as(
            LengthUnit.Kilometer,
            pickup,
            LatLng(driver.latitude!, driver.longitude!),
          );
          return km <= DriverSearchConfig.maxPickupRadiusKm;
        })
        .toList();

    drivers.sort((a, b) {
      final aDistance = distance.as(
        LengthUnit.Kilometer,
        pickup,
        LatLng(a.latitude!, a.longitude!),
      );
      final bDistance = distance.as(
        LengthUnit.Kilometer,
        pickup,
        LatLng(b.latitude!, b.longitude!),
      );
      final distanceCompare = aDistance.compareTo(bDistance);
      if (distanceCompare != 0) return distanceCompare;
      return a.completedRidesCount.compareTo(b.completedRidesCount);
    });

    return drivers;
  }

  Future<List<DriverProfile>> getAvailableDriversForDistrict(
    String districtId, {
    String? subDistrictId,
    Set<String> excludeDriverIds = const {},
  }) async {
    if (districtId.trim().isEmpty) return const [];
    final trimmedSub = subDistrictId?.trim() ?? '';

    try {
      var query = _firestore
          .collection('drivers')
          .where('approvalStatus', isEqualTo: DriverApprovalStatus.approved.value)
          .where('isOnline', isEqualTo: true)
          .where('assignedDistrictId', isEqualTo: districtId.trim());

      if (trimmedSub.isNotEmpty) {
        query = query.where('assignedSubDistrictId', isEqualTo: trimmedSub);
      }

      final snapshot =
          await query.limit(DriverSearchConfig.maxCandidates).get();

      return _filterAvailableDrivers(
        snapshot.docs,
        excludeDriverIds: excludeDriverIds,
        districtId: districtId.trim(),
        subDistrictId: trimmedSub.isEmpty ? null : trimmedSub,
      );
    } catch (_) {
      return _queryOnlineDriversFallback(
        districtId: districtId.trim(),
        subDistrictId: trimmedSub.isEmpty ? null : trimmedSub,
        excludeDriverIds: excludeDriverIds,
      );
    }
  }

  LatLng _driverSortPoint(DriverProfile driver) {
    if (driver.latitude != null && driver.longitude != null) {
      return LatLng(driver.latitude!, driver.longitude!);
    }
    if (driver.hasAssignedWorkArea) {
      final sub = BabilRegions.subDistrictById(
        driver.assignedDistrictId,
        driver.assignedSubDistrictId,
      );
      return sub.center;
    }
    return BabilRegions.customerDistrict.subDistricts.first.center;
  }

  Future<WalletConfig> fetchWalletConfig() async {
    final doc = await _firestore.collection('config').doc('wallet').get();
    return WalletConfig.fromMap(doc.data());
  }

  Future<WalletConfig> _fetchWalletConfig() => fetchWalletConfig();

  Future<List<DriverProfile>> findDriversForRide({
    required String districtId,
    required String subDistrictId,
    required LatLng pickup,
    Set<String> excludeDriverIds = const {},
  }) async {
    final trimmedDistrict = districtId.trim();
    final trimmedSub = subDistrictId.trim();
    if (trimmedDistrict.isEmpty || trimmedSub.isEmpty) return const [];

    final walletConfig = await _fetchWalletConfig();

    var drivers = await getAvailableDriversForDistrict(
      trimmedDistrict,
      excludeDriverIds: excludeDriverIds,
    );

    if (drivers.isEmpty) {
      drivers = await _queryOnlineDriversFallback(
        districtId: trimmedDistrict,
        excludeDriverIds: excludeDriverIds,
      );
    }

    final minBalance =
        walletConfig.minBalanceIqd < 1 ? 1 : walletConfig.minBalanceIqd;
    drivers = drivers
        .where((d) => d.walletAllowsMatchingWithMin(minBalance))
        .toList();

    final distance = const Distance();
    drivers.sort((a, b) {
      final aSame = a.assignedSubDistrictId == trimmedSub;
      final bSame = b.assignedSubDistrictId == trimmedSub;
      if (aSame != bSame) return aSame ? -1 : 1;
      final aDistance = distance.as(
        LengthUnit.Kilometer,
        pickup,
        _driverSortPoint(a),
      );
      final bDistance = distance.as(
        LengthUnit.Kilometer,
        pickup,
        _driverSortPoint(b),
      );
      final distanceCompare = aDistance.compareTo(bDistance);
      if (distanceCompare != 0) return distanceCompare;
      return a.completedRidesCount.compareTo(b.completedRidesCount);
    });

    return drivers;
  }

  List<DriverProfile> _filterAvailableDrivers(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs, {
    required Set<String> excludeDriverIds,
    String? districtId,
    String? subDistrictId,
  }) {
    final drivers = docs
        .map((doc) => DriverProfile.fromMap(doc.id, doc.data()))
        .where(
          (driver) =>
              driver.isAvailableForRides &&
              !excludeDriverIds.contains(driver.uid),
        )
        .where((driver) {
          if (districtId != null &&
              districtId.isNotEmpty &&
              driver.assignedDistrictId != districtId) {
            return false;
          }
          if (subDistrictId != null &&
              subDistrictId.isNotEmpty &&
              driver.assignedSubDistrictId != subDistrictId) {
            return false;
          }
          return true;
        })
        .toList();

    drivers.sort(
      (a, b) => a.completedRidesCount.compareTo(b.completedRidesCount),
    );
    return drivers;
  }

  Future<List<DriverProfile>> _queryOnlineDriversFallback({
    required String districtId,
    String? subDistrictId,
    Set<String> excludeDriverIds = const {},
  }) async {
    final snapshot = await _firestore
        .collection('drivers')
        .where('approvalStatus', isEqualTo: DriverApprovalStatus.approved.value)
        .where('isOnline', isEqualTo: true)
        .limit(DriverSearchConfig.maxCandidates)
        .get();

    return _filterAvailableDrivers(
      snapshot.docs,
      excludeDriverIds: excludeDriverIds,
      districtId: districtId,
      subDistrictId: subDistrictId,
    );
  }

  Future<void> dispose() => _stopLocationUpdates();
}

class RideService {
  RideService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    required DriverService driverService,
    CommissionService? commissionService,
    MonthlyPrizeService? monthlyPrizeService,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'us-central1'),
        _driverService = driverService,
        _monthlyPrizeService = monthlyPrizeService ?? MonthlyPrizeService() {
    // Optional commissionService kept so AppState call sites stay unchanged.
    // Ride earnings/commission now apply only in Cloud Functions.
    assert(commissionService == null || true);
    RideActionOutbox.instance.sender ??= _syncDriverRideActions;
    unawaited(RideActionOutbox.instance.ensureStarted());
  }

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;
  final DriverService _driverService;
  final MonthlyPrizeService _monthlyPrizeService;

  static const _activeCustomerRideStatuses = [
    RideStatus.searching,
    RideStatus.matched,
    RideStatus.accepted,
    RideStatus.inProgress,
    RideStatus.awaitingCashPayment,
  ];

  Never _rethrowRideCallable(Object error) {
    if (error is FirebaseFunctionsException) {
      if (error.code == 'deadline-exceeded') {
        throw StateError('request_timeout');
      }
      final code = error.message ?? error.code;
      throw StateError(code);
    }
    throw error;
  }

  Future<void> _logBookingFailure({
    required String customerId,
    required String reason,
    required String districtId,
    required String subDistrictId,
    required double distanceKm,
  }) async {
    try {
      await _firestore.collection('bookingFailures').add({
        'userId': customerId,
        'reason': reason,
        'districtId': districtId,
        'subDistrictId': subDistrictId,
        'distanceKm': distanceKm,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Future<Map<String, Object>> _customerLocationPayload() async {
    final fix = await CustomerLocationGuard.check(force: true);
    if (!fix.canBook) {
      throw StateError(
        fix.block == CustomerLocationBlock.outside
            ? 'outside_area'
            : fix.block.name,
      );
    }
    return fix.toRidePayload();
  }

  Future<Ride> bookRide({
    required String customerId,
    required String pickupLabel,
    required String destinationLabel,
    required LatLng pickup,
    required LatLng destination,
    required String districtId,
    required String subDistrictId,
    required int fareAmountIqd,
    required double distanceKm,
    int originalFareIqd = 0,
    int promoDiscountIqd = 0,
    String promoCode = '',
    bool loyaltyFreeRide = false,
    ReferralRideQuote? referral,
    String? referralRequestId,
    bool fareEscalationConsent = false,
    int fareEscalationMaxIqd = 0,
    String campaignId = '',
    int campaignDiscountIqd = 0,
  }) async {
    if (referral != null &&
        (referralRequestId == null ||
            fareAmountIqd != referral.finalFareIqd ||
            originalFareIqd != 0 ||
            promoDiscountIqd != 0 ||
            promoCode.isNotEmpty ||
            loyaltyFreeRide)) {
      throw StateError('invalid_referral_quote');
    }
    if (!RideLocationRules.areDistinct(pickup, destination)) {
      throw StateError('pickup_destination_same');
    }

    final pickupRegion = BabilRegions.resolveFromPoint(pickup);
    final resolvedDistrictId = districtId.trim().isNotEmpty
        ? districtId.trim()
        : pickupRegion.districtId;
    final resolvedSubDistrictId = subDistrictId.trim().isNotEmpty
        ? subDistrictId.trim()
        : pickupRegion.subDistrictId;

    final areaError = await ApprovedServiceAreas.confirmUnsyncedArea(
      subDistrictId: resolvedSubDistrictId,
      catalogSynced: ServiceAreaCatalog.instance.hasSynced,
      catalogError: ServiceAreaCatalog.instance.validateForNewRide(
        districtId: resolvedDistrictId,
        subDistrictId: resolvedSubDistrictId,
        pickup: pickup,
        destination: destination,
      ),
      pickup: pickup,
      destination: destination,
    );
    if (areaError != null) {
      await _logBookingFailure(
        customerId: customerId,
        reason: areaError,
        districtId: resolvedDistrictId,
        subDistrictId: resolvedSubDistrictId,
        distanceKm: distanceKm,
      );
      throw StateError(areaError);
    }

    try {
      final alreadyActive = await fetchActiveRideForCustomer(customerId);
      if (alreadyActive != null) return alreadyActive;
    } catch (_) {}

    var pickupLabelAr = '';
    var destinationLabelAr = '';
    try {
      final places = LocalPlacesService();
      final names = await Future.wait([
        places.arabicNameNear(
          label: pickupLabel,
          latitude: pickup.latitude,
          longitude: pickup.longitude,
        ),
        places.arabicNameNear(
          label: destinationLabel,
          latitude: destination.latitude,
          longitude: destination.longitude,
        ),
      ]);
      pickupLabelAr = names[0];
      destinationLabelAr = names[1];
    } catch (_) {}

    try {
      final result = await PerfTrace.runAsync('booking.createRide', () async {
        final extras = await Future.wait<Map<String, Object>>([
          _customerLocationPayload(),
          appClientVersionPayload(),
        ]);
        return _functions
            .httpsCallable(
              referral == null ? 'createRide' : 'createReferralRide',
              options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
            )
            .call({
        'pickupLabel': pickupLabel,
        'destinationLabel': destinationLabel,
        if (pickupLabelAr.isNotEmpty && pickupLabelAr != pickupLabel.trim())
          'pickupLabelAr': pickupLabelAr,
        if (destinationLabelAr.isNotEmpty &&
            destinationLabelAr != destinationLabel.trim())
          'destinationLabelAr': destinationLabelAr,
        'pickupLat': pickup.latitude,
        'pickupLng': pickup.longitude,
        'destinationLat': destination.latitude,
        'destinationLng': destination.longitude,
        'districtId': resolvedDistrictId,
        'subDistrictId': resolvedSubDistrictId,
        ...extras[0],
        ...extras[1],
        'fareAmountIqd': fareAmountIqd,
        'distanceKm': distanceKm,
        if (referral != null) ...{
          'referralRewardId': referral.rewardId,
          'requestId': referralRequestId,
        },
        if (referral != null || originalFareIqd > 0)
          'originalFareIqd': referral?.originalFareIqd ?? originalFareIqd,
        if (promoDiscountIqd > 0) 'promoDiscountIqd': promoDiscountIqd,
        if (promoCode.isNotEmpty) 'promoCode': promoCode,
        if (loyaltyFreeRide) 'loyaltyFreeRide': true,
        if (campaignId.isNotEmpty && campaignDiscountIqd > 0) ...{
          'campaignId': campaignId,
          'campaignDiscountIqd': campaignDiscountIqd,
        },
        if (fareEscalationConsent) ...{
          'fareEscalationConsent': true,
          'fareEscalationMaxIqd': fareEscalationMaxIqd,
        },
      });
      });
      final data = Map<String, dynamic>.from(result.data as Map? ?? {});
      final rideId = data['rideId'] as String? ?? '';
      final rideMap = Map<String, dynamic>.from(data['ride'] as Map? ?? {});
      if (rideId.isEmpty) {
        throw StateError('ride_create_failed');
      }
      if (rideMap.isNotEmpty) {
        return Ride.fromMap(rideId, rideMap);
      }
      final latest = await _firestore.collection('rides').doc(rideId).get();
      if (latest.exists && latest.data() != null) {
        return Ride.fromMap(rideId, latest.data()!);
      }
      throw StateError('ride_create_failed');
    } catch (error) {
      try {
        final recovered = await fetchActiveRideForCustomer(customerId);
        if (recovered != null) return recovered;
      } catch (_) {}
      await _logBookingFailure(
        customerId: customerId,
        reason: '$error',
        districtId: resolvedDistrictId,
        subDistrictId: resolvedSubDistrictId,
        distanceKm: distanceKm,
      );
      _rethrowRideCallable(error);
    }
  }

  Future<Ride> assignNearestDriver(
    String rideId, {
    Set<String> excludeDriverIds = const {},
  }) async {
    try {
      await _functions.httpsCallable('assignNearestDriver').call({
        'rideId': rideId,
        'excludeDriverIds': excludeDriverIds.toList(),
      }).timeout(const Duration(seconds: 30));
      final latest = await _firestore.collection('rides').doc(rideId).get();
      if (latest.exists && latest.data() != null) {
        return Ride.fromMap(rideId, latest.data()!);
      }
      throw StateError('ride_not_found');
    } catch (error) {
      _rethrowRideCallable(error);
    }
  }

  Future<Ride> requestRide({
    required String customerId,
    required String pickupLabel,
    required String destinationLabel,
    required LatLng pickup,
    required LatLng destination,
  }) async {
    final pickupRegion = BabilRegions.resolveFromPoint(pickup);
    final pricing = PricingService();
    final quote = await pricing.quoteRide(
      pickup: pickup,
      destination: destination,
      districtId: pickupRegion.districtId,
      subDistrictId: pickupRegion.subDistrictId,
    );
    if (!quote.canBook || quote.fareIqd == null) {
      await _logBookingFailure(
        customerId: customerId,
        reason: 'out_of_service',
        districtId: pickupRegion.districtId,
        subDistrictId: pickupRegion.subDistrictId,
        distanceKm: quote.distanceKm,
      );
      throw StateError('out_of_service');
    }

    final ride = await bookRide(
      customerId: customerId,
      pickupLabel: pickupLabel,
      destinationLabel: destinationLabel,
      pickup: pickup,
      destination: destination,
      districtId: pickupRegion.districtId,
      subDistrictId: pickupRegion.subDistrictId,
      fareAmountIqd: quote.fareIqd!,
      distanceKm: quote.distanceKm,
    );
    try {
      return await assignNearestDriver(ride.id);
    } catch (_) {
      rethrow;
    }
  }

  Stream<Ride?> watchRide(String rideId) {
    return _firestore.collection('rides').doc(rideId).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return Ride.fromMap(doc.id, doc.data()!);
    });
  }

  Ride? _latestActiveRideFromDocs(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    Ride? latest;
    DateTime? latestCreatedAt;
    for (final doc in docs) {
      final ride = Ride.fromMap(doc.id, doc.data());
      final createdAt = ride.createdAt;
      if (latest == null ||
          (createdAt != null &&
              (latestCreatedAt == null || createdAt.isAfter(latestCreatedAt)))) {
        latest = ride;
        latestCreatedAt = createdAt;
      }
    }
    return latest;
  }

  Future<Ride?> fetchActiveRideForCustomer(String customerId) async {
    final snapshot = await _firestore
        .collection('rides')
        .where('customerId', isEqualTo: customerId)
        .where(
          'status',
          whereIn: _activeCustomerRideStatuses
              .map((status) => status.value)
              .toList(),
        )
        .get()
        .timeout(const Duration(seconds: 8));
    return _latestActiveRideFromDocs(snapshot.docs);
  }

  Stream<Ride?> watchActiveRideForCustomer(String customerId) {
    return _firestore
        .collection('rides')
        .where('customerId', isEqualTo: customerId)
        .where('status', whereIn: [
          RideStatus.searching.value,
          RideStatus.matched.value,
          RideStatus.accepted.value,
          RideStatus.inProgress.value,
          RideStatus.awaitingCashPayment.value,
        ])
        .snapshots()
        .map((snapshot) => _latestActiveRideFromDocs(snapshot.docs));
  }

  Ride? _driverVisibleRide(Ride? ride, {required String driverId}) {
    if (ride == null) return null;
    if (ride.status == RideStatus.cancelled ||
        ride.status == RideStatus.completed) {
      return null;
    }
    final assignedDriverId = ride.driverId;
    if (assignedDriverId != null &&
        assignedDriverId.isNotEmpty &&
        assignedDriverId != driverId) {
      return null;
    }
    return ride;
  }

  Stream<Ride?> watchAssignedRideForDriver(String driverId) {
    late final StreamController<Ride?> controller;
    Ride? assignedRide;
    Ride? arrayOfferedRide;
    Ride? districtOfferedRide;
    var walletEligible = true;
    var driverSubId = '';
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? assignedSubscription;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? offeredSubscription;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subDistrictSubscription;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? driverSubscription;
    QuerySnapshot<Map<String, dynamic>>? latestOfferedSnap;
    QuerySnapshot<Map<String, dynamic>>? latestDistrictSnap;

    controller = StreamController<Ride?>.broadcast(
      onListen: () {
        Ride? current;

        void publish() {
          final assigned = _driverVisibleRide(assignedRide, driverId: driverId);
          // Empty/blocked wallet: hide new offers; keep already-accepted trips.
          // Only show explicit matched offers — not other customers' searching rides.
          final pendingOffer = arrayOfferedRide ?? districtOfferedRide;
          final next = assigned ??
              (walletEligible
                  ? _driverVisibleRide(pendingOffer, driverId: driverId)
                  : null);
          final overlaid = next == null
              ? null
              : RideActionOutbox.instance.overlay(next);
          final visible = overlaid == null ||
                  overlaid.status == RideStatus.completed ||
                  overlaid.status == RideStatus.cancelled ||
                  overlaid.cashCollectedByDriver
              ? null
              : overlaid;
          if (visible?.id == current?.id &&
              visible?.status == current?.status &&
              visible?.driverId == current?.driverId &&
              visible?.cashCollectedByDriver ==
                  current?.cashCollectedByDriver) {
            return;
          }
          current = visible;
          controller.add(visible);
        }

        void applyOffered(QuerySnapshot<Map<String, dynamic>> snapshot) {
          Ride? nextOffer;
          for (final doc in snapshot.docs) {
            final data = doc.data();
            final assigned = data['driverId'];
            if (assigned is String && assigned.trim().isNotEmpty) continue;
            final rejected = (data['rejectedDriverIds'] as List<dynamic>?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const <String>[];
            if (rejected.contains(driverId)) continue;
            final ride = Ride.fromMap(doc.id, data);
            if (ride.status == RideStatus.cancelled ||
                ride.status == RideStatus.completed) {
              continue;
            }
            if (!ride.offeredDriverIds.contains(driverId)) continue;
            if (driverSubId.isEmpty ||
                ride.subDistrictId.isEmpty ||
                ride.subDistrictId != driverSubId) {
              continue;
            }
            if (NotificationService.wasDriverOfferSuppressed(ride.id)) continue;
            nextOffer = ride;
            break;
          }
          arrayOfferedRide = nextOffer;
          publish();
        }

        void applyDistrict(QuerySnapshot<Map<String, dynamic>> snapshot) {
          Ride? matchedInDistrict;
          for (final doc in snapshot.docs) {
            final data = doc.data();
            final assigned = data['driverId'];
            if (assigned is String && assigned.trim().isNotEmpty) continue;
            final rejected = (data['rejectedDriverIds'] as List<dynamic>?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const <String>[];
            if (rejected.contains(driverId)) continue;
            final ride = Ride.fromMap(doc.id, data);
            if (ride.status == RideStatus.matched &&
                ride.offeredDriverIds.contains(driverId) &&
                ride.subDistrictId.isNotEmpty &&
                ride.subDistrictId == driverSubId) {
              if (NotificationService.wasDriverOfferSuppressed(ride.id)) {
                continue;
              }
              matchedInDistrict ??= ride;
            }
          }
          districtOfferedRide = matchedInDistrict;
          publish();
        }

        void bindDistrictListeners({required String districtId}) {
          subDistrictSubscription?.cancel();
          subDistrictSubscription = _firestore
              .collection('rides')
              .where('districtId', isEqualTo: districtId)
              .where(
                'status',
                whereIn: [RideStatus.searching.value, RideStatus.matched.value],
              )
              .limit(20)
              .snapshots()
              .listen(
            (snapshot) {
              latestDistrictSnap = snapshot;
              applyDistrict(snapshot);
            },
            onError: (Object error, StackTrace stackTrace) {
              debugPrint('driver district ride listen error: $error');
            },
          );
        }

        assignedSubscription = _firestore
            .collection('rides')
            .where('driverId', isEqualTo: driverId)
            .where('status', whereIn: [
              RideStatus.accepted.value,
              RideStatus.inProgress.value,
              RideStatus.awaitingCashPayment.value,
            ])
            .limit(1)
            .snapshots()
            .listen(
          (snapshot) {
          if (snapshot.docs.isEmpty) {
            final keep = assignedRide;
            if (keep != null &&
                RideActionOutbox.instance.hasUnsynced(keep.id)) {
              // Offline cash/complete still overlays the last known ride.
            } else {
              if (keep != null) {
                RideActionOutbox.instance.acknowledgeRideClosed(keep.id);
              }
              assignedRide = null;
            }
          } else {
            final doc = snapshot.docs.first;
            assignedRide = Ride.fromMap(doc.id, doc.data());
            if (assignedRide!.cashCollectedByDriver ||
                assignedRide!.status == RideStatus.completed) {
              RideActionOutbox.instance.acknowledgeRideClosed(assignedRide!.id);
            }
          }
          publish();
        },
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('driver assigned ride listen error: $error');
          },
        );

        offeredSubscription = _firestore
            .collection('rides')
            .where('offeredDriverIds', arrayContains: driverId)
            .where('status', isEqualTo: RideStatus.matched.value)
            .limit(5)
            .snapshots()
            .listen(
          (snapshot) {
          latestOfferedSnap = snapshot;
          applyOffered(snapshot);
        },
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('driver offered ride listen error: $error');
          },
        );

        driverSubscription = _firestore
            .collection('drivers')
            .doc(driverId)
            .snapshots()
            .listen((driverSnap) {
          if (controller.isClosed || !driverSnap.exists) return;
          final driverData = driverSnap.data();
          if (driverData == null) return;

          // Always surface offers. acceptRide enforces wallet on the server.
          walletEligible = true;

          driverSubId =
              (driverData['assignedSubDistrictId'] as String?)?.trim() ?? '';
          final districtId = driverData['assignedDistrictId'] as String? ?? '';
          final offeredSnap = latestOfferedSnap;
          if (offeredSnap != null) applyOffered(offeredSnap);
          final districtSnap = latestDistrictSnap;
          if (districtSnap != null) applyDistrict(districtSnap);
          if (districtId.isEmpty || driverSubId.isEmpty) {
            subDistrictSubscription?.cancel();
            subDistrictSubscription = null;
            publish();
            return;
          }
          bindDistrictListeners(districtId: districtId);
          publish();
        });

        RideActionOutbox.instance.revision.addListener(publish);

        controller.onCancel = () {
          RideActionOutbox.instance.revision.removeListener(publish);
          assignedSubscription?.cancel();
          offeredSubscription?.cancel();
          subDistrictSubscription?.cancel();
          driverSubscription?.cancel();
        };
      },
    );

    return controller.stream;
  }

  Stream<List<Ride>> watchRideHistoryForCustomer(
    String customerId, {
    RideStatus? statusFilter,
  }) {
    var query = _firestore
        .collection('rides')
        .where('customerId', isEqualTo: customerId);
    if (statusFilter != null) {
      query = query.where('status', isEqualTo: statusFilter.value);
    }
    return query
        .orderBy('createdAt', descending: true)
        .limit(40)
        .snapshots()
        .map(
          (snapshot) => statusFilter != null
              ? snapshot.docs
                  .map((doc) => Ride.fromMap(doc.id, doc.data()))
                  .toList()
              : _historyFromSnapshot(snapshot),
        );
  }

  Stream<List<Ride>> watchRideHistoryForDriver(
    String driverId, {
    RideStatus? statusFilter,
  }) {
    var query =
        _firestore.collection('rides').where('driverId', isEqualTo: driverId);
    if (statusFilter != null) {
      query = query.where('status', isEqualTo: statusFilter.value);
    }
    return query
        .orderBy('createdAt', descending: true)
        .limit(40)
        .snapshots()
        .map(
          (snapshot) => statusFilter != null
              ? snapshot.docs
                  .map((doc) => Ride.fromMap(doc.id, doc.data()))
                  .toList()
              : _historyFromSnapshot(snapshot),
        );
  }

  List<Ride> _historyFromSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final rides = snapshot.docs
        .map((doc) => Ride.fromMap(doc.id, doc.data()))
        .where(
          (ride) =>
              ride.status == RideStatus.completed ||
              ride.status == RideStatus.cancelled,
        )
        .toList();
    rides.sort(
      (a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
    );
    return rides;
  }

  Future<void> acceptRide({
    required String rideId,
    required String driverId,
    int? expectedFareIqd,
  }) async {
    try {
      await _functions
          .httpsCallable(
            'acceptRide',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
          )
          .call({
            'rideId': rideId,
            if (expectedFareIqd != null) 'expectedFareIqd': expectedFareIqd,
          });
      NotificationService.clearDriverRideOffer(rideId);
    } catch (error) {
      _rethrowRideCallable(error);
    }
  }

  Future<void> rejectRide({
    required String rideId,
    required String driverId,
  }) async {
    try {
      await _functions.httpsCallable('rejectRide').call({'rideId': rideId});
      NotificationService.clearDriverRideOffer(rideId);
    } catch (error) {
      // Still clear local offer so the driver is not stuck on a dead request.
      NotificationService.clearDriverRideOffer(rideId);
      _rethrowRideCallable(error);
    }
  }

  Future<void> _callExistingDriverAction(
    String rideId,
    RideOfflineAction action,
  ) async {
    final name = switch (action) {
      RideOfflineAction.arrived => 'markArrivedAtPickup',
      RideOfflineAction.start => 'startRide',
      RideOfflineAction.complete => 'endRideAwaitingCash',
      RideOfflineAction.cash => 'confirmCashCollected',
    };
    try {
      await _functions
          .httpsCallable(
            name,
            options: HttpsCallableOptions(timeout: const Duration(seconds: 8)),
          )
          .call({'rideId': rideId});
    } catch (error) {
      _rethrowRideCallable(error);
    }
  }

  Future<void> _syncDriverRideActions(
    String rideId,
    List<RideQueuedAction> actions,
  ) async {
    try {
      await _functions
          .httpsCallable(
            'syncDriverRideActions',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 8)),
          )
          .call({
        'rideId': rideId,
        'actions': [for (final item in actions) item.toMap()],
      });
      return;
    } catch (error) {
      final text = error.toString().toLowerCase();
      final stateRejected = text.contains('ride_unavailable') ||
          text.contains('ride_not_ready') ||
          text.contains('failed-precondition');
      if (!isMissingRideSyncCallable(error) && !stateRejected) {
        _rethrowRideCallable(error);
      }
    }
    // Published 1.1.3 / 1.1.4 functions accept one legal status step.
    // Replay that step instead of dropping the rest of the queue.
    for (final item in actions) {
      await _callExistingDriverAction(rideId, item.action);
    }
  }

  Future<void> markArrivedAtPickup(String rideId) async {
    RideActionOutbox.instance.enqueueNow(rideId, RideOfflineAction.arrived);
  }

  Future<void> startRide(String rideId) async {
    RideActionOutbox.instance.enqueueNow(rideId, RideOfflineAction.start);
  }

  Future<void> endRideAwaitingCash(String rideId) async {
    RideActionOutbox.instance.enqueueNow(rideId, RideOfflineAction.complete);
  }

  Future<void> confirmCashCollected(String rideId) async {
    // Cloud Function already bumps monthlyRideCount + monthlyMonthKey.
    // Do not increment again from the client (double-counts the leaderboard).
    RideActionOutbox.instance.enqueueNow(rideId, RideOfflineAction.cash);
  }

  Future<void> submitDriverRating({
    required String rideId,
    required String customerId,
    required int rating,
    String feedback = '',
  }) async {
    if (rating < 1 || rating > 5) {
      throw ArgumentError.value(rating, 'rating', 'Must be between 1 and 5');
    }
    try {
      await _functions.httpsCallable('submitDriverRating').call({
        'rideId': rideId,
        'rating': rating,
        'feedback': feedback.trim(),
      });
    } catch (error) {
      _rethrowRideCallable(error);
    }
  }

  /// Applies commission split and updates driver totals for a paid ride.
  /// Safe to retry when cash was collected but earnings were not applied yet.
  Future<void> finishRideAndApplyEarnings(String rideId) async {
    try {
      await _functions.httpsCallable('applyPendingRideEarnings').call({
        'rideId': rideId,
        'limit': 1,
      });
    } catch (error) {
      _rethrowRideCallable(error);
    }
  }

  /// Backfills rides where cash was collected but earnings were never applied.
  Future<int> applyPendingEarnings({int limit = 100}) async {
    try {
      final result = await _functions
          .httpsCallable('applyPendingRideEarnings')
          .call({'limit': limit});
      final data = Map<String, dynamic>.from(result.data as Map? ?? {});
      return (data['applied'] as num?)?.toInt() ?? 0;
    } catch (error) {
      _rethrowRideCallable(error);
    }
  }

  Future<void> cancelRide(
    String rideId, {
    UserRole cancelledBy = UserRole.customer,
    bool tripCompleted = false,
  }) async {
    try {
      await _functions
          .httpsCallable(
            'cancelRide',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 20)),
          )
          .call({
        'rideId': rideId,
        'cancelledBy': cancelledBy.value,
        if (tripCompleted) 'tripCompleted': true,
      });
      NotificationService.clearDriverRideOffer(rideId);
    } catch (error) {
      _rethrowRideCallable(error);
    }
  }

  /// Marks a completed trip without cancelling. Safe no-op when the callable
  /// is not deployed yet; the local customer report still hides Cancel.
  Future<void> reportCustomerTripCompleted(String rideId) async {
    try {
      await _functions
          .httpsCallable(
            'reportCustomerTripCompleted',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 8)),
          )
          .call({'rideId': rideId});
    } catch (_) {
      // Local report is the source of truth until this callable exists.
    }
  }
}
