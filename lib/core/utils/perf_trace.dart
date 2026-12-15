/// In-memory timings for release-candidate performance checks.
/// Does not call Google or Firestore.
class PerfTrace {
  PerfTrace._();

  static final Map<String, int> lastMs = {};

  static T run<T>(String name, T Function() body) {
    final sw = Stopwatch()..start();
    try {
      return body();
    } finally {
      lastMs[name] = sw.elapsedMilliseconds;
    }
  }

  static Future<T> runAsync<T>(String name, Future<T> Function() body) async {
    final sw = Stopwatch()..start();
    try {
      return await body();
    } finally {
      lastMs[name] = sw.elapsedMilliseconds;
    }
  }
}
