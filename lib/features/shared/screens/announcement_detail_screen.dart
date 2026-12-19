import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/competition_public.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class AnnouncementDetailScreen extends StatefulWidget {
  const AnnouncementDetailScreen({
    super.key,
    required this.audience,
    required this.announcementId,
    this.competitionId = '',
  });

  final String audience;
  final String announcementId;
  final String competitionId;

  @override
  State<AnnouncementDetailScreen> createState() =>
      _AnnouncementDetailScreenState();
}

class _AnnouncementDetailScreenState extends State<AnnouncementDetailScreen> {
  Announcement? _announcement;
  CompetitionPublic? _competition;
  var _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final service = context.read<AppState>().announcementService;
    try {
      final announcement = widget.announcementId.isEmpty
          ? null
          : await service.fetchAnnouncement(widget.announcementId);
      final competitionId = _resolvedCompetitionId(announcement);
      final competition = competitionId.isEmpty
          ? null
          : await service.fetchCompetitionPublic(competitionId);
      if (announcement != null) {
        await service.markRead(announcement.id);
      } else if (competitionId.isNotEmpty) {
        await service.markRead('competition_$competitionId');
      }
      if (!mounted) return;
      setState(() {
        _announcement = announcement;
        _competition = competition;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  String _resolvedCompetitionId(Announcement? announcement) {
    final fromWidget = widget.competitionId.trim();
    if (fromWidget.isNotEmpty) return fromWidget;
    return announcement?.competitionId.trim() ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(title: Text(l10n.notificationsCenterTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(l10n.announcementLoadError))
              : _buildContent(context, isAr, now, l10n),
    );
  }

  Widget _buildContent(
    BuildContext context,
    bool isAr,
    DateTime now,
    AppLocalizations l10n,
  ) {
    final competition = _competition;
    if (competition != null) {
      return _competitionBody(context, competition, isAr, now, l10n);
    }
    final announcement = _announcement;
    if (announcement == null) {
      return Center(child: Text(l10n.announcementLoadError));
    }
    return _announcementBody(context, announcement, isAr, now, l10n);
  }

  Widget _competitionBody(
    BuildContext context,
    CompetitionPublic competition,
    bool isAr,
    DateTime now,
    AppLocalizations l10n,
  ) {
    final title = competition.localizedTitle(isAr);
    final description = competition.localizedBody(isAr);
    final rules = _competitionRules(competition, isAr);
    final prizes = _formatPrizes(competition.prizeAmountsIqd, isAr);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _statusChip(context, _competitionStatus(competition, now, l10n)),
        const SizedBox(height: 12),
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            l10n.announcementDetailDescription,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Text(description),
        ],
        const SizedBox(height: 16),
        Text(
          l10n.announcementDetailDates,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        Text(_dateLine(l10n, competition.startsAt, competition.endsAt)),
        if (prizes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            l10n.announcementDetailPrizes,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Text(prizes),
        ],
        if (rules.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            l10n.announcementDetailTerms,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Text(rules),
        ],
      ],
    );
  }

  Widget _announcementBody(
    BuildContext context,
    Announcement announcement,
    bool isAr,
    DateTime now,
    AppLocalizations l10n,
  ) {
    final title = announcement.localizedTitle(isAr);
    final body = announcement.localizedBody(isAr);
    final reward = announcement.localizedReward(isAr);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _statusChip(context, _announcementStatus(announcement, now, l10n)),
        const SizedBox(height: 12),
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        if (body.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            l10n.announcementDetailDescription,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Text(body),
        ],
        if (announcement.startsAt != null || announcement.expiresAt != null) ...[
          const SizedBox(height: 16),
          Text(
            l10n.announcementDetailDates,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Text(_dateLine(l10n, announcement.startsAt, announcement.expiresAt)),
        ],
        if (reward.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            l10n.announcementDetailPrizes,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Text(reward),
        ],
      ],
    );
  }

  String _competitionRules(CompetitionPublic competition, bool isAr) {
    final custom = competition.localizedRules(isAr);
    if (custom.isNotEmpty) return custom;
    final minRides = competition.minCompletedPaidRides;
    final winners = competition.winnerCount;
    if (isAr) {
      return 'تنطبق شروط المسابقة كما يحددها مدير التطبيق. '
          'الحد الأدنى للمشاوير المدفوعة المكتملة: $minRides. '
          'عدد الفائزين: $winners.';
    }
    return 'Competition rules are set by Hello Tuk-Tuk management. '
        'Minimum completed paid rides: $minRides. Winners: $winners.';
  }

  String _formatPrizes(List<int> prizes, bool isAr) {
    if (prizes.isEmpty) return '';
    final fmt = NumberFormat.decimalPattern(isAr ? 'ar' : 'en');
    final lines = <String>[];
    for (var i = 0; i < prizes.length; i++) {
      final amount = fmt.format(prizes[i]);
      lines.add(
        isAr ? 'جائزة ${i + 1}: $amount د.ع' : 'Prize ${i + 1}: $amount IQD',
      );
    }
    return lines.join('\n');
  }

  String _dateLine(
    AppLocalizations l10n,
    DateTime? start,
    DateTime? end,
  ) {
    final pattern = DateFormat.yMMMd(l10n.localeName);
    final startLabel =
        start == null ? '—' : pattern.format(start.toLocal());
    final endLabel = end == null ? '—' : pattern.format(end.toLocal());
    return '${l10n.announcementDateStart}: $startLabel\n'
        '${l10n.announcementDateEnd}: $endLabel';
  }

  _AnnouncementStatus _competitionStatus(
    CompetitionPublic competition,
    DateTime now,
    AppLocalizations l10n,
  ) {
    if (competition.isExpiredAt(now)) {
      return _AnnouncementStatus(l10n.announcementExpired, Colors.grey.shade700);
    }
    if (competition.isUpcomingAt(now)) {
      return _AnnouncementStatus(l10n.announcementUpcoming, Colors.blue.shade700);
    }
    return _AnnouncementStatus(l10n.announcementActive, Colors.green.shade700);
  }

  _AnnouncementStatus _announcementStatus(
    Announcement announcement,
    DateTime now,
    AppLocalizations l10n,
  ) {
    if (announcement.isExpiredAt(now)) {
      return _AnnouncementStatus(l10n.announcementExpired, Colors.grey.shade700);
    }
    if (announcement.isUpcomingAt(now)) {
      return _AnnouncementStatus(l10n.announcementUpcoming, Colors.blue.shade700);
    }
    return _AnnouncementStatus(l10n.announcementActive, Colors.green.shade700);
  }

  Widget _statusChip(BuildContext context, _AnnouncementStatus status) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Chip(
        label: Text(status.label),
        backgroundColor: status.color.withValues(alpha: 0.12),
        labelStyle: TextStyle(
          color: status.color,
          fontWeight: FontWeight.w700,
        ),
        side: BorderSide(color: status.color.withValues(alpha: 0.35)),
      ),
    );
  }
}

class _AnnouncementStatus {
  const _AnnouncementStatus(this.label, this.color);
  final String label;
  final Color color;
}