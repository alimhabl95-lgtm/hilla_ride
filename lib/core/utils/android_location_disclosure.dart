import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hilla_ride/core/navigation/app_navigator.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';

/// Google Play–compliant prominent disclosure before Android location permission.
class AndroidLocationDisclosure {
  AndroidLocationDisclosure._();

  static bool get applies =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Call before the system location permission sheet when background access may be requested.
  static Future<bool> needsPrompt() async {
    if (!applies) return false;
    final permission = await Geolocator.checkPermission();
    return permission != LocationPermission.always;
  }

  static var _acceptedForPermissionRequest = false;

  /// Returns `true` if the driver accepted and permission may be requested.
  static Future<bool> ensureUserConsent() async {
    if (!await needsPrompt()) return true;
    if (_acceptedForPermissionRequest) return true;
    final context = appRootNavigatorKey.currentContext;
    if (context == null || !context.mounted) return false;
    final accepted = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => const _AndroidLocationDisclosureDialog(),
        ) ??
        false;
    if (accepted) _acceptedForPermissionRequest = true;
    return accepted;
  }

  static void clearPendingConsent() {
    _acceptedForPermissionRequest = false;
  }
}

class _AndroidLocationDisclosureDialog extends StatelessWidget {
  const _AndroidLocationDisclosureDialog();

  bool _isArabic(BuildContext context) =>
      Localizations.localeOf(context).languageCode.startsWith('ar');

  @override
  Widget build(BuildContext context) {
    final isAr = _isArabic(context);
    final title = isAr
        ? 'إذن الموقع لسائقي هلو تكتك'
        : 'Location access for Hello TukTuk drivers';
    final bodyAr =
        'يستخدم هلو تكتك موقعك أثناء فتح التطبيق وفي الخلفية للأغراض التالية:\n\n'
        '• مشاركة موقع التوك توك مع الزبون أثناء المشوار النشط حتى يتابع وصولك.\n'
        '• الاستمرار بتحديث الموقع عند تصغير التطبيق أو قفل الشاشة أو استخدام تطبيق ملاحة (مثل Waze أو خرائط Google).\n'
        '• عرضك كسائق متاح في منطقة عملك وتلقي طلبات المشاوير.\n\n'
        'لن نطلب الموقع إلا عندما تبدأ العمل أو يكون لديك مشوار نشط. '
        'إشعارات طلبات المشاوير تصلك خارج التطبيق، لكن قبول المشوار يتم من داخل التطبيق فقط.\n\n'
        'يمكنك إلغاء الإذن لاحقاً من إعدادات الهاتف.';
    final bodyEn =
        'Hello TukTuk uses your location while you use the app and in the background to:\n\n'
        '• Share your tuk-tuk position with the passenger during an active ride so they can track your arrival.\n'
        '• Keep updating your location when you minimize the app, lock the screen, or use a navigation app (such as Waze or Google Maps).\n'
        '• Show you as an available driver in your work area and receive ride requests.\n\n'
        'We only access location when you go online or have an active trip. '
        'Ride request notifications can reach you outside the app, but accepting a ride always happens inside Hello TukTuk.\n\n'
        'You can change or revoke this permission later in your phone settings.';
    final continueLabel = isAr ? 'متابعة' : 'Continue';
    final cancelLabel = isAr ? 'إلغاء' : 'Cancel';

    return AlertDialog(
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: CustomerPalette.navy,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isAr ? bodyAr : bodyEn,
              style: const TextStyle(height: 1.45, color: CustomerPalette.textSecondary),
            ),
            if (!isAr) ...[
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Text(
                bodyAr,
                textDirection: TextDirection.rtl,
                style: const TextStyle(height: 1.45, color: CustomerPalette.textSecondary),
              ),
            ] else ...[
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Text(
                bodyEn,
                style: const TextStyle(height: 1.45, color: CustomerPalette.textSecondary),
              ),
            ],
          ],
        ),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: CustomerPalette.orange,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(continueLabel),
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(cancelLabel),
          ),
        ),
      ],
    );
  }
}