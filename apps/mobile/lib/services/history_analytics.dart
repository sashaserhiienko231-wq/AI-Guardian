import 'scan_report.dart';

/// Checks between two moments on the time axis of a chart.
class AnalyticsStep {
  AnalyticsStep(this.first, this.last);

  /// The first and the last day of the step, without the time.
  final DateTime first;
  final DateTime last;
  int total = 0;
  int threats = 0;

  /// High risks since the period began, and at the same place of the period
  /// before it.
  int threatsSoFar = 0;
  int? threatsBefore;
}

/// What the saved checks say about a period and the period before it.
class HistoryAnalytics {
  HistoryAnalytics._({
    required this.days,
    required this.steps,
    required this.levels,
    required this.types,
    required this.previousTotal,
    required this.previousThreats,
  });

  /// [entries] may be in any order. The period of [days] ends today.
  factory HistoryAnalytics.of(
    Iterable<HistoryEntry> entries, {
    required int days,
    DateTime? now,
  }) {
    final moment = now ?? DateTime.now();
    // Whole days of the calendar, also when the clock is changed in between.
    int day(DateTime time) =>
        DateTime.utc(time.year, time.month, time.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    final today = day(moment);
    DateTime date(int back) =>
        DateTime(moment.year, moment.month, moment.day - back);

    // A quarter has too many days for a phone, so it is shown in weeks. The
    // last step is always complete and ends today.
    final length = days > 31 ? 7 : 1;
    final count = (days / length).ceil();
    final steps = [
      for (var step = count - 1; step >= 0; step--)
        AnalyticsStep(
          date((step * length + length - 1).clamp(0, days - 1)),
          date(step * length),
        ),
    ];
    final before = List.filled(count, 0);
    final levels = {for (final level in RiskLevel.values) level: 0};
    final types = <String, int>{};
    var previousTotal = 0;
    var oldest = 0;
    var known = 0;
    for (final entry in entries) {
      known++;
      final back = today - day(entry.createdAt);
      if (back > oldest) oldest = back;
      final high = entry.level == RiskLevel.high;
      if (back < 0) continue;
      if (back < days) {
        final step = steps[count - 1 - back ~/ length]..total += 1;
        if (high) step.threats++;
        levels.update(entry.level, (value) => value + 1);
        if ((high || entry.level == RiskLevel.elevated) &&
            entry.findings.isNotEmpty) {
          // The signs are saved with the strongest one first.
          types.update(
            entry.findings.first.code,
            (value) => value + 1,
            ifAbsent: () => 1,
          );
        }
      } else if (back < days * 2) {
        previousTotal++;
        if (high) before[count - 1 - (back - days) ~/ length]++;
      }
    }
    // Without older checks there is nothing to compare with: either the person
    // has just started, or the older ones were deleted.
    final comparable =
        oldest >= days && (known < _kept || oldest >= days * 2 - 1);
    var sum = 0;
    var sumBefore = 0;
    for (final (index, step) in steps.indexed) {
      step.threatsSoFar = sum += step.threats;
      sumBefore += before[index];
      if (comparable) step.threatsBefore = sumBefore;
    }
    return HistoryAnalytics._(
      days: days,
      steps: steps,
      levels: levels,
      types: [
        for (final MapEntry(:key, :value) in types.entries)
          (code: key, count: value),
      ]..sort((a, b) => b.count - a.count),
      previousTotal: comparable ? previousTotal : null,
      previousThreats: comparable ? sumBefore : null,
    );
  }

  /// This device and the pages asked from the server end here, so a full list
  /// may be cut off in the middle of the period before.
  static const _kept = 1000;
  static const periods = [7, 30, 90];

  final int days;
  final List<AnalyticsStep> steps;
  final Map<RiskLevel, int> levels;

  /// The main sign of every check with a risk, the most frequent one first.
  final List<({String code, int count})> types;

  /// Null when there is nothing to compare with.
  final int? previousTotal;
  final int? previousThreats;

  int get total => levels.values.fold(0, (sum, count) => sum + count);
  int get threats => levels[RiskLevel.high]!;
}
