// Riverpod has another class with the name AsyncError.
import 'dart:async' as dart show AsyncError;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/device_history.dart';
import '../services/scan_report.dart';
import 'providers.dart';

/// Everything the dashboard shows, from this device or from the server.
class DashboardData {
  const DashboardData({
    required this.statistics,
    required this.recent,
    required this.warnings,
  });

  factory DashboardData.ofDevice(DeviceHistory history) => DashboardData(
    statistics: history.statistics,
    recent: history.recent(5),
    warnings: history.recent(3, level: RiskLevel.high),
  );

  final ScanStatistics statistics;
  final List<HistoryEntry> recent;
  final List<HistoryEntry> warnings;
}

final serverDashboardProvider = FutureProvider.autoDispose<DashboardData>((
  ref,
) async {
  final api = ref.watch(apiProvider);
  final offset = DateTime.now().timeZoneOffset.inMinutes;
  final (statistics, recent, warnings) =
      await (
        api.getMap('/api/v1/dashboard/statistics?utc_offset=$offset'),
        api.getMap('/api/v1/history?limit=5'),
        api.getMap('/api/v1/history?limit=3&level=high'),
      ).wait.onError<ParallelWaitError<dynamic, dynamic>>(
        // The screen explains the first real error, not the wrapper.
        (error, stack) => Error.throwWithStackTrace(_first(error), stack),
      );
  return DashboardData(
    statistics: ScanStatistics.fromServer(statistics),
    recent: HistoryPageData.fromServer(recent).items,
    warnings: HistoryPageData.fromServer(warnings).items,
  );
}, retry: (count, error) => null);

/// The checks behind the charts: as many as this device keeps itself.
final serverEntriesProvider = FutureProvider.autoDispose<List<HistoryEntry>>((
  ref,
) async {
  const size = 100;
  final api = ref.watch(apiProvider);
  final entries = <HistoryEntry>[];
  // Two of the longest periods, the second one for the comparison.
  final enough = DateTime.now().subtract(const Duration(days: 181));
  for (var page = 1; page <= 10; page++) {
    final answer = HistoryPageData.fromServer(
      await api.getMap('/api/v1/history?limit=$size&page=$page'),
    );
    entries.addAll(answer.items);
    if (answer.items.length < size ||
        answer.items.last.createdAt.isBefore(enough)) {
      break;
    }
  }
  return entries;
}, retry: (count, error) => null);

Object _first(ParallelWaitError<dynamic, dynamic> error) {
  final (dart.AsyncError? a, dart.AsyncError? b, dart.AsyncError? c) =
      error.errors as (dart.AsyncError?, dart.AsyncError?, dart.AsyncError?);
  return (a ?? b ?? c)!.error;
}
