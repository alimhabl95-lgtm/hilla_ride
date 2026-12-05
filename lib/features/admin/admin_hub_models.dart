import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';

/// Top-level sidebar destinations.
enum AdminHubId {
  controlCenter,
  operations,
  people,
  finance,
  business,
  inbox,
  system,
}

extension AdminHubIdX on AdminHubId {
  String title(bool isAr) {
    switch (this) {
      case AdminHubId.controlCenter:
        return isAr ? 'مركز التحكم' : 'Control center';
      case AdminHubId.operations:
        return isAr ? 'التشغيل' : 'Operations';
      case AdminHubId.people:
        return isAr ? 'السائقون والزبائن' : 'Drivers & customers';
      case AdminHubId.finance:
        return isAr ? 'المال والعروض' : 'Money & offers';
      case AdminHubId.business:
        return isAr ? 'الأعمال' : 'Business';
      case AdminHubId.inbox:
        return isAr ? 'الرسائل والدعم' : 'Messages & support';
      case AdminHubId.system:
        return isAr ? 'النظام' : 'System';
    }
  }

  /// Collapsed sidebar initial.
  String shortLabel(bool isAr) {
    switch (this) {
      case AdminHubId.controlCenter:
        return isAr ? 'ر' : 'H';
      case AdminHubId.operations:
        return isAr ? 'ت' : 'O';
      case AdminHubId.people:
        return isAr ? 'ن' : 'P';
      case AdminHubId.finance:
        return isAr ? 'م' : r'$';
      case AdminHubId.business:
        return isAr ? 'أ' : 'B';
      case AdminHubId.inbox:
        return isAr ? 'د' : 'I';
      case AdminHubId.system:
        return isAr ? 'س' : 'S';
    }
  }
}

typedef AdminNavigate = void Function(
  AdminHubId hub, {
  String? permission,
  String? pageId,
});

typedef AdminHubPageBuilder = Widget Function(
  AppUser adminUser,
  AdminNavigate onNavigate,
);

class AdminHubPage {
  const AdminHubPage({
    required this.permission,
    required this.label,
    required this.build,
    this.pageId,
    this.canOpen,
    this.groupLabel,
  });

  final String permission;
  /// Stable id when several pages share the same permission.
  final String? pageId;
  final String label;
  /// Optional sub-nav section header (e.g. instant ads vs wallet).
  final String? groupLabel;
  final AdminHubPageBuilder build;
  final bool Function(AppUser user)? canOpen;

  String get id => pageId ?? permission;

  bool visibleFor(AppUser user) =>
      canOpen?.call(user) ?? user.hasAdminPermission(permission);
}

class AdminHubSection {
  const AdminHubSection({
    required this.id,
    required this.pages,
  });

  final AdminHubId id;
  final List<AdminHubPage> pages;

  List<AdminHubPage> visiblePages(AppUser user) =>
      pages.where((p) => p.visibleFor(user)).toList();
}