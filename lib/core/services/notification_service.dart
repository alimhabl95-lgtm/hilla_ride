import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hilla_ride/core/config/firebase_config.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/geo_polygon.dart';
import 'package:hilla_ride/core/utils/perf_trace.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hilla_ride/features/customer/customer_ride_navigation.dart';
import 'package:hilla_ride/features/shared/navigation/announcement_navigation.dart';
import 'package:permission_handler/permission_handler.dart';

enum RideAlertType {
  driverRideRequest,
  customerRideAccepted,
  chatMessage,
  driverRideReminder,
}

class RideAlertEvent {
  const RideAlertEvent({
    required this.type,
    required this.title,
    required this.body,
    this.rideId,
    this.showInApp = true,
  });

  final RideAlertType type;
  final String title;
  final String body;
  final String? rideId;
  final bool showInApp;
}

/// Notifies listeners again when the same ride offer is published twice.
class RideOfferSignal extends ValueNotifier<String?> {
  RideOfferSignal() : super(null);

  void republish(String rideId) {
    if (value == rideId) {
      notifyListeners();
    } else {
      value = rideId;
    }
  }
}

class NotificationService {
  NotificationService._();

  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  static final StreamController<RideAlertEvent> _rideAlertController =
      StreamController<RideAlertEvent>.broadcast();
  static StreamSubscription<Ride?>? _driverRideSubscription;
  static StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _driverOfferSubscription;
  static StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _driverDistrictOfferSubscription;
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _driverProfileSubscription;
  static String _driverSubDistrictId = '';
  static double? _driverLat;
  static double? _driverLng;
  static String _driverAlertUid = '';
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _pendingOfferRideSubscription;
  static String? _watchedPendingOfferRideId;
  static StreamSubscription<Ride?>? _customerRideSubscription;
  static RideStatus? _lastCustomerRideStatus;
  static final Set<String> _notifiedDriverRideIds = {};
  static final Set<String> _presentedOfferIds = {};
  static final Set<String> _suppressedDriverRideIds = {};
  static final Set<String> _notifiedCustomerAcceptedRideIds = {};
  static StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _announcementSubscription;
  static var _announcementListenerReady = false;
  static var _initialized = false;
  static var _backgroundReady = false;
  static var _alertListenGeneration = 0;
  static var appInForeground = true;
  static final Set<String> _shownChatMessageIds = {};

  static const _driverChannelId = 'driver_ride_requests_v221_alert';
  static const _overlayEvents = MethodChannel('hilla_ride/ride_overlay_events');
  static final AudioPlayer _rideRequestPlayer = AudioPlayer();
  static String? _rideRequestSoundFor;
  static const _customerChannelId = 'customer_ride_updates_v9_default';
  static const _chatChannelId = 'ride_chat_messages_v8_default';
  static const _generalChannelId = 'general_updates_v3';
  static const _announcementChannelId = 'admin_announcements_v3';
  static const _driverRideNotificationId = 74001;

  static final RideOfferSignal pendingDriverOfferId = RideOfferSignal();
  static Ride? pendingDriverOfferRide;

  /// After Accept on Android, show active ride UI before Firestore catches up.
  static final ValueNotifier<String?> androidOptimisticActiveRideId =
      ValueNotifier<String?>(null);

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool isAndroidOptimisticActive(String? rideId) {
    if (kIsWeb || rideId == null || rideId.isEmpty) return false;
    return androidOptimisticActiveRideId.value == rideId;
  }

  static void markAndroidDriverAccepted(String rideId) {
    if (kIsWeb || rideId.isEmpty) return;
    clearDriverRideOffer(rideId);
    androidOptimisticActiveRideId.value = rideId;
  }

  static void syncAndroidOptimisticActiveRide(Ride? ride) {
    if (kIsWeb) return;
    final optimisticId = androidOptimisticActiveRideId.value;
    if (optimisticId == null) return;
    if (ride == null || ride.id != optimisticId) return;
    switch (ride.status) {
      case RideStatus.accepted:
      case RideStatus.inProgress:
      case RideStatus.awaitingCashPayment:
        androidOptimisticActiveRideId.value = null;
      default:
        break;
    }
  }

  static Stream<RideAlertEvent> get rideAlertStream =>
      _rideAlertController.stream;

  static void noteLifecycle(AppLifecycleState state) {
    appInForeground = state == AppLifecycleState.resumed;
  }

  /// One tray alert per chat message, including across the background isolate.
  static bool claimChatAlertSync(String messageId) {
    final id = messageId.trim();
    if (id.isEmpty) return true;
    if (_shownChatMessageIds.contains(id)) return false;
    _shownChatMessageIds.add(id);
    if (_shownChatMessageIds.length > 80) {
      _shownChatMessageIds.remove(_shownChatMessageIds.first);
    }
    unawaited(_persistChatClaim(id));
    return true;
  }

  static Future<void> _persistChatClaim(String messageId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      const key = 'shown_chat_pushes';
      final stored = prefs.getStringList(key)?.toList() ?? <String>[];
      if (!stored.contains(messageId)) stored.add(messageId);
      final trimmed =
          stored.length > 80 ? stored.sublist(stored.length - 80) : stored;
      await prefs.setStringList(key, trimmed);
    } catch (error) {
      debugPrint('persist chat claim failed: $error');
    }
  }

  static Future<void> loadChatClaims() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _shownChatMessageIds.addAll(
        prefs.getStringList('shown_chat_pushes') ?? const <String>[],
      );
    } catch (error) {
      debugPrint('load chat claims failed: $error');
    }
  }

  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (!kIsWeb) {
      await _requestPlatformPermissions();
      await loadChatClaims();
      await _ensureLocalNotificationsReady(requestPermissions: true);
      await _clearLegacyAndroidSoundPreferences();
      await _createAndroidChannels();

      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
      FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen(_handleOpenedMessage);
      unawaited(_handleInitialMessage());
    }
  }

  static Future<void> _handleInitialMessage() async {
    final message = await _messaging.getInitialMessage();
    if (message != null) {
      await _dispatchRemoteAlert(
        message,
        playInAppSound: false,
        openedFromTap: true,
      );
    }
  }

  @pragma('vm:entry-point')
  static void _onLocalNotificationResponse(NotificationResponse response) {
    final payload = response.payload?.trim();
    if (payload == null || payload.isEmpty) return;
    if (payload.startsWith('announcement:')) {
      AnnouncementNavigation.openFromLocalPayload(payload);
      return;
    }
    if (payload.startsWith('customer:')) {
      CustomerRideNavigation.openSession(payload.substring('customer:'.length));
      unawaited(stopAlertSound());
      return;
    }
    if (payload.startsWith('chat:')) {
      ChatNavigation.open(payload.substring('chat:'.length));
      unawaited(stopAlertSound());
      return;
    }
    final rideId = payload.startsWith('driver:')
        ? payload.substring('driver:'.length)
        : payload;
    unawaited(_openOfferIfInArea(rideId));
    unawaited(stopAlertSound());
  }

  /// Re-check notification permission (e.g. when driver goes online).
  ///
  /// A force-stopped app receives nothing until the driver opens it again.
  /// Denying notification permission, or a manufacturer battery restriction,
  /// also hides the banner. High-priority FCM still needs the channel enabled.
  static Future<void> ensureAndroidAlertPermissions() async {
    if (!isAndroid) return;
    await Permission.notification.request();
    final androidPlugin =
        _localNotifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();
  }

  /// Optional. Drivers open this from settings. Startup and Online do not.
  static Future<void> openBatteryExemptionSettings() async {
    if (!isAndroid) return;
    try {
      await Permission.ignoreBatteryOptimizations.request();
    } catch (error) {
      debugPrint('battery optimization request failed: $error');
      await openAppSettings();
    }
  }

  static Future<void> unlockAudioIfNeeded() async {}

  static Future<void> _requestPlatformPermissions() async {
    if (kIsWeb) return;

    if (defaultTargetPlatform == TargetPlatform.android) {
      await Permission.notification.request();
      final androidPlugin =
          _localNotifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
    }

    await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  static Future<void> _ensureLocalNotificationsReady({
    required bool requestPermissions,
  }) async {
    if (_backgroundReady && !requestPermissions) return;

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    final iosSettings = DarwinInitializationSettings(
      requestAlertPermission: requestPermissions,
      requestBadgePermission: requestPermissions,
      requestSoundPermission: requestPermissions,
    );

    await _localNotifications.initialize(
      InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      ),
      onDidReceiveNotificationResponse: _onLocalNotificationResponse,
      onDidReceiveBackgroundNotificationResponse: _onLocalNotificationResponse,
    );

    _backgroundReady = true;
  }

  static Future<void> _createAndroidChannels() async {
    final androidPlugin = _localNotifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;

    // A channel's sound cannot be changed after Android creates it.
    // Delete the ids that were created with a custom sound, then create them
    // again so chat and ride alerts use the phone sound.
    final prefs = await SharedPreferences.getInstance();
    const migrationKey = 'notification_channels_default_sound_179';
    final migrate = prefs.getBool(migrationKey) != true;
    for (final stale in const [
      'driver_ride_requests_v219_alert',
      'driver_ride_requests_v219_tone',
      'driver_ride_requests_v218_tone',
      'driver_ride_requests_v217_tone',
      'driver_ride_requests_v216_tone',
      'driver_ride_requests_v115_tone',
      'driver_ride_requests_v19_default',
      'driver_ride_requests_v18_default',
      'driver_ride_requests_v17_alert',
      'driver_ride_requests_v16_default',
      'driver_ride_requests_v15_default',
      'driver_ride_requests_v14_default',
      'customer_ride_updates_v8_default',
      'customer_ride_updates_v7_default',
      'ride_chat_messages_v7_alert',
      'ride_chat_messages_v6_default',
      'ride_chat_messages_v5_default',
      'ride_chat_messages_v4_default',
      'general_updates_v2',
      'general_updates_v1',
      'admin_announcements_v2',
      'admin_announcements',
    ]) {
      try {
        await androidPlugin.deleteNotificationChannel(stale);
      } catch (_) {}
    }
    if (migrate) {
      for (final current in const [
        _driverChannelId,
        _customerChannelId,
        _chatChannelId,
      ]) {
        try {
          await androidPlugin.deleteNotificationChannel(current);
        } catch (_) {}
      }
    }

    await androidPlugin.createNotificationChannel(
      AndroidNotificationChannel(
        _driverChannelId,
        'تنبيهات طلبات الرحلات',
        description: 'Ride alerts. The two-second tone is played by the ride player.',
        importance: Importance.high,
        playSound: false,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 500, 200, 500, 200, 500]),
        showBadge: true,
        enableLights: true,
        ledColor: const Color(0xFF0E948C),
      ),
    );
    await androidPlugin.createNotificationChannel(
      const AndroidNotificationChannel(
        _customerChannelId,
        'Customer ride updates',
        description: 'Ride updates use the phone notification sound',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );
    await androidPlugin.createNotificationChannel(
      AndroidNotificationChannel(
        _chatChannelId,
        'Ride chat messages',
        description: 'Chat messages with sound and vibration',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 250, 120, 250]),
        showBadge: true,
      ),
    );
    await androidPlugin.createNotificationChannel(
      const AndroidNotificationChannel(
        _generalChannelId,
        'Updates',
        description: 'Trip updates from Hello Tuk-Tuk',
        importance: Importance.high,
        playSound: true,
      ),
    );
    await androidPlugin.createNotificationChannel(
      const AndroidNotificationChannel(
        _announcementChannelId,
        'Announcements',
        description: 'Important messages from Hello Tuk-Tuk',
        importance: Importance.high,
        playSound: true,
      ),
    );
    // Recreate the previous generation too, so a server that still names
    // the older channel also uses the phone's default sound.
    for (final previous in const [
      ('customer_ride_updates_v8_default', 'Customer ride updates', Importance.max),
      ('general_updates_v2', 'Updates', Importance.high),
      ('admin_announcements_v2', 'Announcements', Importance.high),
    ]) {
      await androidPlugin.createNotificationChannel(
        AndroidNotificationChannel(
          previous.$1,
          previous.$2,
          importance: previous.$3,
          playSound: true,
        ),
      );
    }
    if (migrate) {
      await prefs.setBool(migrationKey, true);
    }
  }

  static Future<String?> getToken() async {
    if (kIsWeb) return null;
    if (defaultTargetPlatform == TargetPlatform.iOS) return _getIosToken();
    return _messaging.getToken();
  }

  /// iOS cannot issue an FCM token until APNs has registered the device;
  /// calling getToken() earlier throws `apns-token-not-set`.
  static var _iosApnsRegistered = false;

  static Future<String?> _getIosToken() async {
    try {
      var apnsToken = await _messaging.getAPNSToken();
      if (apnsToken == null && !_iosApnsRegistered) {
        for (var attempt = 0; attempt < 15 && apnsToken == null; attempt++) {
          await Future<void>.delayed(const Duration(seconds: 2));
          apnsToken = await _messaging.getAPNSToken();
        }
      }
      if (apnsToken == null) {
        debugPrint('FCM: APNs token not available yet');
        return null;
      }
      _iosApnsRegistered = true;
      return await _messaging.getToken();
    } catch (error) {
      debugPrint('FCM iOS getToken failed: $error');
      return null;
    }
  }

  static Stream<String> tokenRefresh() => _messaging.onTokenRefresh;

  static Future<void> saveTokenForUser({
    required FirebaseFirestore firestore,
    required String uid,
    required UserRole role,
    required String token,
  }) async {
    final collection = role == UserRole.driver ? 'drivers' : 'users';
    var localeCode = 'ar';
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('app_locale_code');
      if (saved != null && saved.trim().isNotEmpty) {
        localeCode = saved.trim();
      }
    } catch (_) {}
    final payload = {
      'fcmToken': token,
      'fcmUpdatedAt': FieldValue.serverTimestamp(),
      'appLocale': localeCode,
    };
    await firestore.collection(collection).doc(uid).set(
      payload,
      SetOptions(merge: true),
    );
    if (role == UserRole.driver) {
      try {
        await firestore.collection('users').doc(uid).update(payload);
      } catch (_) {}
    }
  }

  static void notifyDriverRideIfNew(Ride ride) => _notifyDriverRideIfNew(ride);

  static Future<void> notifyDriverRideReminder({
    required String title,
    required String body,
    required String rideId,
  }) {
    return _triggerRideAlert(
      type: RideAlertType.driverRideReminder,
      title: title,
      body: body,
      rideId: rideId,
      showInAppAlert: false,
    );
  }

  static bool wasDriverOfferSuppressed(String rideId) =>
      _suppressedDriverRideIds.contains(rideId);

  static String _suppressedPrefsKey(String uid) => 'driver_suppressed_rides_$uid';

  static Future<void> _loadSuppressedOffersForDriver(String uid) async {
    if (uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(_suppressedPrefsKey(uid)) ?? const [];
      _suppressedDriverRideIds.addAll(stored);
      _notifiedDriverRideIds.addAll(stored);
    } catch (error) {
      debugPrint('load suppressed offers failed: $error');
    }
  }

  static Future<void> _persistSuppressedOffer(String uid, String rideId) async {
    if (uid.isEmpty || rideId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _suppressedPrefsKey(uid);
      final stored = prefs.getStringList(key)?.toSet() ?? <String>{};
      stored.add(rideId);
      if (stored.length > 200) {
        final trimmed = stored.toList()..sort();
        stored
          ..clear()
          ..addAll(trimmed.skip(trimmed.length - 200));
      }
      await prefs.setStringList(key, stored.toList());
    } catch (error) {
      debugPrint('persist suppressed offer failed: $error');
    }
  }

  static void suppressDriverRideOffer(String rideId) {
    if (rideId.isEmpty) return;
    _suppressedDriverRideIds.add(rideId);
    _notifiedDriverRideIds.add(rideId);
    final uid = _driverAlertUid.trim().isNotEmpty
        ? _driverAlertUid
        : (FirebaseAuth.instance.currentUser?.uid ?? '');
    unawaited(_persistSuppressedOffer(uid, rideId));
    clearDriverRideOffer(rideId);
  }

  static void clearDriverRideOffer(String rideId) {
    if (pendingDriverOfferId.value == rideId) {
      pendingDriverOfferId.value = null;
      pendingDriverOfferRide = null;
    }
    _stopWatchingPendingOfferRide(rideId);
    stopAlertSound();
    if (!kIsWeb) {
      unawaited(_localNotifications.cancel(_driverRideNotificationId));
    }
  }

  static void _stopWatchingPendingOfferRide([String? rideId]) {
    if (rideId != null &&
        _watchedPendingOfferRideId != null &&
        _watchedPendingOfferRideId != rideId) {
      return;
    }
    unawaited(_pendingOfferRideSubscription?.cancel());
    _pendingOfferRideSubscription = null;
    _watchedPendingOfferRideId = null;
  }

  static void _watchPendingOfferRide(String rideId) {
    if (rideId.isEmpty) return;
    if (_watchedPendingOfferRideId == rideId) return;
    _stopWatchingPendingOfferRide();
    _watchedPendingOfferRideId = rideId;
    final uid = _driverAlertUid;
    _pendingOfferRideSubscription = FirebaseFirestore.instance
        .collection('rides')
        .doc(rideId)
        .snapshots()
        .listen(
      (snapshot) {
        if (!snapshot.exists) {
          clearDriverRideOffer(rideId);
          return;
        }
        final data = snapshot.data();
        if (data == null) {
          clearDriverRideOffer(rideId);
          return;
        }
        final status =
            RideStatusX.fromString(data['status'] as String?);
        if (status == RideStatus.cancelled) {
          clearDriverRideOffer(rideId);
          return;
        }
        final assigned = data['driverId'];
        final takenByOther = assigned is String &&
            assigned.trim().isNotEmpty &&
            uid.isNotEmpty &&
            assigned != uid;
        if (takenByOther &&
            (status == RideStatus.accepted ||
                status == RideStatus.inProgress ||
                status == RideStatus.awaitingCashPayment ||
                status == RideStatus.completed)) {
          clearDriverRideOffer(rideId);
          return;
        }
        final rejected = (data['rejectedDriverIds'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        if (uid.isNotEmpty && rejected.contains(uid)) {
          clearDriverRideOffer(rideId);
          return;
        }
        final rideSub = (data['subDistrictId'] as String?)?.trim() ?? '';
        if (_driverSubDistrictId.isNotEmpty &&
            (rideSub.isEmpty || rideSub != _driverSubDistrictId)) {
          clearDriverRideOffer(rideId);
        }
      },
      onError: (Object error) {
        debugPrint('pending offer ride watch error: $error');
      },
    );
  }

  static void setPendingDriverOffer(Ride ride) {
    pendingDriverOfferRide = ride;
    if (ride.createdAt != null) {
      PerfTrace.lastMs['notify.offerFromCreate'] =
          DateTime.now().difference(ride.createdAt!).inMilliseconds;
    }
    pendingDriverOfferId.republish(ride.id);
    _watchPendingOfferRide(ride.id);
  }

  /// Surfaces an incoming offer for the driver home + alert "Open request" path.
  static void presentDriverOffer(String rideId, {Ride? ride}) {
    if (rideId.isEmpty) return;
    if (ride != null && ride.id == rideId) {
      pendingDriverOfferRide = ride;
    }
    final createdAt = ride?.createdAt ?? pendingDriverOfferRide?.createdAt;
    if (createdAt != null) {
      PerfTrace.lastMs['notify.offerFromCreate'] =
          DateTime.now().difference(createdAt).inMilliseconds;
    }
    pendingDriverOfferId.republish(rideId);
    _watchPendingOfferRide(rideId);
  }

  static Future<void> notifyChatMessage({
    required String title,
    required String body,
    String? rideId,
    String? messageId,
  }) {
    if (messageId != null && !claimChatAlertSync(messageId)) {
      return Future.value();
    }
    if (rideId != null &&
        rideId.isNotEmpty &&
        ChatNavigation.foregroundRideId == rideId) {
      return Future.value();
    }
    return _triggerRideAlert(
      type: RideAlertType.chatMessage,
      title: title,
      body: body,
      rideId: rideId,
    );
  }

  static void notifyCustomerRideAccepted(Ride ride) {
    if (ride.status != RideStatus.accepted ||
        !_notifiedCustomerAcceptedRideIds.add(ride.id)) {
      return;
    }
    unawaited(() async {
      final copy = await _ridePushCopy(RideAlertType.customerRideAccepted);
      await _triggerRideAlert(
        type: RideAlertType.customerRideAccepted,
        title: copy.title,
        body: copy.body,
        rideId: ride.id,
      );
    }());
  }

  static bool _markRideAlerted(String rideId) {
    if (rideId.isEmpty) return false;
    if (_suppressedDriverRideIds.contains(rideId)) return false;
    if (_notifiedDriverRideIds.contains(rideId)) return false;
    _notifiedDriverRideIds.add(rideId);
    final uid = _driverAlertUid.trim().isNotEmpty
        ? _driverAlertUid
        : (FirebaseAuth.instance.currentUser?.uid ?? '');
    unawaited(_persistAlertedRide(uid, rideId));
    return true;
  }

  static Future<void> _loadAlertedRides(String uid) async {
    if (uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList('driver_alerted_rides_$uid') ?? const [];
      _notifiedDriverRideIds.addAll(stored);
    } catch (error) {
      debugPrint('load alerted rides failed: $error');
    }
  }

  static Future<void> _persistAlertedRide(String uid, String rideId) async {
    if (uid.isEmpty || rideId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'driver_alerted_rides_$uid';
      final stored = prefs.getStringList(key)?.toSet() ?? <String>{};
      stored.add(rideId);
      if (stored.length > 200) {
        final trimmed = stored.toList();
        stored
          ..clear()
          ..addAll(trimmed.skip(trimmed.length - 200));
      }
      await prefs.setStringList(key, stored.toList());
    } catch (error) {
      debugPrint('persist alerted ride failed: $error');
    }
  }

  /// Background isolate: one alert per ride, even if FCM is delivered twice.
  static Future<bool> claimBackgroundRideAlert(String rideId) async {
    if (rideId.isEmpty) return false;
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final stored =
          prefs.getStringList('driver_alerted_rides_$uid') ?? const <String>[];
      if (stored.contains(rideId)) return false;
    }
    return _markRideAlerted(rideId);
  }

  static void _notifyDriverRideIfNew(Ride ride) {
    if (ride.status != RideStatus.matched) return;
    if (_suppressedDriverRideIds.contains(ride.id)) return;
    if (!_presentedOfferIds.add(ride.id)) return;

    setPendingDriverOffer(ride);
    unawaited(unlockAudioIfNeeded());
    // Firestore fallback when FCM was missed: still ring + vibrate via the
    // local notification channel (same path as data-only Android pushes).
    unawaited(_presentBackgroundDriverOffer(ride.id));
  }

  static Future<void> _presentBackgroundDriverOffer(String rideId) async {
    if (!_markRideAlerted(rideId)) return;
    final copy = await _ridePushCopy(RideAlertType.driverRideRequest);
    await _triggerRideAlert(
      type: RideAlertType.driverRideRequest,
      title: copy.title,
      body: copy.body,
      playInAppSound: false,
      showInAppAlert: false,
      showLocalNotification: true,
      rideId: rideId,
    );
  }

  static Future<({String title, String body})> _ridePushCopy(
    RideAlertType type,
  ) async {
    if (type == RideAlertType.driverRideRequest) {
      return (
        title: 'طلب مشوار جديد',
        body: 'لديك طلب مشوار جديد، اضغط لعرض التفاصيل.',
      );
    }
    return (
      title: 'تم قبول مشوارك',
      body: 'تم قبول طلبك من قبل السائق، السائق في طريقه إليك.',
    );
  }

  static Future<void> _startDriverOfferWatch(
    FirebaseFirestore firestore,
    String uid,
    int generation,
  ) async {
    await _loadSuppressedOffersForDriver(uid);
    await _loadAlertedRides(uid);
    if (generation != _alertListenGeneration || _driverAlertUid != uid) return;

    var primed = false;
    void handleOfferDocs(
      Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    ) {
      if (!primed) {
        primed = true;
        for (final doc in docs) {
          _notifiedDriverRideIds.add(doc.id);
        }
        return;
      }
      for (final doc in docs) {
        final data = doc.data();
        final assigned = data['driverId'];
        if (assigned is String && assigned.trim().isNotEmpty) continue;
        final offered = (data['offeredDriverIds'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        if (!offered.contains(uid)) continue;
        final rideSub = (data['subDistrictId'] as String?)?.trim() ?? '';
        if (rideSub.isEmpty ||
            _driverSubDistrictId.isEmpty ||
            rideSub != _driverSubDistrictId) {
          continue;
        }
        if (!_driverInsideAssignedArea()) continue;
        final rejected = (data['rejectedDriverIds'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        if (rejected.contains(uid)) continue;
        if (_suppressedDriverRideIds.contains(doc.id)) continue;
        _notifyDriverRideIfNew(Ride.fromMap(doc.id, data));
      }
    }

    _driverOfferSubscription = firestore
        .collection('rides')
        .where('offeredDriverIds', arrayContains: uid)
        .where('status', isEqualTo: RideStatus.matched.value)
        .limit(5)
        .snapshots()
        .listen(
      (snapshot) => handleOfferDocs(snapshot.docs),
      onError: (Object error) {
        debugPrint('driver offer notification listen error: $error');
      },
    );

    _driverProfileSubscription =
        firestore.collection('drivers').doc(uid).snapshots().listen(
      (snapshot) {
        final data = snapshot.data();
        final next =
            (data?['assignedSubDistrictId'] as String?)?.trim() ?? '';
        final previous = _driverSubDistrictId;
        _driverSubDistrictId = next;
        _driverLat = (data?['latitude'] as num?)?.toDouble();
        _driverLng = (data?['longitude'] as num?)?.toDouble();
        final pending = pendingDriverOfferRide;
        if (previous != next &&
            next.isNotEmpty &&
            pending != null &&
            pending.subDistrictId.trim() != next) {
          clearDriverRideOffer(pending.id);
        }
      },
      onError: (Object error) {
        debugPrint('driver profile notification listen error: $error');
      },
    );
  }

  static void startRideAlertListeners({
    required FirebaseFirestore firestore,
    required String uid,
    required UserRole role,
  }) {
    stopRideAlertListeners();
    _lastCustomerRideStatus = null;
    _notifiedCustomerAcceptedRideIds.clear();

    if (role == UserRole.driver) {
      final generation = ++_alertListenGeneration;
      _driverAlertUid = uid;
      unawaited(ensureAndroidAlertPermissions());
      unawaited(_startDriverOfferWatch(firestore, uid, generation));
      return;
    }

    if (role == UserRole.customer) {
      var primed = false;
      _customerRideSubscription = firestore
          .collection('rides')
          .where('customerId', isEqualTo: uid)
          .where('status', whereIn: [
            RideStatus.matched.value,
            RideStatus.accepted.value,
            RideStatus.inProgress.value,
            RideStatus.awaitingCashPayment.value,
          ])
          .limit(1)
          .snapshots()
          .map((snapshot) {
        if (snapshot.docs.isEmpty) return null;
        final doc = snapshot.docs.first;
        return Ride.fromMap(doc.id, doc.data());
      }).listen((ride) {
        if (!primed) {
          primed = true;
          _lastCustomerRideStatus = ride?.status;
          if (ride != null && ride.status == RideStatus.accepted) {
            _notifiedCustomerAcceptedRideIds.add(ride.id);
          }
          return;
        }
        if (ride == null) {
          _lastCustomerRideStatus = null;
          return;
        }

        final previousStatus = _lastCustomerRideStatus;
        _lastCustomerRideStatus = ride.status;

        final acceptedNow = ride.status == RideStatus.accepted &&
            previousStatus != RideStatus.accepted &&
            _notifiedCustomerAcceptedRideIds.add(ride.id);
        if (!acceptedNow || defaultTargetPlatform == TargetPlatform.iOS) {
          return;
        }
        unawaited(() async {
          final copy = await _ridePushCopy(
            RideAlertType.customerRideAccepted,
          );
          await _triggerRideAlert(
            type: RideAlertType.customerRideAccepted,
            title: copy.title,
            body: copy.body,
            playInAppSound: false,
            rideId: ride.id,
          );
        }());
      });
    }
  }

  static void stopRideAlertListeners() {
    unawaited(_driverRideSubscription?.cancel());
    unawaited(_driverOfferSubscription?.cancel());
    unawaited(_driverDistrictOfferSubscription?.cancel());
    unawaited(_driverProfileSubscription?.cancel());
    unawaited(_customerRideSubscription?.cancel());
    _stopWatchingPendingOfferRide();
    _driverRideSubscription = null;
    _driverOfferSubscription = null;
    _driverDistrictOfferSubscription = null;
    _driverProfileSubscription = null;
    _driverSubDistrictId = '';
    _driverLat = null;
    _driverLng = null;
    _driverAlertUid = '';
    _customerRideSubscription = null;
    _lastCustomerRideStatus = null;
    _notifiedCustomerAcceptedRideIds.clear();
  }

  static void stopAnnouncementListener() {
    unawaited(_announcementSubscription?.cancel());
    _announcementSubscription = null;
    _announcementListenerReady = false;
  }

  static void startAnnouncementListener({
    required FirebaseFirestore firestore,
    required String audience,
  }) {
    if (kIsWeb) return;

    _announcementSubscription?.cancel();
    _announcementListenerReady = false;

    _announcementSubscription = firestore
        .collection('announcements')
        .where('audience', isEqualTo: audience)
        .limit(12)
        .snapshots()
        .listen((snapshot) {
      if (!_announcementListenerReady) {
        _announcementListenerReady = true;
        return;
      }

      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final data = change.doc.data();
        if (data == null) continue;
        unawaited(
          _showAnnouncementNotification(
            title: data['title'] as String? ?? 'Announcement',
            body: data['body'] as String? ?? '',
            announcementId: change.doc.id,
            competitionId: '${data['competitionId'] ?? ''}'.trim(),
            audience: audience,
          ),
        );
      }
    });
  }

  /// GPS must sit inside the selected work area before a new offer is shown.
  /// A missing fix does not block the offer; the server still checks it.
  static bool _driverInsideAssignedArea() {
    final lat = _driverLat;
    final lng = _driverLng;
    final subId = _driverSubDistrictId;
    if (lat == null || lng == null || subId.isEmpty) return true;
    final sub = ServiceAreaCatalog.instance.subDistrictConfig(subId);
    if (sub == null) return true;
    final hasPolygon = sub.boundary != null && sub.boundary!.length >= 3;
    return GeoPolygon.isWithinBoundary(
      point: LatLng(lat, lng),
      center: sub.center,
      radiusKm: hasPolygon ? sub.searchRadiusKm : sub.searchRadiusKm + 2,
      storedBoundary: sub.boundary,
    );
  }

  /// Offer popup only when this driver's approved ناحية matches the pickup.
  static Future<Ride?> _rideIfInDriverArea(String rideId) async {
    if (rideId.isEmpty) return null;
    final storedUid = _driverAlertUid.trim();
    final uid = storedUid.isNotEmpty
        ? storedUid
        : (FirebaseAuth.instance.currentUser?.uid ?? '');
    if (uid.isEmpty) return null;
    try {
      final rideSnap = await FirebaseFirestore.instance
          .collection('rides')
          .doc(rideId)
          .get()
          .timeout(const Duration(seconds: 8));
      final driverSnap = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 8));
      final data = rideSnap.data();
      final driver = driverSnap.data();
      if (!rideSnap.exists || data == null || driver == null) return null;
      final rideSub = (data['subDistrictId'] as String?)?.trim() ?? '';
      final driverSub =
          (driver['assignedSubDistrictId'] as String?)?.trim() ?? '';
      if (rideSub.isEmpty || driverSub.isEmpty || rideSub != driverSub) {
        return null;
      }
      _driverLat = (driver['latitude'] as num?)?.toDouble();
      _driverLng = (driver['longitude'] as num?)?.toDouble();
      _driverSubDistrictId = driverSub;
      if (!_driverInsideAssignedArea()) return null;
      final offered = (data['offeredDriverIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[];
      if (!offered.contains(uid)) return null;
      final assigned = data['driverId'];
      if (assigned is String && assigned.trim().isNotEmpty) return null;
      if (data['status'] != RideStatus.matched.value) return null;
      final matchedAt = data['matchedAt'];
      if (matchedAt is Timestamp &&
          DateTime.now().difference(matchedAt.toDate()) >
              const Duration(minutes: 3)) {
        return null;
      }
      final rejected = (data['rejectedDriverIds'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[];
      if (rejected.contains(uid)) return null;
      _driverSubDistrictId = driverSub;
      return Ride.fromMap(rideSnap.id, data);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _openOfferIfInArea(String rideId) async {
    final ride = await _rideIfInDriverArea(rideId);
    if (ride == null) {
      clearDriverRideOffer(rideId);
      return;
    }
    setPendingDriverOffer(ride);
  }

  static Future<void> _handleForegroundMessage(RemoteMessage message) async {
    await _dispatchRemoteAlert(message);
  }

  static bool _rideOfferExpired(Object? raw) {
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) return false;
    final expiresAt = int.tryParse(text);
    if (expiresAt == null || expiresAt <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch > expiresAt;
  }

  static Future<void> _handleOpenedMessage(RemoteMessage message) async {
    await _dispatchRemoteAlert(
      message,
      playInAppSound: false,
      openedFromTap: true,
    );
  }

  static Future<void> _dispatchRemoteAlert(
    RemoteMessage message, {
    bool playInAppSound = true,
    bool openedFromTap = false,
  }) async {
    final type = message.data['type'];
    if (type == 'ride_cancelled' || type == 'ride_cancelled_driver') {
      final rideId = (message.data['rideId'] as String?)?.trim() ?? '';
      if (rideId.isNotEmpty) {
        clearDriverRideOffer(rideId);
      } else {
        unawaited(stopAlertSound());
        if (!kIsWeb) {
          unawaited(_localNotifications.cancel(_driverRideNotificationId));
        }
      }
      return;
    }

    if (type == 'ride_matched') {
      if (_rideOfferExpired(message.data['offerExpiresAt'])) return;
      final rideId = message.data['rideId'] as String?;
      if (rideId == null || rideId.isEmpty) return;
      final ride = await _rideIfInDriverArea(rideId);
      if (ride == null) return;
      setPendingDriverOffer(ride);
      if (openedFromTap) {
        _notifiedDriverRideIds.add(rideId);
        return;
      }
      // Android shows the system notification. iOS may not while the driver
      // app stays awake, so this process posts one local notification.
      if (!appInForeground &&
          message.notification != null &&
          defaultTargetPlatform != TargetPlatform.iOS) {
        return;
      }
      if (!_markRideAlerted(rideId)) return;
      final copy = await _ridePushCopy(RideAlertType.driverRideRequest);
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      await _triggerRideAlert(
        type: RideAlertType.driverRideRequest,
        title: message.data['title'] ??
            message.notification?.title ??
            copy.title,
        body: message.data['body'] ?? message.notification?.body ?? copy.body,
        playInAppSound: false,
        showInAppAlert: false,
        showLocalNotification:
            defaultTargetPlatform != TargetPlatform.android &&
                !(ios && appInForeground && message.notification != null),
        rideId: rideId,
      );
      return;
    }

    if (type == 'chat_message') {
      final rideId = (message.data['rideId'] as String?)?.trim() ?? '';
      final messageId = (message.data['messageId'] as String?)?.trim() ?? '';
      if (openedFromTap) {
        if (messageId.isNotEmpty) claimChatAlertSync(messageId);
        if (rideId.isNotEmpty) ChatNavigation.open(rideId);
        return;
      }
      if (rideId.isNotEmpty && ChatNavigation.foregroundRideId == rideId) {
        return;
      }
      if (!claimChatAlertSync(messageId)) return;
      if (!appInForeground && message.notification != null) return;
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      if (ios && message.notification != null && !appInForeground) return;
      await _triggerRideAlert(
        type: RideAlertType.chatMessage,
        title: message.data['title'] ??
            message.notification?.title ??
            'رسالة جديدة',
        body: message.data['body'] ?? message.notification?.body ?? '',
        playInAppSound: false,
        showInAppAlert: false,
        rideId: rideId.isEmpty ? null : rideId,
      );
      return;
    }

    if (type == 'ride_accepted') {
      final rideId = (message.data['rideId'] as String?)?.trim() ?? '';
      if (openedFromTap) {
        if (rideId.isNotEmpty) {
          _notifiedCustomerAcceptedRideIds.add(rideId);
          CustomerRideNavigation.openSession(rideId);
        }
        return;
      }
      if (rideId.isNotEmpty &&
          !_notifiedCustomerAcceptedRideIds.add(rideId)) {
        return;
      }
      final copy = await _ridePushCopy(RideAlertType.customerRideAccepted);
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      await _triggerRideAlert(
        type: RideAlertType.customerRideAccepted,
        title: message.data['title'] ??
            message.notification?.title ??
            copy.title,
        body: message.data['body'] ??
            message.notification?.body ??
            copy.body,
        playInAppSound: false,
        showLocalNotification: !ios &&
            (isAndroid || message.notification == null),
        showInAppAlert: !ios,
        rideId: rideId.isEmpty ? null : rideId,
      );
      return;
    }

    if (type == 'admin_broadcast') {
      if (openedFromTap) {
        AnnouncementNavigation.openFromRemoteData(message.data);
        return;
      }
      await _showAnnouncementNotification(
        title: message.data['title'] ??
            message.notification?.title ??
            'Announcement',
        body: message.data['body'] ?? message.notification?.body ?? '',
        announcementId: '${message.data['announcementId'] ?? ''}'.trim(),
        competitionId: '${message.data['competitionId'] ?? ''}'.trim(),
        audience: '${message.data['audience'] ?? ''}'.trim(),
      );
    }
  }

  static const _announcementNotificationBaseId = 99000;

  static Future<void> _showAnnouncementNotification({
    required String title,
    required String body,
    String announcementId = '',
    String competitionId = '',
    String audience = '',
  }) async {
    if (kIsWeb) return;

    final payload = _announcementPayload(
      announcementId: announcementId,
      competitionId: competitionId,
      audience: audience,
    );
    final notificationId = announcementId.isNotEmpty
        ? _announcementNotificationBaseId +
            (announcementId.hashCode.abs() % 1000)
        : 99;

    await _localNotifications.show(
      notificationId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _announcementChannelId,
          'Announcements',
          channelDescription: 'Important messages from Hello Tuk-Tuk',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: payload,
    );
  }

  static String? _announcementPayload({
    required String announcementId,
    required String competitionId,
    required String audience,
  }) {
    if (announcementId.isEmpty && competitionId.isEmpty) return null;
    final audienceToken = audience.trim();
    return 'announcement:$announcementId:$competitionId:$audienceToken';
  }

  static const _overlayChannel = MethodChannel('hilla_ride/ride_overlay');

  static Future<void> _showAndroidRideOverlay({
    required String rideId,
    required String title,
    required String body,
  }) async {
    try {
      await _overlayChannel.invokeMethod<bool>('show', {
        'rideId': rideId,
        'title': title,
        'body': body,
        'type': 'ride_matched',
      });
    } catch (_) {}
  }

  static void listenForNativeRideAction(void Function() onAction) {
    if (!isAndroid) return;
    _overlayEvents.setMethodCallHandler((call) async {
      if (call.method == 'ready') onAction();
    });
  }

  static Future<String> rideAlertDiagnosticsReport() async {
    if (!isAndroid) return '';
    final report = await _overlayChannel.invokeMethod<String>('diagnosticsReport');
    return report ?? '';
  }

  static Future<void> clearRideAlertDiagnostics() async {
    if (!isAndroid) return;
    await _overlayChannel.invokeMethod<void>('clearDiagnostics');
  }

  static Future<void> playRideAlertTestTone() async {
    if (!isAndroid) return;
    await _overlayChannel.invokeMethod<void>('playTestTone');
  }

  static Future<({String rideId, String action})?> consumeNativeRideAction() async {
    if (kIsWeb) return null;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return null;
    }
    try {
      final raw = await _overlayChannel.invokeMethod<dynamic>('consumeAction');
      if (raw is! Map) return null;
      final rideId = raw['rideId']?.toString().trim() ?? '';
      final action = raw['action']?.toString().trim() ?? '';
      if (rideId.isEmpty || action.isEmpty) return null;
      return (rideId: rideId, action: action);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> androidOverlayPermitted() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _overlayChannel.invokeMethod<bool>('canDrawOverlays') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAndroidOverlaySettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _overlayChannel.invokeMethod<void>('openOverlaySettings');
    } catch (_) {}
  }

  static Future<void> stopAlertSound() async {
    _rideRequestSoundFor = null;
    try {
      await _rideRequestPlayer.stop();
    } catch (_) {}
  }

  /// Distinct ride-request tone. Same ride does not play twice.
  static Future<void> playRideRequestSound(String rideId) async {
    if (rideId.isEmpty || _rideRequestSoundFor == rideId) return;
    _rideRequestSoundFor = rideId;
    try {
      await _rideRequestPlayer.stop();
      await _rideRequestPlayer.play(AssetSource('sounds/ride_request.wav'));
    } catch (_) {}
  }

  static Future<void> _triggerRideAlert({
    required RideAlertType type,
    required String title,
    required String body,
    bool playInAppSound = true,
    bool showLocalNotification = true,
    bool showInAppAlert = true,
    String? rideId,
  }) async {
    if (showInAppAlert) {
      _rideAlertController.add(
        RideAlertEvent(
          type: type,
          title: title,
          body: body,
          rideId: rideId,
        ),
      );
    }

    final androidDriverOffer = type == RideAlertType.driverRideRequest &&
        rideId != null &&
        rideId.isNotEmpty &&
        isAndroid;
    if (androidDriverOffer) {
      await _showAndroidRideOverlay(rideId: rideId, title: title, body: body);
    }

    if (playInAppSound) {
      if (type == RideAlertType.driverRideRequest &&
          rideId != null &&
          rideId.isNotEmpty) {
        await playRideRequestSound(rideId);
      } else {
        await _playAlertSound(type);
      }
    }

    if (!kIsWeb && showLocalNotification && !androidDriverOffer) {
      await _showLocalNotification(
        type: type,
        title: title,
        body: body,
        rideId: rideId,
      );
    }
  }

  static Future<void> _showLocalNotification({
    required RideAlertType type,
    required String title,
    required String body,
    String? rideId,
  }) async {
    final isDriver = type == RideAlertType.driverRideRequest ||
        type == RideAlertType.driverRideReminder;
    final isChat = type == RideAlertType.chatMessage;
    final channelId = isDriver
        ? _driverChannelId
        : isChat
            ? _chatChannelId
            : _customerChannelId;

    if (isDriver && isAndroid) {
      await _localNotifications.cancel(_driverRideNotificationId);
    }
    final notificationId = isDriver
        ? _driverRideNotificationId
        : DateTime.now().millisecondsSinceEpoch.remainder(100000);

    await _localNotifications.show(
      notificationId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          isDriver
              ? 'Driver ride requests'
              : isChat
                  ? 'Ride chat messages'
                  : 'Customer ride updates',
          channelDescription: body,
          importance: Importance.max,
          priority: Priority.max,
          playSound: true,
          sound: type == RideAlertType.driverRideRequest
              ? const RawResourceAndroidNotificationSound('ride_request')
              : null,
          enableVibration: true,
          audioAttributesUsage: AudioAttributesUsage.notification,
          enableLights: true,
          category: type == RideAlertType.driverRideRequest
              ? AndroidNotificationCategory.call
              : isChat
                  ? AndroidNotificationCategory.message
                  : AndroidNotificationCategory.navigation,
          visibility: NotificationVisibility.public,
          fullScreenIntent: false,
          ticker: title,
          ongoing: false,
          autoCancel: true,
          onlyAlertOnce: false,
          channelAction: AndroidNotificationChannelAction.createIfNotExists,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: type == RideAlertType.driverRideRequest
              ? 'ride_request.wav'
              : null,
          categoryIdentifier: type == RideAlertType.driverRideRequest
              ? 'ride_request'
              : null,
        ),
      ),
      payload: rideId == null || rideId.isEmpty
          ? null
          : isDriver
              ? rideId
              : isChat
                  ? 'chat:$rideId'
                  : 'customer:$rideId',
    );
  }

  static Future<void> _clearLegacyAndroidSoundPreferences() async {
    if (!isAndroid) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('driver_ride_alert_sound');
    await prefs.remove('driver_ride_alert_volume');
    await prefs.remove('driver_ride_alert_tone');
    await prefs.remove('driver_ride_alert_vibration');
  }

  static Future<void> _playAlertSound(RideAlertType type) async {
    if (type == RideAlertType.chatMessage) return;
  }
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseConfig.ensureInitialized();

  final type = message.data['type'];
  if (type == 'ride_cancelled' || type == 'ride_cancelled_driver') {
    await NotificationService._ensureLocalNotificationsReady(
      requestPermissions: false,
    );
    await NotificationService._localNotifications.cancel(
      NotificationService._driverRideNotificationId,
    );
    return;
  }
  final isRideAlert = type == 'ride_matched' || type == 'ride_accepted';

  if (type == 'chat_message') {
    final messageId = (message.data['messageId'] as String?)?.trim() ?? '';
    if (messageId.isNotEmpty) {
      NotificationService.claimChatAlertSync(messageId);
    }
  }

  if (!isRideAlert && type != 'chat_message' && message.notification != null) {
    return;
  }
  if (type == 'chat_message' && message.notification != null) return;
  if ((type == 'chat_message' || type == 'ride_matched') &&
      defaultTargetPlatform == TargetPlatform.iOS) {
    return;
  }

  await NotificationService._ensureLocalNotificationsReady(
    requestPermissions: false,
  );
  await NotificationService._createAndroidChannels();

  final hasSystemNotification = message.notification != null;

  if (type == 'chat_message') {
    final messageId = (message.data['messageId'] as String?)?.trim() ?? '';
    if (messageId.isNotEmpty) {
      NotificationService.claimChatAlertSync(messageId);
    }
    if (message.notification != null) return;
    final rideId = (message.data['rideId'] as String?)?.trim() ?? '';
    await NotificationService._triggerRideAlert(
      type: RideAlertType.chatMessage,
      title: message.data['title'] ?? 'رسالة جديدة',
      body: message.data['body'] ?? '',
      playInAppSound: false,
      showInAppAlert: false,
      rideId: rideId.isEmpty ? null : rideId,
    );
    return;
  }

  if (type == 'ride_matched') {
    if (defaultTargetPlatform == TargetPlatform.android) {
      // Native HillaFirebaseMessagingService already posted the one alert.
      return;
    }
    if (NotificationService._rideOfferExpired(message.data['offerExpiresAt'])) {
      return;
    }
    // Android already shows the system notification. iOS needs a local one
    // when this isolate is awake and the system banner does not appear.
    if (message.notification != null &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    final rideId = message.data['rideId'] as String?;
    if (rideId == null || rideId.isEmpty) return;
    if (!await NotificationService.claimBackgroundRideAlert(rideId)) return;
    final copy = await NotificationService._ridePushCopy(
      RideAlertType.driverRideRequest,
    );
    await NotificationService._triggerRideAlert(
      type: RideAlertType.driverRideRequest,
      title: message.data['title'] ?? copy.title,
      body: message.data['body'] ?? copy.body,
      playInAppSound: false,
      showInAppAlert: false,
      showLocalNotification: true,
      rideId: rideId,
    );
    return;
  }

  if (type == 'ride_accepted') {
    // The system notification already sounded. Showing another one here
    // duplicates it. Tapping the system notification opens the active ride.
    if (hasSystemNotification) return;
    final rideId = (message.data['rideId'] as String?)?.trim() ?? '';
    final copy = await NotificationService._ridePushCopy(
      RideAlertType.customerRideAccepted,
    );
    await NotificationService._triggerRideAlert(
      type: RideAlertType.customerRideAccepted,
      title: message.data['title'] ?? copy.title,
      body: message.data['body'] ?? copy.body,
      playInAppSound: false,
      showLocalNotification: true,
      rideId: rideId.isEmpty ? null : rideId,
    );
    return;
  }

  if (type == 'admin_broadcast') {
    await NotificationService._showAnnouncementNotification(
      title: message.notification?.title ??
          message.data['title'] ??
          'Announcement',
      body: message.notification?.body ?? message.data['body'] ?? '',
      announcementId: '${message.data['announcementId'] ?? ''}'.trim(),
      competitionId: '${message.data['competitionId'] ?? ''}'.trim(),
      audience: '${message.data['audience'] ?? ''}'.trim(),
    );
  }
}
