import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

  factory RunningProcess.fromMap(Map<Object?, Object?> value) => RunningProcess(
    processId: value['pid']! as int,
    name: value['name']! as String,
    path: value['path']! as String,
    reasons: [
      for (final reason in value['reasons']! as List<Object?>)
        ProcessReason.values.byName(reason! as String),
    ],
  );

  final int processId;
  final String name;
  final String path;

  /// Empty for most programs.
  final List<ProcessReason> reasons;

  bool get isSuspicious => reasons.isNotEmpty;

  String get folder {
    final end = path.lastIndexOf(r'\');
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

  /// Everything that Windows allowed to look at.
  final List<RunningProcess> processes;

  /// Programs of the system that Windows hides from other programs.
  final int unreadable;
  final DateTime finishedAt;

  int get checked => processes.length;
  Iterable<RunningProcess> get suspicious =>
      processes.where((process) => process.isSuspicious);
}

class ProcessScanner {
  const ProcessScanner();

  static const _channel = MethodChannel('ai_guardian/process_scanner');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  Future<ProcessScanReport> scan() async {
    final value = await _channel.invokeMapMethod<Object?, Object?>(
      'scanProcesses',
    );
    if (value == null) {
      throw PlatformException(
        code: 'invalid_process_scan',
        message: 'Windows returned no process scan result.',
      );
    }
    return ProcessScanReport(
      processes: [
        for (final item in value['processes']! as List<Object?>)
          RunningProcess.fromMap(item! as Map<Object?, Object?>),
      ],
      unreadable: value['unreadable']! as int,
      finishedAt: DateTime.now(),
    );
  }
}
