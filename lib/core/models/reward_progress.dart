/// What the customer reward card shows for one campaign.
class RewardProgressView {
  const RewardProgressView({
    required this.toward,
    required this.target,
    required this.remaining,
    required this.ready,
  });

  final int toward;
  final int target;
  final int remaining;
  final bool ready;

  bool get hasProgress => target > 0;
}

/// [target] is the admin rides-required setting.
/// A waiting free ride fills the bar. After it is used, [windowRides] is the new cycle.
RewardProgressView rewardProgressView({
  required int windowRides,
  required int target,
  required int freeRidesRemaining,
  bool rewardReady = false,
}) {
  final waiting = freeRidesRemaining > 0 || rewardReady;
  final n = target < 1 ? 0 : target;
  if (waiting && n > 0) {
    return RewardProgressView(toward: n, target: n, remaining: 0, ready: true);
  }
  if (waiting) {
    return const RewardProgressView(toward: 0, target: 0, remaining: 0, ready: true);
  }
  if (n == 0) {
    return const RewardProgressView(toward: 0, target: 0, remaining: 0, ready: false);
  }
  final rides = windowRides < 0 ? 0 : windowRides;
  final toward = rides % n;
  return RewardProgressView(
    toward: toward,
    target: n,
    remaining: n - toward,
    ready: false,
  );
}
