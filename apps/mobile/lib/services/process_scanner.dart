import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Why a process was listed. The names match the codes of the Windows runner.
enum ProcessReason { writableLocation, systemNameElsewhere, doubleExtension }

class ProcessFinding {
  const ProcessFinding({
    required this.processId,
    required this.name,
    required this.path,
    required this.reasons,
  });

  factory ProcessFinding.fromMap(Map<Object?, Object?> value) => ProcessFinding(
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
  final List<ProcessReason> reasons;
}

class ProcessScanReport {
  const ProcessScanReport({
    required this.findings,
    required this.checked,
    required this.unreadable,
  });

  final List<ProcessFinding> findings;
  final int checked;
  final int unreadable;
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
      findings: [
        for (final item in value['findings']! as List<Object?>)
          ProcessFinding.fromMap(item! as Map<Object?, Object?>),
      ],
      checked: value['checked']! as int,
      unreadable: value['unreadable']! as int,
    );
  }
}
