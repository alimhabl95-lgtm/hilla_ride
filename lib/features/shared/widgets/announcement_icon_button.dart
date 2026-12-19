import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/announcement_service.dart';
import 'package:hilla_ride/features/shared/screens/announcements_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class AnnouncementIconButton extends StatelessWidget {
  const AnnouncementIconButton({
    super.key,
    required this.role,
    this.iconColor,
    this.badgeBackgroundColor,
    this.iconSize = 24,
  });

  final UserRole role;
  final Color? iconColor;
  final Color? badgeBackgroundColor;
  final double iconSize;

  String get _audience =>
      role == UserRole.driver ? 'drivers' : 'customers';

  Stream<List<Announcement>> _inboxStream(AnnouncementService service) {
    return role == UserRole.driver
        ? service.watchDriverInbox()
        : service.watchCustomerInbox();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final service = context.read<AppState>().announcementService;

    return StreamBuilder<List<Announcement>>(
      stream: _inboxStream(service),
      builder: (context, announcementSnapshot) {
        final items = announcementSnapshot.data ?? const [];

        return StreamBuilder<Set<String>>(
          stream: service.watchReadIds(),
          builder: (context, readSnapshot) {
            final readIds = readSnapshot.data ?? const {};
            final unread = service.unreadCount(items, readIds);

            return IconButton(
              tooltip: l10n.notificationsCenterTitle,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        AnnouncementsScreen(audience: _audience),
                  ),
                );
              },
              icon: Badge(
                isLabelVisible: unread > 0,
                backgroundColor: badgeBackgroundColor,
                label: Text(unread > 9 ? '9+' : '$unread'),
                child: Icon(
                  Icons.notifications_none_rounded,
                  color: iconColor,
                  size: iconSize,
                ),
              ),
            );
          },
        );
      },
    );
  }
}