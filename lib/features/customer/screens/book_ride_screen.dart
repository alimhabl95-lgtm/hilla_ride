import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/fare_escalation_config.dart';
import 'package:hilla_ride/core/models/pricing_config.dart';
import 'package:hilla_ride/core/models/promo_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/promotional_campaign_service.dart';
import 'package:hilla_ride/core/services/referral_service.dart';
import 'package:hilla_ride/core/utils/ride_location_utils.dart';
import 'package:hilla_ride/core/utils/trip_distance_label.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/core/widgets/system_navigation_padding.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

class BookRideScreen extends StatefulWidget {
  const BookRideScreen({
    super.key,
    required this.user,
    required this.pickup,
    required this.destination,
    required this.districtId,
    required this.subDistrictId,
  });

  final AppUser user;
  final PlaceResult pickup;
  final PlaceResult destination;
  final String districtId;
  final String subDistrictId;

  @override
  State<BookRideScreen> createState() => _BookRideScreenState();
}

class _BookRideScreenState extends State<BookRideScreen> {
  var _isBooking = false;
  var _isLoadingQuote = true;
  RideQuote? _quote;

  TripDistanceLabel _shownTrip(AppLocalizations l10n, RideQuote quote) {
    final arabic = l10n.localeName.startsWith('ar');
    final road = !quote.isEstimatedDistance && quote.distanceKm >= 0.05;
    return TripDistanceLabel.between(
          fromLat: widget.pickup.latitude,
          fromLng: widget.pickup.longitude,
          toLat: widget.destination.latitude,
          toLng: widget.destination.longitude,
          arabic: arabic,
          roadKm: road ? quote.distanceKm : null,
          roadMinutes: road ? quote.durationMinutes : null,
        ) ??
        TripDistanceLabel(
          distanceText: arabic ? '—' : '—',
          durationMinutes: 1,
          approximate: true,
          distanceKm: 0,
        );
  }

  String _distanceText(AppLocalizations l10n, RideQuote quote) {
    final shown = _shownTrip(l10n, quote);
    if (shown.distanceKm < 0.015) return '—';
    if (!shown.approximate) return shown.distanceText;
    return '${l10n.approximateDistance}: ${shown.distanceText}';
  }

  PromoApplication? _promoApplication;
  PromotionalFarePreview? _campaign;
  ReferralRideQuote? _referralQuote;
  String? _referralRequestId;
  var _referralNeedsRefresh = false;
  String? _quoteError;
  double _maxDistanceKm = PricingConfig.defaultMaxDistanceKm;
  FareEscalationConfig _escalation = FareEscalationConfig.disabled;
  var _approveEscalation = false;

  bool _escalationApplies(RideQuote quote) {
    final loyalty = _promoApplication?.promoCode == 'LOYALTY' ||
        widget.user.hasLoyaltyFreeRide;
    return _escalation.offersFor(
      distanceKm: quote.distanceKm,
      subDistrictId: widget.subDistrictId,
      loyaltyOrReferral: loyalty || _referralQuote != null || _campaign != null,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadQuote());
  }

  Future<void> _loadQuote() async {
    if (!mounted || _isBooking) return;
    final l10n = AppLocalizations.of(context)!;
    final app = context.read<AppState>();
    final pricing = app.pricingService;
    final pickup = LatLng(widget.pickup.latitude, widget.pickup.longitude);
    final destination = LatLng(
      widget.destination.latitude,
      widget.destination.longitude,
    );

    setState(() {
      _quoteError = null;
      _quote = null;
      _promoApplication = null;
      _campaign = null;
      _referralQuote = null;
      _referralRequestId = null;
      _referralNeedsRefresh = false;
      _isLoadingQuote = true;
    });

    try {
      final pricingConfig = await pricing
          .getConfig(
            districtId: widget.districtId,
            subDistrictId: widget.subDistrictId,
          )
          .timeout(const Duration(seconds: 10));
      final quote = await pricing
          .quoteRide(
            pickup: pickup,
            destination: destination,
            districtId: widget.districtId,
            subDistrictId: widget.subDistrictId,
            config: pricingConfig,
          )
          .timeout(const Duration(seconds: 12));

      if (!mounted) return;

      if (quote.isEstimatedDistance) {
        setState(() {
          _quote = null;
          _quoteError = l10n.localeName.startsWith('ar')
              ? 'تعذر حساب مسافة الطريق. تحقق من الإنترنت وحاول مرة أخرى.'
              : 'Could not calculate the road route. Check your connection and retry.';
          _isLoadingQuote = false;
        });
        return;
      }

      PromoApplication? promo;
      if (widget.user.hasLoyaltyFreeRide &&
          quote.fareIqd != null &&
          quote.fareIqd! > 0) {
        promo = PromoApplication(
          baseFareIqd: quote.fareIqd!,
          discountIqd: quote.fareIqd!,
          finalFareIqd: 0,
          promoCode: 'LOYALTY',
        );
      } else if (widget.user.hasActivePromo &&
          quote.fareIqd != null &&
          quote.fareIqd! > 0) {
        try {
          final promoService = app.promoService;
          final promoConfig = await promoService
              .getPromoCode(widget.user.promoCode)
              .timeout(const Duration(seconds: 5));
          promo = promoService.applyPromo(
            user: widget.user,
            config: promoConfig,
            baseFareIqd: quote.fareIqd!,
            districtId: widget.districtId,
            promoKind: 'ride',
            customerCompletedRides: widget.user.completedRidesCount,
          );
        } catch (_) {
          promo = null;
        }
      }

      if (!mounted) return;
      final referral =
          promo?.hasDiscount == true ||
              (widget.user.hasActivePromo && promo == null)
          ? null
          : await _quoteReferral(app.referralService, quote);
      if (!mounted) return;
      var escalation = FareEscalationConfig.disabled;
      try {
        final doc = await FirebaseFirestore.instance
            .collection('config')
            .doc('pricing')
            .get();
        final raw = doc.data()?['fareEscalation'];
        escalation = FareEscalationConfig.fromMap(
          raw is Map ? Map<String, dynamic>.from(raw) : null,
        );
      } catch (_) {}

      if (!mounted) return;
      PromotionalFarePreview? campaign;
      if (promo?.hasDiscount != true && referral == null && quote.fareIqd != null) {
        campaign = await PromotionalCampaignService().preview(
          originalFareIqd: quote.fareIqd!,
          pickupAreaId: widget.subDistrictId,
          destinationAreaId: widget.subDistrictId,
          destinationLat: widget.destination.latitude,
          destinationLng: widget.destination.longitude,
          otherDiscount: false,
        );
      }
      if (!mounted) return;
      final loyalty = promo?.promoCode == 'LOYALTY' ||
          widget.user.hasLoyaltyFreeRide;
      final canEscalate = escalation.offersFor(
        distanceKm: quote.distanceKm,
        subDistrictId: widget.subDistrictId,
        loyaltyOrReferral: loyalty || referral != null,
      );

      setState(() {
        _quote = quote;
        _promoApplication = promo;
        _campaign = campaign;
        _referralQuote = referral;
        _maxDistanceKm = pricingConfig.maxDistanceKm;
        _escalation = escalation;
        if (!canEscalate) _approveEscalation = false;
      });
    } catch (error) {
      if (!mounted) return;
      if (_quote?.fareIqd == null) {
        setState(() {
          _quoteError = error.toString();
        });
      } else if (!widget.user.hasLoyaltyFreeRide &&
          !widget.user.hasActivePromo) {
        final referral = await _quoteReferral(app.referralService, _quote!);
        if (mounted) setState(() => _referralQuote = referral);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingQuote = false);
      }
    }
  }

  Future<ReferralRideQuote?> _quoteReferral(
    ReferralService service,
    RideQuote quote,
  ) async {
    if (!quote.canBook || quote.fareIqd == null) return null;
    try {
      return await service.quoteDiscount(
        originalFareIqd: quote.fareIqd!,
        districtId: widget.districtId,
        subDistrictId: widget.subDistrictId,
      );
    } catch (_) {
      // Older backends and temporary referral failures must not break booking.
      return null;
    }
  }

  Future<void> _book() async {
    final l10n = AppLocalizations.of(context)!;
    final quote = _quote;

    if (_isBooking ||
        _isLoadingQuote ||
        _referralNeedsRefresh ||
        quote == null ||
        !quote.canBook ||
        quote.fareIqd == null) {
      return;
    }

    final promo = _promoApplication;
    final referral = _referralQuote;
    final campaign = _campaign;
    if (referral != null) _referralRequestId ??= const Uuid().v4();
    final baseFare = quote.fareIqd!;
    final isLoyalty = promo?.promoCode == 'LOYALTY';
    final finalFare =
        referral?.finalFareIqd ??
        campaign?.customerPaysIqd ??
        (promo?.hasDiscount == true ? promo!.finalFareIqd : baseFare);

    setState(() => _isBooking = true);
    HapticFeedback.lightImpact();

    try {
      await context.read<AppState>().rideService.bookRide(
        customerId: widget.user.uid,

        pickupLabel: widget.pickup.label,

        destinationLabel: widget.destination.label,

        pickup: LatLng(widget.pickup.latitude, widget.pickup.longitude),

        destination: LatLng(
          widget.destination.latitude,

          widget.destination.longitude,
        ),

        districtId: widget.districtId,

        subDistrictId: widget.subDistrictId,

        fareAmountIqd: finalFare,

        distanceKm: quote.distanceKm,

        originalFareIqd: campaign != null || promo?.hasDiscount == true
            ? baseFare
            : 0,

        promoDiscountIqd: promo?.discountIqd ?? 0,
        campaignId: campaign?.campaignId ?? '',
        campaignDiscountIqd: campaign?.discountIqd ?? 0,

        promoCode: promo?.promoCode ?? '',

        loyaltyFreeRide: isLoyalty,
        referral: referral,
        referralRequestId: _referralRequestId,
        fareEscalationConsent:
            _approveEscalation && _escalationApplies(quote),
        fareEscalationMaxIqd: _escalation.maxAdditionalIqd,
      );

      if (!mounted) return;

      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      if (!mounted) return;
      final isAr = l10n.localeName.startsWith('ar');
      if (campaign != null &&
          error is StateError &&
          error.message == 'campaign_unavailable') {
        final accept = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(isAr ? 'العرض لم يعد متاحاً' : 'The offer is no longer available'),
            content: Text(
              isAr
                  ? 'أجرة المشوار بدون العرض: ${context.read<AppState>().pricingService.formatIqd(baseFare, locale: l10n.localeName)}\nهل تؤكد الحجز بهذا المبلغ؟'
                  : 'The ride fare without the offer is ${context.read<AppState>().pricingService.formatIqd(baseFare, locale: l10n.localeName)}. Confirm this fare?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(isAr ? 'إلغاء' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(isAr ? 'تأكيد الأجرة' : 'Confirm fare'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        setState(() {
          _campaign = null;
          _isBooking = false;
        });
        if (accept == true) {
          await _book();
        }
        return;
      }
      final referralChanged =
          referral != null &&
          error is StateError &&
          const {
            'referral_disabled',
            'referral_reward_unavailable',
            'referral_budget_exhausted',
            'referral_quote_changed',
            'referral_cannot_stack',
            'invalid_fare',
          }.contains(error.message);
      if (referralChanged) setState(() => _referralNeedsRefresh = true);
      final message = referralChanged
          ? (isAr
                ? 'تغير خصم الإحالة. تحقق من السعر قبل إعادة الحجز.'
                : 'Your referral discount changed. Check the fare before booking again.')
          : error is StateError
          ? switch (error.message) {
              'pickup_destination_same' => l10n.pickupDestinationMustDiffer,
              'active_ride_exists' => l10n.activeRideExists,
              'area_inactive' =>
                isAr
                    ? 'هذه المنطقة غير متاحة حالياً للطلبات الجديدة'
                    : 'This service area is not accepting new requests',
              'area_closed' =>
                isAr
                    ? 'المنطقة خارج ساعات العمل الآن'
                    : 'This area is outside operating hours',
              'outside_area' => l10n.searchOutsideRegion,
              'invalid_distance' =>
                isAr
                    ? 'مسافة الطريق غير صالحة لهذا المشوار. أعد اختيار الموقعين.'
                    : 'The road distance is not valid for this trip. Pick the locations again.',
              'out_of_service' => l10n.maxDistanceLimit(
                _maxDistanceKm.toStringAsFixed(2),
              ),
              'location_required' || 'location_stale' =>
                isAr
                    ? 'يلزم تحديد موقعك الحالي قبل إكمال الحجز'
                    : 'Your current location is required before booking',
              'location_inaccurate' =>
                isAr
                    ? 'الموقع غير دقيق بما يكفي. انتقل إلى مكان مفتوح ثم أعد المحاولة'
                    : 'Your location is not accurate enough. Move to an open area and try again',
              'area_mismatch' =>
                isAr
                    ? 'موقعك الحالي خارج المنطقة التي اخترتها'
                    : 'Your current location is outside the selected area',
              'duplicate_request' =>
                isAr
                    ? 'يرجى الانتظار قليلاً ثم المحاولة مرة أخرى'
                    : 'Please wait a moment, then try again',
              'request_timeout' =>
                isAr
                    ? 'انتهت مهلة الاتصال. تحقق من الإنترنت ثم أعد المحاولة'
                    : 'The connection timed out. Check your internet and try again',
              'update_required' =>
                isAr
                    ? 'يلزم تحديث التطبيق قبل إنشاء مشوار جديد'
                    : 'Update the app before requesting a new ride',
              'fare_escalation_changed' =>
                isAr
                    ? 'تغير حد زيادة الأجرة. راجع السعر ثم أعد الحجز'
                    : 'The fare-increase limit changed. Review the fare and book again',
              _ => l10n.bookRideFailed,
            }
          : l10n.bookRideFailed;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _isBooking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final pricing = context.read<AppState>().pricingService;
    final quote = _quote;
    final canBook = quote?.canBook ?? false;
    final promo = _promoApplication;
    final referral = _referralQuote;
    final displayFare =
        referral?.finalFareIqd ??
        _campaign?.customerPaysIqd ??
        (promo?.hasDiscount == true ? promo!.finalFareIqd : quote?.fareIqd);
    final isAr = l10n.localeName.startsWith('ar');

    return Scaffold(
      backgroundColor: AppBrandAssets.brandSurface,
      appBar: AppBar(title: Text(l10n.bookRideTitle)),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppCard(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        children: [
                          _RouteRow(
                            icon: Icons.trip_origin,
                            iconColor: AppBrandAssets.brandGold,
                            label: l10n.pickup,
                            value: widget.pickup.label,
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 11),
                            child: Container(
                              width: 2,
                              height: 20,
                              color: AppBrandAssets.brandBorder,
                            ),
                          ),
                          _RouteRow(
                            icon: Icons.location_on,
                            iconColor: AppBrandAssets.brandTeal,
                            label: l10n.destination,
                            value: widget.destination.label,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (_isLoadingQuote)
                      AppLoadingState(label: l10n.calculatingFare)
                    else if (_quoteError != null)
                      AppCard(
                        child: Column(
                          children: [
                            Text(
                              l10n.fareCalculationFailed,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(color: AppBrandAssets.brandDanger),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppSecondaryButton(
                              label: l10n.retry,
                              onPressed: _loadQuote,
                            ),
                          ],
                        ),
                      )
                    else if (quote != null &&
                        quote.outOfService &&
                        !RideLocationRules.areDistinct(
                          LatLng(
                            widget.pickup.latitude,
                            widget.pickup.longitude,
                          ),
                          LatLng(
                            widget.destination.latitude,
                            widget.destination.longitude,
                          ),
                        ))
                      _ErrorState(
                        icon: Icons.swap_horiz,
                        message: l10n.pickupDestinationMustDiffer,
                      )
                    else if (quote != null &&
                        quote.block == RideQuoteBlock.outsideArea)
                      _ErrorState(
                        icon: Icons.location_off_outlined,
                        message: l10n.searchOutsideRegion,
                        details: [_distanceText(l10n, quote)],
                      )
                    else if (quote != null &&
                        quote.block == RideQuoteBlock.areaUnavailable)
                      _ErrorState(
                        icon: Icons.block,
                        message: l10n.localeName.startsWith('ar')
                            ? 'هذه المنطقة غير متاحة حالياً للطلبات الجديدة'
                            : 'This service area is not accepting new requests',
                        details: [_distanceText(l10n, quote)],
                      )
                    else if (quote != null &&
                        quote.block == RideQuoteBlock.distanceLimit)
                      _ErrorState(
                        icon: Icons.straighten,
                        message: l10n.maxDistanceLimit(
                          _maxDistanceKm.toStringAsFixed(2),
                        ),
                        details: [_distanceText(l10n, quote)],
                      )
                    else if (quote != null && quote.outOfService)
                      _ErrorState(
                        icon: Icons.block,
                        message: l10n.outOfServiceZone,
                        details: [_distanceText(l10n, quote)],
                      )
                    else if (quote != null && quote.fareIqd != null) ...[
                      AppCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xl,
                          vertical: AppSpacing.xxl,
                        ),
                        child: Column(
                          children: [
                            Text(
                              l10n.bookRideTitle,
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(color: AppBrandAssets.brandMuted),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            if (promo?.promoCode == 'LOYALTY') ...[
                              Text(
                                l10n.localeName.startsWith('ar')
                                    ? 'رحلتك الحالية مجانية'
                                    : 'Your current ride is free',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: AppBrandAssets.brandGold,
                                    ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ] else if (_campaign != null) ...[
                              Text(
                                isAr
                                    ? 'أجرة المشوار: ${pricing.formatIqd(quote.fareIqd!, locale: l10n.localeName)}'
                                    : 'Ride fare: ${pricing.formatIqd(quote.fareIqd!, locale: l10n.localeName)}',
                                textAlign: TextAlign.center,
                              ),
                              Text(
                                isAr
                                    ? 'خصم العرض: ${pricing.formatIqd(_campaign!.discountIqd, locale: l10n.localeName)}'
                                    : 'Offer discount: ${pricing.formatIqd(_campaign!.discountIqd, locale: l10n.localeName)}',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                _campaign!.isFree
                                    ? (isAr ? 'مشوارك مجاني' : 'Your ride is free')
                                    : (isAr
                                        ? 'المبلغ المطلوب منك: ${pricing.formatIqd(_campaign!.customerPaysIqd, locale: l10n.localeName)}'
                                        : 'Amount due: ${pricing.formatIqd(_campaign!.customerPaysIqd, locale: l10n.localeName)}'),
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ] else if (referral != null) ...[
                              Text(
                                '${isAr ? 'الأجرة الأصلية' : 'Original fare'}: ${pricing.formatIqd(referral.originalFareIqd, locale: l10n.localeName)}',
                                textAlign: TextAlign.center,
                              ),
                              Text(
                                '${isAr ? 'خصم الإحالة' : 'Referral discount'}: ${pricing.formatIqd(referral.discountIqd, locale: l10n.localeName)}',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(isAr ? 'المبلغ المستحق' : 'Amount payable'),
                            ] else if (promo?.hasDiscount == true) ...[
                              Text(
                                pricing.formatIqd(
                                  quote.fareIqd!,
                                  locale: l10n.localeName,
                                ),
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      decoration: TextDecoration.lineThrough,
                                      color: AppBrandAssets.brandMuted,
                                    ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                l10n.promoDiscountApplied(
                                  promo!.promoCode,
                                  pricing.formatIqd(
                                    promo.discountIqd,
                                    locale: l10n.localeName,
                                  ),
                                ),
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(color: AppBrandAssets.brandGold),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                            Text(
                              pricing.formatIqd(
                                displayFare!,
                                locale: l10n.localeName,
                              ),
                              style: Theme.of(context).textTheme.displaySmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppBrandAssets.brandTealDark,
                                    letterSpacing: -0.5,
                                  ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                      if (_escalationApplies(quote)) ...[
                        const SizedBox(height: AppSpacing.md),
                        AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                isAr
                                    ? 'في حال عدم قبول مشوارك، يمكن زيادة الأجرة تدريجياً بحد أقصى ${_escalation.maximumFareIncreaseIqd} دينار للحصول على كابتن.'
                                    : 'If your ride is not accepted, the fare can rise gradually by up to ${_escalation.maximumFareIncreaseIqd} IQD to find a driver.',
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                isAr
                                    ? 'الأجرة الأصلية ${pricing.formatIqd(displayFare, locale: l10n.localeName)} • الحد الأقصى ${pricing.formatIqd(displayFare + _escalation.maximumFareIncreaseIqd, locale: l10n.localeName)}'
                                    : 'Original fare ${pricing.formatIqd(displayFare, locale: l10n.localeName)} • Maximum ${pricing.formatIqd(displayFare + _escalation.maximumFareIncreaseIqd, locale: l10n.localeName)}',
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _approveEscalation,
                                title: Text(
                                  isAr
                                      ? 'الموافقة على الزيادة التلقائية'
                                      : 'Approve automatic fare increase',
                                ),
                                subtitle: Text(
                                  isAr
                                      ? 'بدون الموافقة يستمر البحث بالأجرة الأصلية'
                                      : 'Without approval, the search stays at the original fare',
                                ),
                                onChanged: (value) =>
                                    setState(() => _approveEscalation = value),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Expanded(
                            child: AppStatCard(
                              label: l10n.minutes,
                              value:
                                  '~${_shownTrip(l10n, quote).durationMinutes}',
                              icon: Icons.access_time,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: AppStatCard(
                              label: 'km',
                              value: _shownTrip(l10n, quote).distanceText,
                              icon: Icons.route,
                              accent: AppBrandAssets.brandGold,
                            ),
                          ),
                        ],
                      ),
                      if (_shownTrip(l10n, quote).approximate)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: Text(
                            l10n.estimatedDistanceNote,
                            style: Theme.of(context).textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    AppBanner(
                      message: l10n.paymentMethodCash,
                      icon: Icons.payments_outlined,
                      tone: AppBannerTone.info,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg + SystemNavigationPadding.inset(context),
              ),
              child: AppPrimaryButton(
                label: _referralNeedsRefresh
                    ? (isAr ? 'تحديث الأجرة' : 'Refresh fare')
                    : l10n.bookNowButton,
                icon: Icons.local_taxi,
                isLoading: _isBooking,
                onPressed: _isBooking || _isLoadingQuote || !canBook
                    ? null
                    : _referralNeedsRefresh
                    ? _loadQuote
                    : _book,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: iconColor, size: 22),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppBrandAssets.brandMuted,
                ),
              ),
              Text(
                value,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppBrandAssets.brandNavy,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.icon,
    required this.message,
    this.details = const [],
  });

  final IconData icon;
  final String message;
  final List<String> details;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        children: [
          Icon(icon, size: 48, color: AppBrandAssets.brandDanger),
          const SizedBox(height: AppSpacing.md),
          Text(
            message,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: AppBrandAssets.brandDanger,
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.center,
          ),
          for (final detail in details) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(detail, textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}
