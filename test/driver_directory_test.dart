import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/driver_directory.dart';

void main() {
  test('approved and offline older driver files stay in the directory', () {
    final approvedOnline = DriverProfile.fromMap('approved-online', {
      'name': 'Online driver',
      'phone': '7900000001',
      'approvalStatus': 'Approved',
      'isOnline': true,
      'assignedDistrictId': 'hashimiya',
      'assignedSubDistrictId': 'shumali',
      'vehicleColor': 'اصفر',
      'walletBalanceIqd': 5000,
      'walletWelcomeLockedIqd': 5000,
    });
    final approvedOffline = DriverProfile.fromMap('approved-offline', {
      'name': 'Offline driver',
      'phone': '7900000002',
      'approvalStatus': 'approved',
      'isOnline': false,
      'createdAt': DateTime.utc(2024, 3, 1),
    });
    final olderAccount = DriverProfile.fromUserAccount('older-account', {
      'name': 'Older account',
      'phone': '7900000003',
      'role': 'driver',
      'createdAt': DateTime.utc(2023, 1, 1),
    });

    final shown = mergeDriverDirectory(
      records: [approvedOnline, approvedOffline],
      roleUsers: [
        olderAccount,
        DriverProfile.fromUserAccount('approved-online', {
          'name': 'Should not replace the file',
          'phone': '7900000001',
          'role': 'driver',
        }),
      ],
    );

    expect(shown.map((driver) => driver.uid), containsAll([
      'approved-online',
      'approved-offline',
      'older-account',
    ]));
    expect(shown.length, 3);
    expect(
      shown.firstWhere((driver) => driver.uid == 'approved-online').isApproved,
      isTrue,
    );
    expect(
      shown.firstWhere((driver) => driver.uid == 'approved-online').name,
      'Online driver',
    );
    expect(
      shown.firstWhere((driver) => driver.uid == 'approved-offline').isOnline,
      isFalse,
    );
    expect(
      shown.firstWhere((driver) => driver.uid == 'approved-offline').isApproved,
      isTrue,
    );
    expect(
      shown.firstWhere((driver) => driver.uid == 'older-account').hasDriverRecord,
      isFalse,
    );
    expect(
      shown.firstWhere((driver) => driver.uid == 'older-account').name,
      'Older account',
    );
    expect(
      shown.firstWhere((driver) => driver.uid == 'older-account').phone,
      '7900000003',
    );
    expect(
      shown.where((driver) => driver.isApproved).length,
      2,
    );
    final archived = mergeDriverDirectory(
      records: [
        DriverProfile.fromMap('removed-file', {
          'name': 'Removed',
          'approvalStatus': 'approved',
          'isRemoved': true,
          'walletBalanceIqd': 5000,
        }),
      ],
      roleUsers: [
        DriverProfile.fromUserAccount('removed-file', {
          'name': 'Should stay hidden',
          'role': 'driver',
        }),
        DriverProfile.fromUserAccount('archived-user', {
          'name': 'Archived',
          'role': 'driver',
          'isRemoved': true,
        }),
      ],
    );
    expect(archived, isEmpty);
  });

  test('missing new fields and odd types do not drop a driver', () {
    final driver = DriverProfile.fromMap('sparse', {
      'approvalStatus': 'approved',
      'isOnline': 'false',
      'isBlocked': 0,
      'rating': '4.5',
      'createdAt': '2024-06-01T00:00:00.000Z',
      'walletBalanceIqd': '1500',
    });

    expect(driver.isApproved, isTrue);
    expect(driver.isOnline, isFalse);
    expect(driver.isBlocked, isFalse);
    expect(driver.isRemoved, isFalse);
    expect(driver.rating, 4.5);
    expect(driver.walletBalanceIqd, 1500);
    expect(driver.createdAt, isNotNull);
    expect(driver.vehicleColor, isEmpty);
    expect(driver.assignedDistrictId, isEmpty);
  });
}
