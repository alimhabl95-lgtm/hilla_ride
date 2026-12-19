import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/navigation/app_navigator.dart';
import 'package:hilla_ride/features/shared/screens/announcement_detail_screen.dart';
import 'package:hilla_ride/features/shared/screens/announcements_screen.dart';

/// Opens the notification center from push taps and in-app shortcuts.
class AnnouncementNavigation {
  AnnouncementNavigation._();

  static String audienceForRole(UserRole role) =>
      role == UserRole.driver ? 'drivers' : 'customers';

  static String audienceFromPush(String? raw) {
    final value = raw?.trim().toLowerCase() ?? '';
    if (value == 'driver' || value == 'drivers') return 'drivers';
    if (value == 'customer' || value == 'customers') return 'customers';
    return '';
  }

  static void openInbox(String audience) {
    final nav = appRootNavigatorKey.currentState;
    if (nav == null) return;
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => AnnouncementsScreen(audience: audience),
      ),
    );
  }

  static void openInboxForRole(UserRole role) {
    openInbox(audienceForRole(role));
  }

  static void openDetail({
    required String audience,
    required String announcementId,
    String competitionId = '',
  }) {
    final nav = appRootNavigatorKey.currentState;
    if (nav == null) return;
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => AnnouncementDetailScreen(
          audience: audience,
          announcementId: announcementId,
          competitionId: competitionId,
        ),
      ),
    );
  }

  static void openCompetitionOnly({
    required String audience,
    required String competitionId,
  }) {
    final nav = appRootNavigatorKey.currentState;
    if (nav == null) return;
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => AnnouncementDetailScreen(
          audience: audience,
          announcementId: '',
          competitionId: competitionId,
        ),
      ),
    );
  }

  static void openFromRemoteData(Map<String, dynamic> data) {
    final announcementId = '${data['announcementId'] ?? ''}'.trim();
    final competitionId = '${data['competitionId'] ?? ''}'.trim();
    final audience = audienceFromPush('${data['audience'] ?? ''}');
    if (announcementId.isNotEmpty) {
      openDetail(
        audience: audience.isNotEmpty ? audience : 'customers',
        announcementId: announcementId,
        competitionId: competitionId,
      );
      return;
    }
    if (competitionId.isNotEmpty) {
      openCompetitionOnly(
        audience: audience.isNotEmpty ? audience : 'customers',
        competitionId: competitionId,
      );
      return;
    }
    if (audience.isNotEmpty) {
      openInbox(audience);
    }
  }

  static void openFromLocalPayload(String payload) {
    final trimmed = payload.trim();
    if (!trimmed.startsWith('announcement:')) return;
    final body = trimmed.substring('announcement:'.length);
    final parts = body.split(':');
    final announcementId = parts.isNotEmpty ? parts[0].trim() : '';
    final competitionId = parts.length > 1 ? parts[1].trim() : '';
    var audience = '';
    if (parts.length > 3) {
      audience = audienceFromPush(parts[3]);
    } else if (parts.length > 2) {
      audience = audienceFromPush(parts[2]);
    }

    if (announcementId.isNotEmpty) {
      openDetail(
        audience: audience.isNotEmpty ? audience : 'customers',
        announcementId: announcementId,
        competitionId: competitionId,
      );
      return;
    }
    if (competitionId.isNotEmpty) {
      openCompetitionOnly(
        audience: audience.isNotEmpty ? audience : 'customers',
        competitionId: competitionId,
      );
    }
  }
}