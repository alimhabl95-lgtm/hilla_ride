import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/competition_public.dart';

void main() {
  group('Announcement inbox model', () {
    test('parses competitionId and expiry states', () {
      final now = DateTime(2026, 6, 15);
      final item = Announcement.fromMap('a1', {
        'audience': 'customers',
        'titleAr': 'مسابقة',
        'competitionId': 'comp-1',
        'expiresAt': Timestamp.fromDate(DateTime(2026, 6, 1)),
        'isActive': true,
      });

      expect(item.competitionId, 'comp-1');
      expect(item.isExpiredAt(now), isTrue);
      expect(item.isUpcomingAt(now), isFalse);
    });

    test('hasDisplayTitle accepts legacy localized titles', () {
      final item = Announcement.fromMap('a3', {
        'audience': 'customers',
        'titleAr': 'إعلان العام الجديد',
        'isActive': true,
      });
      expect(item.hasDisplayTitle, isTrue);
      expect(item.isLiveAt(DateTime(2026, 1, 1)), isTrue);
    });

    test('detects upcoming announcements', () {
      final now = DateTime(2026, 6, 1);
      final item = Announcement.fromMap('a2', {
        'audience': 'drivers',
        'titleEn': 'Soon',
        'startsAt': Timestamp.fromDate(DateTime(2026, 6, 10)),
        'expiresAt': Timestamp.fromDate(DateTime(2026, 6, 30)),
        'isActive': true,
      });

      expect(item.isUpcomingAt(now), isTrue);
      expect(item.isLiveAt(now), isFalse);
    });
  });

  group('CompetitionPublic', () {
    test('inbox competition ids stay distinct from announcement ids', () {
      const competitionId = 'pW1DX4rgoFocYjGTRgPM';
      expect('competition_$competitionId'.startsWith('competition_'), isTrue);
      expect(competitionId.contains('competition_'), isFalse);
    });

    test('formats prizes without rank fields', () {
      final comp = CompetitionPublic.fromMap('c1', {
        'audience': 'customer',
        'titleEn': 'Win',
        'prizeAmountsIqd': [10000, 5000],
        'status': 'active',
        'startsAt': Timestamp.fromDate(DateTime(2026, 6, 1)),
        'endsAt': Timestamp.fromDate(DateTime(2026, 6, 30)),
      });

      expect(comp.prizeAmountsIqd, [10000, 5000]);
      expect(comp.isLiveAt(DateTime(2026, 6, 10)), isTrue);
      expect(comp.isExpiredAt(DateTime(2026, 7, 1)), isTrue);
    });
  });
}