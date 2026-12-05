import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/reward_progress.dart';

void main() {
  test('paid rides advance the counter from the admin target', () {
    final start = rewardProgressView(windowRides: 0, target: 7, freeRidesRemaining: 0);
    expect(start.toward, 0);
    expect(start.remaining, 7);
    expect(start.ready, isFalse);

    final one = rewardProgressView(windowRides: 1, target: 7, freeRidesRemaining: 0);
    expect(one.toward, 1);
    expect(one.remaining, 6);

    final six = rewardProgressView(windowRides: 6, target: 7, freeRidesRemaining: 0);
    expect(six.toward, 6);
    expect(six.remaining, 1);
  });

  test('reaching the target shows the next ride as free', () {
    final ready = rewardProgressView(windowRides: 7, target: 7, freeRidesRemaining: 1);
    expect(ready.ready, isTrue);
    expect(ready.toward, 7);
    expect(ready.remaining, 0);
  });

  test('using the free ride restarts the cycle and keeps leftover paid rides', () {
    final restarted = rewardProgressView(windowRides: 0, target: 7, freeRidesRemaining: 0);
    expect(restarted.ready, isFalse);
    expect(restarted.toward, 0);
    expect(restarted.remaining, 7);

    final leftover = rewardProgressView(windowRides: 2, target: 7, freeRidesRemaining: 0);
    expect(leftover.toward, 2);
    expect(leftover.remaining, 5);
    expect(leftover.ready, isFalse);
  });

  test('a changed admin target is used immediately', () {
    final view = rewardProgressView(windowRides: 3, target: 5, freeRidesRemaining: 0);
    expect(view.target, 5);
    expect(view.remaining, 2);
  });
}
