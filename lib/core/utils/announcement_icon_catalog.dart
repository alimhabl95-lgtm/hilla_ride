import 'package:flutter/material.dart';
import 'package:hilla_ride/core/utils/announcement_icon.dart';

/// Curated icons for home announcements (driver + customer admin editors).
class AnnouncementIconCatalog {
  AnnouncementIconCatalog._();

  static const defaultKey = 'local_offer';

  static const keys = <String>[
    'local_offer',
    'emoji_events',
    'campaign',
    'directions_car',
    'account_balance_wallet',
    'celebration',
    'info',
    'warning',
  ];

  static String normalize(String? key) {
    final k = (key ?? '').trim();
    if (k.isEmpty || !keys.contains(k)) return defaultKey;
    return k;
  }

  static IconData iconFor(String? key) => announcementIconData(normalize(key));

  static String label(String key, {required bool isAr}) {
    switch (normalize(key)) {
      case 'emoji_events':
        return isAr ? 'مكافأة' : 'Reward';
      case 'campaign':
        return isAr ? 'إعلان' : 'Notice';
      case 'directions_car':
        return isAr ? 'مشاوير' : 'Rides';
      case 'account_balance_wallet':
        return isAr ? 'محفظة' : 'Wallet';
      case 'celebration':
        return isAr ? 'احتفال' : 'Celebration';
      case 'info':
        return isAr ? 'معلومة' : 'Info';
      case 'warning':
        return isAr ? 'تنبيه' : 'Alert';
      case 'local_offer':
      default:
        return isAr ? 'عرض' : 'Offer';
    }
  }

  static List<(String key, IconData icon)> options() => [
        for (final k in keys) (k, iconFor(k)),
      ];
}