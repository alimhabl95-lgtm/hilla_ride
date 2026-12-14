import 'package:cloud_functions/cloud_functions.dart';
import 'package:hilla_ride/core/models/promotional_campaign.dart';
import 'package:hilla_ride/core/services/app_client_version.dart';

class PromotionalFarePreview {
  const PromotionalFarePreview({
    required this.campaignId,
    required this.campaignName,
    required this.originalFareIqd,
    required this.discountIqd,
    required this.customerPaysIqd,
    this.descriptionAr = '',
    this.descriptionEn = '',
    this.remainingRides = 0,
    this.maxDiscountIqd = 0,
  });

  final String campaignId;
  final String campaignName;
  final int originalFareIqd;
  final int discountIqd;
  final int customerPaysIqd;
  final String descriptionAr;
  final String descriptionEn;
  final int remainingRides;
  final int maxDiscountIqd;

  bool get isFree => customerPaysIqd == 0 && discountIqd > 0;

  static PromotionalFarePreview? fromCall(Object? data) {
    if (data is! Map || data['applied'] != true) return null;
    final discount = (data['discountIqd'] as num?)?.toInt() ?? 0;
    final original = (data['originalFareIqd'] as num?)?.toInt() ?? 0;
    final id = data['campaignId'] as String? ?? '';
    if (discount <= 0 || original <= 0 || id.isEmpty) return null;
    return PromotionalFarePreview(
      campaignId: id,
      campaignName: data['campaignName'] as String? ?? '',
      originalFareIqd: original,
      discountIqd: discount,
      customerPaysIqd: (data['customerPaysIqd'] as num?)?.toInt() ??
          (original - discount),
      descriptionAr: data['descriptionAr'] as String? ?? '',
      descriptionEn: data['descriptionEn'] as String? ?? '',
      remainingRides: (data['remainingRides'] as num?)?.toInt() ?? 0,
      maxDiscountIqd: (data['maxDiscountIqd'] as num?)?.toInt() ?? 0,
    );
  }
}

class PromotionalCampaignService {
  PromotionalCampaignService({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  /// A missing function or a disabled campaign returns null. Booking continues
  /// at the normal fare.
  Future<PromotionalFarePreview?> preview({
    required int originalFareIqd,
    required String pickupAreaId,
    required String destinationAreaId,
    required double destinationLat,
    required double destinationLng,
    required bool otherDiscount,
  }) async {
    if (otherDiscount || originalFareIqd <= 0) return null;
    try {
      final version = await appClientVersionPayload();
      final result = await _functions
          .httpsCallable(
            'previewPromotionalCampaign',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 8)),
          )
          .call({
        'originalFareIqd': originalFareIqd,
        'pickupAreaId': pickupAreaId,
        'destinationAreaId': destinationAreaId,
        'destinationLat': destinationLat,
        'destinationLng': destinationLng,
        'otherDiscount': otherDiscount,
        ...version,
      });
      return PromotionalFarePreview.fromCall(result.data);
    } catch (_) {
      return null;
    }
  }
}

String campaignOfferText({
  required String name,
  required int maxDiscountIqd,
  required String areaName,
  required int remainingRides,
  required bool isAr,
}) {
  final discount = maxDiscountIqd.toString();
  if (isAr) {
    return '$name لغاية $discount دينار!\n'
        'استفد من العرض لـ $remainingRides مشوار متبقٍ داخل $areaName.';
  }
  return '$name up to $discount IQD.\n'
      '$remainingRides promotional rides remain in $areaName.';
}
