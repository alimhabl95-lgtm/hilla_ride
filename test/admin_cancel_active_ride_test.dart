import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/features/admin/admin_cancel_active_ride.dart';

void main() {
  test('an authorized admin can cancel an active unsettled ride', () {
    expect(
      adminCanCancelActiveRide(
        isManager: true,
        hasActiveRidesPermission: false,
        hasRideHistoryPermission: false,
        status: 'accepted',
        earningsApplied: false,
        cashCollected: false,
      ),
      isTrue,
    );
  });

  test('an assistant without ride permission cannot cancel', () {
    expect(
      adminCanCancelActiveRide(
        isManager: false,
        hasActiveRidesPermission: false,
        hasRideHistoryPermission: false,
        status: 'inProgress',
        earningsApplied: false,
        cashCollected: false,
      ),
      isFalse,
    );
  });

  test('an assistant with active rides permission can cancel', () {
    expect(
      adminCanCancelActiveRide(
        isManager: false,
        hasActiveRidesPermission: true,
        hasRideHistoryPermission: false,
        status: 'searching',
        earningsApplied: false,
        cashCollected: false,
      ),
      isTrue,
    );
  });

  test('completed and settled rides stay protected', () {
    expect(
      adminCanCancelActiveRide(
        isManager: true,
        hasActiveRidesPermission: true,
        hasRideHistoryPermission: true,
        status: 'completed',
        earningsApplied: false,
        cashCollected: false,
      ),
      isFalse,
    );
    expect(
      adminCanCancelActiveRide(
        isManager: true,
        hasActiveRidesPermission: true,
        hasRideHistoryPermission: true,
        status: 'inProgress',
        earningsApplied: true,
        cashCollected: false,
      ),
      isFalse,
    );
    expect(
      adminCanCancelActiveRide(
        isManager: true,
        hasActiveRidesPermission: true,
        hasRideHistoryPermission: true,
        status: 'awaitingCashPayment',
        earningsApplied: false,
        cashCollected: true,
      ),
      isFalse,
    );
    expect(
      adminRideIsFinanciallySettled(earningsApplied: true, cashCollected: false),
      isTrue,
    );
  });
}
