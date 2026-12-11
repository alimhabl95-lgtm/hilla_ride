import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';

void main() {
  test('ledger parses admin credit source and previous balance', () {
    final entry = WalletLedgerEntry.fromMap('e1', {
      'driverId': 'd1',
      'type': 'adjustment',
      'amountIqd': 10000,
      'balanceBeforeIqd': 2000,
      'balanceAfterIqd': 12000,
      'source': 'admin_manual_topup',
      'description': 'Administrative credit: cash desk',
      'note': 'cash desk',
      'createdBy': 'admin1',
      'completedByName': 'Ops Manager',
    });
    expect(entry.isAdminManualTopUp, isTrue);
    expect(entry.isDriverPayment, isFalse);
    expect(entry.balanceBeforeIqd, 2000);
    expect(entry.balanceAfterIqd, 12000);
    expect(entry.completedByName, 'Ops Manager');
  });

  test('driver payment recharge is distinguished from admin credit', () {
    final entry = WalletLedgerEntry.fromMap('e2', {
      'driverId': 'd1',
      'type': 'recharge',
      'amountIqd': 5000,
      'balanceBeforeIqd': 1000,
      'balanceAfterIqd': 6000,
      'source': 'driver_payment',
    });
    expect(entry.isDriverPayment, isTrue);
    expect(entry.isAdminManualTopUp, isFalse);
  });
}
