import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/services/announcement_service.dart';
import 'package:hilla_ride/core/services/broadcast_service.dart';
import 'package:hilla_ride/core/services/assistant_service.dart';
import 'package:hilla_ride/core/services/admin_service.dart';
import 'package:hilla_ride/core/services/app_services.dart';
import 'package:hilla_ride/core/services/chat_service.dart';
import 'package:hilla_ride/core/services/commission_service.dart';
import 'package:hilla_ride/core/services/driver_monthly_ride_stats_service.dart';
import 'package:hilla_ride/core/services/geocoding_service.dart';
import 'package:hilla_ride/core/services/monthly_prize_service.dart';
import 'package:hilla_ride/core/services/pricing_service.dart';
import 'package:hilla_ride/core/services/promo_service.dart';
import 'package:hilla_ride/core/services/saved_places_service.dart';
import 'package:hilla_ride/core/services/support_service.dart';
import 'package:hilla_ride/core/services/storage_service.dart';
import 'package:hilla_ride/core/services/session_service.dart';
import 'package:hilla_ride/core/services/admin_audit_service.dart';
import 'package:hilla_ride/core/services/admin_report_service.dart';
import 'package:hilla_ride/core/services/app_config_service.dart';
import 'package:hilla_ride/core/services/business_service.dart';
import 'package:hilla_ride/core/services/complaint_service.dart';
import 'package:hilla_ride/core/services/referral_service.dart';
import 'package:hilla_ride/core/services/reward_service.dart';
import 'package:hilla_ride/core/services/commercial_ads_service.dart';
import 'package:hilla_ride/core/services/places_catalog_sync.dart';
import 'package:hilla_ride/core/services/service_area_service.dart';
import 'package:hilla_ride/core/services/wallet_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppState extends ChangeNotifier {
  AppState({
    AuthService? authService,
    DriverService? driverService,
    RideService? rideService,
    GeocodingService? geocodingService,
    AdminService? adminService,
    PricingService? pricingService,
    ChatService? chatService,
    SupportService? supportService,
    CommissionService? commissionService,
    StorageService? storageService,
    AssistantService? assistantService,
    PromoService? promoService,
    MonthlyPrizeService? monthlyPrizeService,
    SavedPlacesService? savedPlacesService,
    BroadcastService? broadcastService,
    SessionService? sessionService,
    AnnouncementService? announcementService,
    WalletService? walletService,
    ServiceAreaService? serviceAreaService,
    RewardService? rewardService,
    ReferralService? referralService,
    BusinessService? businessService,
    ComplaintService? complaintService,
    AdminAuditService? adminAuditService,
    AdminReportService? adminReportService,
    AppConfigService? appConfigService,
    DriverMonthlyRideStatsService? driverMonthlyRideStatsService,
  })  : sessionService = sessionService ?? SessionService(),
        authService = authService ??
            AuthService(sessionService: sessionService ?? SessionService()),
        savedPlacesService = savedPlacesService ?? SavedPlacesService(),
        broadcastService = broadcastService ?? BroadcastService(),
        announcementService = announcementService ?? AnnouncementService(),
        driverService = driverService ?? DriverService(),
        geocodingService = geocodingService ?? GeocodingService(),
        adminService = adminService ?? AdminService(),
        pricingService = pricingService ?? PricingService(),
        promoService = promoService ?? PromoService(),
        monthlyPrizeService = monthlyPrizeService ?? MonthlyPrizeService(),
        assistantService = assistantService ?? AssistantService(),
        chatService = chatService ?? ChatService(),
        supportService = supportService ?? SupportService(),
        commissionService = commissionService ?? CommissionService(),
        storageService = storageService ?? StorageService(),
        walletService = walletService ?? WalletService(),
        serviceAreaService = serviceAreaService ?? ServiceAreaService(),
        rewardService = rewardService ?? RewardService(),
        referralService = referralService ?? ReferralService(),
        businessService = businessService ?? BusinessService(),
        complaintService = complaintService ?? ComplaintService(),
        adminAuditService = adminAuditService ?? AdminAuditService(),
        adminReportService = adminReportService ?? AdminReportService(),
        appConfigService = appConfigService ?? AppConfigService(),
        driverMonthlyRideStatsService =
            driverMonthlyRideStatsService ?? DriverMonthlyRideStatsService(),
        rideService = rideService ??
            RideService(
              driverService: driverService ?? DriverService(),
              commissionService: commissionService ?? CommissionService(),
              monthlyPrizeService: monthlyPrizeService ?? MonthlyPrizeService(),
            ) {
    this.serviceAreaService.startCatalogSync();
    PlacesCatalogSync.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 1500), () {
          CommercialAdsController.instance.start();
        }),
      );
    });
  }

  final AuthService authService;
  final SessionService sessionService;
  final DriverService driverService;
  final RideService rideService;
  final GeocodingService geocodingService;
  final AdminService adminService;
  final PricingService pricingService;
  final PromoService promoService;
  final MonthlyPrizeService monthlyPrizeService;
  final AssistantService assistantService;
  final ChatService chatService;
  final SupportService supportService;
  final CommissionService commissionService;
  final StorageService storageService;
  final SavedPlacesService savedPlacesService;
  final BroadcastService broadcastService;
  final AnnouncementService announcementService;
  final WalletService walletService;
  final ServiceAreaService serviceAreaService;
  final RewardService rewardService;
  final ReferralService referralService;
  final BusinessService businessService;
  final ComplaintService complaintService;
  final AdminAuditService adminAuditService;
  final AdminReportService adminReportService;
  final AppConfigService appConfigService;
  final DriverMonthlyRideStatsService driverMonthlyRideStatsService;

  factory AppState.create() {
    final sessionService = SessionService();
    final driverService = DriverService();
    final commissionService = CommissionService();
    final promoService = PromoService();
    final monthlyPrizeService = MonthlyPrizeService();
    return AppState(
      sessionService: sessionService,
      authService: AuthService(sessionService: sessionService),
      driverService: driverService,
      commissionService: commissionService,
      promoService: promoService,
      monthlyPrizeService: monthlyPrizeService,
      rideService: RideService(
        driverService: driverService,
        commissionService: commissionService,
        monthlyPrizeService: monthlyPrizeService,
      ),
    );
  }

  @override
  void dispose() {
    driverService.dispose();
    serviceAreaService.dispose();
    super.dispose();
  }
}

class LocaleProvider extends ChangeNotifier {
  Locale? _locale = const Locale('ar');

  static const _prefsKey = 'app_locale_code';

  Locale? get locale => _locale;

  /// Restores the last chosen language (defaults to Arabic).
  Future<void> loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_prefsKey);
      if (code != null && code.isNotEmpty && code != _locale?.languageCode) {
        _locale = Locale(code);
        notifyListeners();
      }
    } catch (_) {}
  }

  void setLocale(Locale locale) {
    _locale = locale;
    notifyListeners();
    unawaited(_persist(locale));
  }

  Future<void> _persist(Locale locale) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, locale.languageCode);
    } catch (_) {}
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return;
      final firestore = FirebaseFirestore.instance;
      final userRef = firestore.collection('users').doc(uid);
      final userSnap = await userRef.get();
      if (!userSnap.exists) return;
      final payload = {
        'appLocale': locale.languageCode,
        'appLocaleUpdatedAt': FieldValue.serverTimestamp(),
      };
      await userRef.set(payload, SetOptions(merge: true));
      if (userSnap.data()?['role'] == 'driver') {
        await firestore.collection('drivers').doc(uid).set(
          payload,
          SetOptions(merge: true),
        );
      }
    } catch (_) {}
  }
}
