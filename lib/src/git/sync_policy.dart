/// Background sync cadence for automatic repository pulls.
///
/// The scheduler runs only while PullRead is open: at startup for every
/// cadence, and when the app returns to the foreground once the selected
/// interval has elapsed. [launch] syncs only once per app start.
enum SyncFrequency {
  launch('launch', null),
  every15Minutes('15m', Duration(minutes: 15)),
  hourly('hourly', Duration(hours: 1)),
  every6Hours('6h', Duration(hours: 6)),
  daily('daily', Duration(hours: 24));

  const SyncFrequency(this.storageKey, this.interval);

  final String storageKey;
  final Duration? interval;

  static SyncFrequency parse(String? raw) {
    for (final value in SyncFrequency.values) {
      if (value.storageKey == raw) return value;
    }
    return SyncFrequency.launch;
  }
}

/// Whether an in-app interval sync should run now.
///
/// Startup syncs are unconditional while background sync is enabled; this
/// check is used when the app resumes to avoid pulling on every resume.
bool isAutoSyncDue({
  required SyncFrequency frequency,
  required DateTime? lastAttemptAt,
  required DateTime now,
}) {
  final interval = frequency.interval;
  if (interval == null) return false;
  if (lastAttemptAt == null) return true;
  final elapsed = now.difference(lastAttemptAt);
  if (elapsed.isNegative) return true;
  return elapsed >= interval;
}
