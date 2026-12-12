import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/services/referral_service.dart';

void main() {
  test('only an internally consistent backend quote is shown or booked', () {
    final response = <String, Object>{
      'rewardId': 'earned_referrer',
      'originalFareIqd': 3000,
      'discountIqd': 1500,
      'finalFareIqd': 1500,
    };
    final quote = ReferralRideQuote.tryFromMap(response);
    expect(quote?.originalFareIqd, 3000);
    expect(quote?.discountIqd, 1500);
    expect(quote?.finalFareIqd, 1500);
    expect(ReferralRideQuote.tryFromMap({...response, 'finalFareIqd': 3000}), isNull);
    expect(ReferralRideQuote.tryFromMap({...response, 'rewardId': ''}), isNull);
    expect(ReferralRideQuote.tryFromMap({...response, 'discountIqd': 0}), isNull);
    expect(ReferralRideQuote.tryFromMap({...response, 'discountIqd': 1500.5}), isNull);
  });

  test('referral dashboard parses progress and all backend reward states', () {
    final data = ReferralDashboard.fromMap({
      'enabled': false,
      'pendingCount': 1,
      'successfulCount': 2,
      'signupReferral': {
        'status': 'pending',
        'completedRides': 1,
        'requiredCompletedRides': 2,
      },
      'rewards': [
        {'status': 'active', 'remainingRides': 2, 'reservedRides': 1},
        {'status': 'active', 'remainingRides': 1, 'reservedRides': 1},
        {'status': 'consumed', 'remainingRides': 0},
        {'status': 'expired', 'expiresAt': '2026-12-11T00:00:00Z'},
      ],
    });
    expect(data.enabled, isFalse);
    expect(data.signupProgress, (completed: 1, required: 2));
    expect(data.rewards.map((r) => r.status), [
      ReferralRewardStatus.available,
      ReferralRewardStatus.reserved,
      ReferralRewardStatus.redeemed,
      ReferralRewardStatus.expired,
    ]);
    expect(data.rewards.last.expiresAt, DateTime.utc(2026, 12, 11));
  });

  test('company compensation reads its own ledger without relabeling legacy credits', () {
    final date = DateTime.utc(2026, 12, 11);
    final row = WalletLedgerEntry.fromMap('referral-payment', {
      'type': 'bonus',
      'source': 'customer_referral',
      'rideId': 'ride-1',
      'referenceId': 'REFERRAL-COMP-ride-1',
      'amountIqd': 1500,
      'createdAt': Timestamp.fromDate(date),
      'referralCompensation': {
        'originalFareIqd': 3000,
        'customerPaymentIqd': 1500,
        'discountIqd': 1500,
        'compensationIqd': 1500,
        'commissionIqd': 300,
        'netDriverEarningsIqd': 2700,
      },
    });
    expect(row.type, WalletLedgerType.bonus);
    expect(row.rideId, 'ride-1');
    expect(row.createdAt, date.toLocal());
    expect(row.referralCompensation?.commissionIqd, 300);
    expect(row.referralCompensation?.netDriverEarningsIqd, 2700);
    final legacy = WalletLedgerEntry.fromMap('loyalty-credit', {
      'type': 'bonus',
      'referenceId': 'LOYALTY-COMP-ride-2',
      'amountIqd': 3000,
    });
    expect(legacy.referralCompensation, isNull);
  });
}
