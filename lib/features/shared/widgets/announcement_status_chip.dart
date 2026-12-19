import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

class AnnouncementStatusChip extends StatelessWidget {
  const AnnouncementStatusChip({super.key, required this.announcement});

  final Announcement announcement;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final now = DateTime.now();
    late final String label;
    late final Color color;
    if (announcement.isExpiredAt(now)) {
      label = l10n.announcementExpired;
      color = Colors.grey.shade700;
    } else if (announcement.isUpcomingAt(now)) {
      label = l10n.announcementUpcoming;
      color = Colors.blue.shade700;
    } else {
      label = l10n.announcementActive;
      color = Colors.green.shade700;
    }
    return Chip(
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      label: Text(label),
      backgroundColor: color.withValues(alpha: 0.12),
      labelStyle: TextStyle(
        color: color,
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
      side: BorderSide(color: color.withValues(alpha: 0.35)),
    );
  }
}