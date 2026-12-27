import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'process_rules.dart';
import 'scan_report.dart';

/// Why a process stands out. The names match the codes of the Windows runner.
enum ProcessReason { writableLocation, systemNameElsewhere, doubleExtension }

/// A program that was running at the moment of the check.
class RunningProcess {
  const RunningProcess({
    required this.processId,
    required this.name,
    required this.path,
    required this.reasons,
  });

  /// Only the Windows runner sends reasons; for macOS the [rules] find them.
  factory RunningProcess.fromMap(
    Map<Object?, Object?> value, [
    ProcessRules? rules,
  ]) {
    final path = value['path']! as String;
    return RunningProcess(
      processId: value['pid']! as int,
      name: value['name']! as String,
      path: path,
      reasons:
          rules?.check(path) ??
          [
            for (final reason in value['reasons']! as List<Object?>)
              ProcessReason.values.byName(reason! as String),
          ],
    );
  }

  final int processId;
  final String name;
  final String path;

  /// Empty for most programs.
  final List<ProcessReason> reasons;

  bool get isSuspicious => reasons.isNotEmpty;

  String get folder {
    final end = path.lastIndexOf(RegExp(r'[\\/]'));
    return end < 0 ? path : path.substring(0, end);
  }

  /// A borrowed name is a sign of its own. The place alone is not: installers
  /// run from there too. Without a sign the answer is "unknown", never "safe".
  RiskLevel get level =>
      reasons.contains(ProcessReason.systemNameElsewhere) ||
          reasons.contains(ProcessReason.doubleExtension)
      ? RiskLevel.high
      : isSuspicious
      ? RiskLevel.elevated
      : RiskLevel.unknown;
}

class ProcessScanReport {
  const ProcessScanReport({
    required this.processes,
    required this.unreadable,
    required this.finishedAt,
  });

  /// Everything that the system allowed to look at.
  final List<RunningProcess> processes;

  /// Programs of the system that it hides from other programs.
  final int unreadable;
  final DateTime finishedAt;

  int get checked => processes.length;
  Iterable<RunningProcess> get suspicious =>
      processes.where((process) => process.isSuspicious);
}

class ProcessScanner {
  const ProcessScanner();

  static const _channel = MethodChannel('ai_guardian/process_scanner');

  /// Phones and browsers do not show other programs to anybody.
  static bool get isSupported =>
      !kIsWeb &&
      const {
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }.contains(defaultTargetPlatform);

  Future<ProcessScanReport> scan() async {
    final rules = defaultTargetPlatform == TargetPlatform.windows
        ? null
        : await ProcessRules.ofThisDevice();
    if (rules != null && !rules.mac) return scanLinux(rules);
    final value = await _channel.invokeMapMethod<Object?, Object?>(
      'scanProcesses',
    );
    if (value == null) {
      throw PlatformException(
        code: 'invalid_process_scan',
        message: 'The system returned no process scan result.',
      );
    }
    return ProcessScanReport(
      processes: [
        for (final item in value['processes']! as List<Object?>)
          RunningProcess.fromMap(item! as Map<Object?, Object?>, rules),
      ],
      unreadable: value['unreadable']! as int,
      finishedAt: DateTime.now(),
    );
  }
}
