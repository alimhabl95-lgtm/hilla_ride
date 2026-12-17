/// Test APKs are built with `--dart-define=HILLA_RIDE_DIAGNOSTICS=true`.
/// A public release omits the flag, so this screen stays hidden.
const rideAlertDiagnosticsEnabled = bool.fromEnvironment(
  'HILLA_RIDE_DIAGNOSTICS',
);
