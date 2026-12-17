import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/features/customer/customer_ride_actions.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/ride_offline_sync.dart';
import 'package:hilla_ride/core/services/ride_action_outbox.dart';
import 'package:shared_preferences/shared_preferences.dart';

Ride _ride({
  RideStatus status = RideStatus.accepted,
  bool reported = false,
}) {
  return Ride(
    id: 'r1',
    customerId: 'c1',
    driverId: 'd1',
    pickupLabel: 'A',
    destinationLabel: 'B',
    pickupLat: 32.5,
    pickupLng: 44.4,
    destinationLat: 32.52,
    destinationLng: 44.42,
    status: status,
    fareAmountIqd: 2500,
    campaignDiscountIqd: 500,
    customerReportedTripCompleted: reported,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('local overlay advances accepted to cash after ordered offline actions', () {
    expect(
      overlayRideStatus(
        RideStatus.accepted,
        pending: const [
          RideOfflineAction.arrived,
          RideOfflineAction.start,
          RideOfflineAction.complete,
        ],
      ),
      RideStatus.awaitingCashPayment,
    );
  });

  test('cancelled overlay stays cancelled unless the customer reported completion', () {
    expect(
      overlayRideStatus(
        RideStatus.cancelled,
        pending: const [RideOfflineAction.complete, RideOfflineAction.cash],
      ),
      RideStatus.cancelled,
    );
    expect(
      overlayRideStatus(
        RideStatus.cancelled,
        pending: const [RideOfflineAction.complete, RideOfflineAction.cash],
        customerReportedCompleted: true,
      ),
      RideStatus.completed,
    );
  });

  test('customer cancel plans keep leave-without-cancel and conflict reporting', () {
    expect(
      planCustomerCancel(
        status: RideStatus.accepted,
        tripCompleted: true,
      ),
      CustomerRideLeavePlan.reportCompleted,
    );
    expect(
      planCustomerCancel(
        status: RideStatus.inProgress,
        tripCompleted: false,
      ),
      CustomerRideLeavePlan.blocked,
    );
    expect(
      planCustomerCancel(
        status: RideStatus.searching,
        tripCompleted: false,
      ),
      CustomerRideLeavePlan.cancel,
    );
  });

  test('copyWith overlay keeps fare and campaign fields', () {
    final next = _ride().copyWith(status: RideStatus.inProgress);
    expect(next.fareAmountIqd, 2500);
    expect(next.campaignDiscountIqd, 500);
    expect(next.driverId, 'd1');
  });

  test('outbox persists across restart and flushes in enqueue order', () async {
    SharedPreferences.setMockInitialValues({});
    final first = RideActionOutbox(
      prefs: SharedPreferences.getInstance,
      send: (rideId, actions) async {
        throw StateError('unavailable network');
      },
    );
    await first.enqueue('r1', RideOfflineAction.arrived);
    await first.enqueue('r1', RideOfflineAction.start);
    await first.enqueue('r1', RideOfflineAction.complete);
    expect(first.pending.map((item) => item.action).toList(), [
      RideOfflineAction.arrived,
      RideOfflineAction.start,
      RideOfflineAction.complete,
    ]);

    final flushed = <List<String>>[];
    final restarted = RideActionOutbox(
      prefs: SharedPreferences.getInstance,
      send: (rideId, actions) async {
        flushed.add(actions.map((item) => item.action.name).toList());
      },
    );
    await restarted.flush();
    expect(flushed, [
      ['arrived'],
      ['start'],
      ['complete'],
    ]);
    expect(restarted.pending.where((item) => !item.synced), isEmpty);
    expect(restarted.has('r1', RideOfflineAction.complete), isTrue);
    restarted.acknowledgeRideClosed('r1');
    expect(restarted.pending, isEmpty);
  });

  test('reconnect flushes queued actions on the same outbox', () async {
    SharedPreferences.setMockInitialValues({});
    var online = false;
    final flushed = <List<String>>[];
    final outbox = RideActionOutbox(
      prefs: SharedPreferences.getInstance,
      send: (rideId, actions) async {
        if (!online) throw StateError('network unavailable');
        flushed.add(actions.map((item) => item.action.name).toList());
      },
    );
    await outbox.enqueue('r1', RideOfflineAction.arrived);
    await outbox.enqueue('r1', RideOfflineAction.start);
    expect(outbox.pending, isNotEmpty);
    online = true;
    await outbox.flush();
    expect(flushed, [
      ['arrived'],
      ['start'],
    ]);
    expect(outbox.pending.where((item) => !item.synced), isEmpty);
    outbox.acknowledgeRideClosed('r1');
    expect(outbox.pending, isEmpty);
  });

  test('an action queued during an in-flight send is still delivered', () async {
    SharedPreferences.setMockInitialValues({});
    final flushed = <List<String>>[];
    late RideActionOutbox outbox;
    var releaseArrived = false;
    outbox = RideActionOutbox(
      prefs: SharedPreferences.getInstance,
      send: (rideId, actions) async {
        flushed.add(actions.map((item) => item.action.name).toList());
        if (actions.single.action == RideOfflineAction.arrived) {
          outbox.enqueueNow(rideId, RideOfflineAction.complete);
          while (!releaseArrived) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
        }
      },
    );
    final first = outbox.enqueue('r1', RideOfflineAction.arrived);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    releaseArrived = true;
    await first;
    await outbox.flush();
    expect(flushed, [
      ['arrived'],
      ['complete'],
    ]);
    expect(outbox.pending.where((item) => !item.synced), isEmpty);
  });

  test('duplicate local actions are not queued twice', () async {
    SharedPreferences.setMockInitialValues({});
    final outbox = RideActionOutbox(
      prefs: SharedPreferences.getInstance,
      send: (rideId, actions) async {
        throw StateError('offline');
      },
    );
    await outbox.enqueue('r1', RideOfflineAction.start);
    await outbox.enqueue('r1', RideOfflineAction.start);
    expect(outbox.pending, hasLength(1));
  });

  test('cancelled rides without a completion report drop the queued batch', () async {
    SharedPreferences.setMockInitialValues({});
    final outbox = RideActionOutbox(
      prefs: SharedPreferences.getInstance,
      send: (rideId, actions) async {
        throw StateError('ride_cancelled');
      },
    );
    await outbox.enqueue('r1', RideOfflineAction.complete);
    await outbox.flush();
    expect(outbox.pending, isEmpty);
  });

  test('enqueueNow overlays start before disk load finishes', () async {
    SharedPreferences.setMockInitialValues({});
    final ready = Completer<SharedPreferences>();
    final outbox = RideActionOutbox(
      prefs: () => ready.future,
      send: (rideId, actions) async {
        throw StateError('offline');
      },
    );
    outbox.enqueueNow('r1', RideOfflineAction.start);
    expect(
      overlayRideStatus(
        RideStatus.accepted,
        pending: outbox.pending.map((item) => item.action),
      ),
      RideStatus.inProgress,
    );
    ready.complete(await SharedPreferences.getInstance());
    await outbox.enqueue('r1', RideOfflineAction.complete);
    expect(outbox.has('r1', RideOfflineAction.start), isTrue);
    expect(outbox.has('r1', RideOfflineAction.complete), isTrue);
  });

  test('fromMap keeps the customer completion conflict flag', () {
    final ride = Ride.fromMap('r2', {
      'customerId': 'c1',
      'pickupLabel': 'A',
      'destinationLabel': 'B',
      'status': 'accepted',
      'customerReportedTripCompleted': true,
    });
    expect(ride.customerReportedTripCompleted, isTrue);
    expect(_ride(reported: true).customerReportedTripCompleted, isTrue);
  });

  test('customer can cancel after acceptance and before the trip starts', () {
    expect(customerCanCancelRide(RideStatus.accepted, rideId: 'r9'), isTrue);
    expect(customerCanCancelRide(RideStatus.matched, rideId: 'r9'), isTrue);
    expect(customerCanCancelRide(RideStatus.searching, rideId: 'r9'), isTrue);
    expect(
      customerCanCancelRide(RideStatus.awaitingCashPayment, rideId: 'r9'),
      isFalse,
    );
    expect(customerCanCancelRide(RideStatus.completed, rideId: 'r9'), isFalse);
    expect(
      planCustomerCancel(status: RideStatus.accepted, tripCompleted: false),
      CustomerRideLeavePlan.cancel,
    );
    expect(
      planCustomerCancel(status: RideStatus.inProgress, tripCompleted: false),
      CustomerRideLeavePlan.blocked,
    );
  });

  test('a local completion report hides customer cancel', () {
    expect(
      customerCanCancelRide(RideStatus.accepted, rideId: 'r9', reported: true),
      isFalse,
    );
    expect(
      customerCanCancelRide(RideStatus.inProgress, rideId: 'r9'),
      isFalse,
    );
  });

  test('missing sync callable is distinct from a cancelled ride', () {
    expect(
      isMissingRideSyncCallable(
        StateError('[firebase_functions/not-found] NOT FOUND'),
      ),
      isTrue,
    );
    expect(
      isMissingRideSyncCallable(StateError('ride_cancelled')),
      isFalse,
    );
    expect(
      isMissingRideSyncCallable(StateError('ride_not_found')),
      isFalse,
    );
  });

  test('flush keeps cash overlay until Firestore acknowledges the closed ride', () async {
    SharedPreferences.setMockInitialValues({});
    var sends = 0;
    final outbox = RideActionOutbox(
      prefs: SharedPreferences.getInstance,
      send: (rideId, actions) async {
        sends += 1;
      },
    );
    await outbox.enqueue('r1', RideOfflineAction.cash);
    await outbox.flush();
    expect(sends, 1);
    final awaiting = _ride(status: RideStatus.awaitingCashPayment);
    final overlaid = outbox.overlay(awaiting);
    expect(overlaid.status, RideStatus.completed);
    expect(overlaid.cashCollectedByDriver, isTrue);
    await outbox.flush();
    expect(sends, 1);
    outbox.acknowledgeRideClosed('r1');
    expect(outbox.overlay(awaiting).status, RideStatus.awaitingCashPayment);
  });

  test('driver home hides a cached ride after cash overlay or a null stream', () {
    Ride overlay(Ride ride) => ride.copyWith(
          status: RideStatus.completed,
          cashCollectedByDriver: true,
        );
    expect(
      resolveDriverHomeRide(
        streamRide: _ride(status: RideStatus.awaitingCashPayment),
        cachedRide: _ride(status: RideStatus.awaitingCashPayment),
        streamReady: true,
        driverId: 'd1',
        overlay: overlay,
      ),
      isNull,
    );
    expect(
      resolveDriverHomeRide(
        streamRide: null,
        cachedRide: _ride(status: RideStatus.awaitingCashPayment),
        streamReady: true,
        driverId: 'd1',
        overlay: (ride) => ride,
      ),
      isNull,
    );
    expect(
      resolveDriverHomeRide(
        streamRide: _ride(status: RideStatus.awaitingCashPayment),
        cachedRide: null,
        streamReady: true,
        driverId: 'd1',
        overlay: (ride) => ride,
      )?.status,
      RideStatus.awaitingCashPayment,
    );
  });
}
