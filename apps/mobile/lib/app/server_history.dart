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

Object _first(ParallelWaitError<dynamic, dynamic> error) {
  final (dart.AsyncError? a, dart.AsyncError? b, dart.AsyncError? c) =
      error.errors as (dart.AsyncError?, dart.AsyncError?, dart.AsyncError?);
  return (a ?? b ?? c)!.error;
}
