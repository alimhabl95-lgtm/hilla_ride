import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/competition_public.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AnnouncementService {
  AnnouncementService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final _readIdsController = StreamController<Set<String>>.broadcast();
  static const _readIdsKey = 'read_announcement_ids';

  Stream<List<Announcement>> watchAnnouncements(String audience) {
    return _firestore
        .collection('announcements')
        .where('audience', isEqualTo: audience)
        .limit(40)
        .snapshots()
        .map((snapshot) => _sortNewestFirst(
              snapshot.docs
                  .map((doc) => Announcement.fromMap(doc.id, doc.data()))
                  .where((item) => item.isLiveAt(DateTime.now()))
                  .toList(),
            ));
  }

  /// All announcements for the in-app center, including expired items.
  Stream<List<Announcement>> watchInbox(String audience) {
    return _firestore
        .collection('announcements')
        .where('audience', isEqualTo: audience)
        .limit(60)
        .snapshots()
        .map((snapshot) => _sortNewestFirst(
              snapshot.docs
                  .map((doc) => Announcement.fromMap(doc.id, doc.data()))
                  .where((item) => item.hasDisplayTitle)
                  .toList(),
            ));
  }

  Stream<List<Announcement>> watchCustomerInbox() {
    return _watchMergedInbox(
      const ['customers', 'customer', 'allCustomers'],
      competitionAudienceKey: 'customer_visible',
    );
  }

  Stream<List<Announcement>> watchDriverInbox() {
    return _watchMergedInbox(
      const ['drivers', 'driver', 'allDrivers'],
      competitionAudienceKey: 'driver_visible',
    );
  }

  Stream<List<Announcement>> _watchMergedInbox(
    List<String> audiences, {
    required String competitionAudienceKey,
  }) {
    return Stream<List<Announcement>>.multi((controller) {
      final latest = <String, List<Announcement>>{
        for (final a in audiences) a: const [],
      };
      var competitions = const <Announcement>[];
      var competitionsReceived = false;
      final received = <String>{};
      final subs = <StreamSubscription>[];
      void emit() {
        final merged = <String, Announcement>{};
        for (final items in latest.values) {
          for (final item in items) {
            if (!item.hasDisplayTitle) continue;
            merged[item.id] = item;
          }
        }
        for (final item in competitions) {
          final alreadyListed = merged.values.any(
            (existing) =>
                existing.competitionId.isNotEmpty &&
                existing.competitionId == item.competitionId,
          );
          if (!alreadyListed && item.hasDisplayTitle) {
            merged[item.id] = item;
          }
        }
        controller.add(_sortNewestFirst(merged.values.toList()));
      }

      for (final audience in audiences) {
        subs.add(
          _firestore
              .collection('announcements')
              .where('audience', isEqualTo: audience)
              .limit(60)
              .snapshots()
              .listen(
            (snapshot) {
              received.add(audience);
              latest[audience] = snapshot.docs
                  .map((doc) => Announcement.fromMap(doc.id, doc.data()))
                  .toList();
              emit();
            },
            onError: controller.addError,
          ),
        );
      }
      subs.add(
        _firestore
            .collection('competitions')
            .where('audienceKey', isEqualTo: competitionAudienceKey)
            .limit(20)
            .snapshots()
            .listen(
          (snapshot) {
            competitionsReceived = true;
            competitions = [
              for (final doc in snapshot.docs)
                _announcementFromCompetition(doc.id, doc.data()),
            ];
            emit();
          },
          onError: controller.addError,
        ),
      );
      unawaited(
        _hydrateInboxFromCache(
          audiences,
          latest,
          received,
          competitionAudienceKey,
          () => competitionsReceived,
          (items) {
            if (!competitionsReceived) competitions = items;
          },
          emit,
        ),
      );
      controller.onCancel = () async {
        for (final s in subs) {
          await s.cancel();
        }
      };
    });
  }

  Announcement _announcementFromCompetition(
    String id,
    Map<String, dynamic> data,
  ) {
    final competition = CompetitionPublic.fromMap(id, data);
    return Announcement(
      id: 'competition_$id',
      audience: competition.audience,
      title: competition.titleAr.isNotEmpty
          ? competition.titleAr
          : competition.titleEn,
      body: competition.bodyAr.isNotEmpty
          ? competition.bodyAr
          : competition.bodyEn,
      titleAr: competition.titleAr,
      titleEn: competition.titleEn,
      bodyAr: competition.bodyAr,
      bodyEn: competition.bodyEn,
      startsAt: competition.startsAt,
      expiresAt: competition.endsAt,
      createdAt: competition.startsAt,
      competitionId: id,
      isActive: competition.status.trim().isEmpty ||
          competition.status.trim().toLowerCase() == 'active',
    );
  }

  Future<Announcement?> fetchAnnouncement(String id) async {
    if (id.isEmpty) return null;
    final snap = await _firestore.collection('announcements').doc(id).get();
    if (!snap.exists) return null;
    return Announcement.fromMap(snap.id, snap.data() ?? {});
  }

  Future<CompetitionPublic?> fetchCompetitionPublic(String id) async {
    if (id.isEmpty) return null;
    final snap = await _firestore.collection('competitions').doc(id).get();
    if (!snap.exists) return null;
    return CompetitionPublic.fromMap(snap.id, snap.data() ?? {});
  }

  /// Live customer home ads. Queries each audience so Firestore rules can allow reads.
  Stream<List<Announcement>> watchCustomerDashboardAnnouncements() {
    return _watchMergedAudiences(
      const ['customers', 'customer', 'allCustomers'],
    );
  }

  /// Live driver home ads.
  Stream<List<Announcement>> watchDriverDashboardAnnouncements() {
    return _watchMergedAudiences(
      const ['drivers', 'driver', 'allDrivers'],
    );
  }

  Stream<List<Announcement>> _watchMergedAudiences(List<String> audiences) {
    return Stream<List<Announcement>>.multi((controller) {
      final latest = <String, List<Announcement>>{
        for (final a in audiences) a: const [],
      };
      final subs = <StreamSubscription>[];
      void emit() {
        final now = DateTime.now();
        final merged = <String, Announcement>{};
        for (final items in latest.values) {
          for (final item in items) {
            if (!item.isLiveAt(now) || !item.hasDisplayTitle) continue;
            merged[item.id] = item;
          }
        }
        controller.add(_sortNewestFirst(merged.values.toList()));
      }

      for (final audience in audiences) {
        subs.add(
          _firestore
              .collection('announcements')
              .where('audience', isEqualTo: audience)
              .limit(40)
              .snapshots()
              .listen(
            (snapshot) {
              latest[audience] = snapshot.docs
                  .map((doc) => Announcement.fromMap(doc.id, doc.data()))
                  .toList();
              emit();
            },
            onError: (_) => emit(),
          ),
        );
      }
      controller.onCancel = () async {
        for (final s in subs) {
          await s.cancel();
        }
      };
    });
  }

  Future<void> _hydrateInboxFromCache(
    List<String> audiences,
    Map<String, List<Announcement>> latest,
    Set<String> received,
    String competitionAudienceKey,
    bool Function() competitionsAlreadyReceived,
    void Function(List<Announcement> items) setCompetitions,
    void Function() emit,
  ) async {
    try {
      for (final audience in audiences) {
        if (received.contains(audience)) continue;
        final snap = await _firestore
            .collection('announcements')
            .where('audience', isEqualTo: audience)
            .limit(60)
            .get(const GetOptions(source: Source.cache));
        if (received.contains(audience)) continue;
        latest[audience] = snap.docs
            .map((doc) => Announcement.fromMap(doc.id, doc.data()))
            .toList();
      }
      if (!competitionsAlreadyReceived()) {
        final competitions = await _firestore
            .collection('competitions')
            .where('audienceKey', isEqualTo: competitionAudienceKey)
            .limit(20)
            .get(const GetOptions(source: Source.cache));
        if (!competitionsAlreadyReceived()) {
          setCompetitions([
            for (final doc in competitions.docs)
              _announcementFromCompetition(doc.id, doc.data()),
          ]);
        }
      }
      emit();
    } catch (_) {
      // Cache is empty until the first successful server snapshot.
    }
  }

  List<Announcement> _sortNewestFirst(List<Announcement> items) {
    items.sort((a, b) {
      final aTime = a.startsAt ??
          a.createdAt ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = b.startsAt ??
          b.createdAt ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return items;
  }

  Stream<Set<String>> watchReadIds() async* {
    yield await getReadIds();
    yield* _readIdsController.stream;
  }

  Future<Set<String>> getReadIds() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_readIdsKey) ?? const [];
    return list.toSet();
  }

  Future<void> _publishReadIds() async {
    if (_readIdsController.isClosed) return;
    _readIdsController.add(await getReadIds());
  }

  Future<void> markRead(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final read = await getReadIds();
    if (read.contains(id)) return;
    read.add(id);
    await prefs.setStringList(_readIdsKey, read.toList());
    await _publishReadIds();
  }

  Future<void> markAllRead(Iterable<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    final read = await getReadIds();
    read.addAll(ids);
    await prefs.setStringList(_readIdsKey, read.toList());
    await _publishReadIds();
  }

  int unreadCount(List<Announcement> announcements, Set<String> readIds) {
    return announcements.where((item) => !readIds.contains(item.id)).length;
  }
}
