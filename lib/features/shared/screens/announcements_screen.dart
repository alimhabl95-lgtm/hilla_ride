import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/announcement_service.dart';
import 'package:hilla_ride/features/shared/screens/announcement_detail_screen.dart';
import 'package:hilla_ride/features/shared/widgets/announcement_status_chip.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

Stream<List<Announcement>> _announcementInboxStream(
  AnnouncementService service,
  String audience,
) {
  switch (audience) {
    case 'drivers':
    case 'driver':
      return service.watchDriverInbox();
    case 'customers':
    case 'customer':
      return service.watchCustomerInbox();
    default:
      return service.watchInbox(audience);
  }
}

class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key, required this.audience});

  final String audience;

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  Set<String> _readIds = const {};
  var _markedVisible = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadReadIds());
  }

  Future<void> _loadReadIds() async {
    final read =
        await context.read<AppState>().announcementService.getReadIds();
    if (mounted) setState(() => _readIds = read);
  }

  Future<void> _markVisibleAnnouncements(List<Announcement> items) async {
    if (_markedVisible || items.isEmpty) return;
    _markedVisible = true;

    final service = context.read<AppState>().announcementService;
    await service.markAllRead(items.map((item) => item.id));
    if (!mounted) return;
    setState(() => _readIds = items.map((item) => item.id).toSet());
  }

  Future<void> _openDetail(Announcement item) async {
    await context.read<AppState>().announcementService.markRead(item.id);
    if (!mounted) return;
    setState(() => _readIds = {..._readIds, item.id});
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AnnouncementDetailScreen(
          audience: widget.audience,
          announcementId: item.id.startsWith('competition_') ? '' : item.id,
          competitionId: item.competitionId.isNotEmpty
              ? item.competitionId
              : (item.id.startsWith('competition_')
                  ? item.id.substring('competition_'.length)
                  : ''),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final service = context.read<AppState>().announcementService;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.notificationsCenterTitle)),
      body: StreamBuilder<List<Announcement>>(
        stream: _announcementInboxStream(service, widget.audience),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  isAr
                      ? 'تعذر تحميل الإعلانات. تحقق من الاتصال ثم أعد المحاولة.'
                      : 'Could not load announcements. Check the connection and try again.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final items = snapshot.data ?? const [];
          if (items.isNotEmpty) {
            unawaited(_markVisibleAnnouncements(items));
          }

          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  l10n.announcementsEmpty,
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              final isUnread = !_readIds.contains(item.id);
              final timeSource = item.createdAt ?? item.startsAt;
              final timeLabel = timeSource == null
                  ? ''
                  : DateFormat.yMMMd(l10n.localeName)
                      .add_jm()
                      .format(timeSource.toLocal());
              final preview = item.localizedBody(isAr);
              final title = item.localizedTitle(isAr);

              return Card(
                color: isUnread
                    ? Theme.of(context)
                        .colorScheme
                        .primaryContainer
                        .withValues(alpha: 0.35)
                    : null,
                child: ListTile(
                  leading: Icon(
                    Icons.notifications_none_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(title),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      AnnouncementStatusChip(announcement: item),
                      if (timeLabel.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          timeLabel,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (preview.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                  isThreeLine: true,
                  onTap: () => _openDetail(item),
                ),
              );
            },
          );
        },
      ),
    );
  }
}