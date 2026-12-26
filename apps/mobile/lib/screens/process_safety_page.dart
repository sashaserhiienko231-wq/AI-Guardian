import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/process_scanner.dart';
import 'process_table.dart';
import 'shared_widgets.dart';

class ProcessSafetyPage extends ConsumerStatefulWidget {
  const ProcessSafetyPage({super.key, this.scanner = const ProcessScanner()});

  final ProcessScanner scanner;

  @override
  ConsumerState<ProcessSafetyPage> createState() => _ProcessSafetyPageState();
}

class _ProcessSafetyPageState extends ConsumerState<ProcessSafetyPage> {
  ProcessScanReport? _report;
  bool _busy = false;
  bool _failed = false;

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final report = await widget.scanner.scan();
      if (mounted) setState(() => _report = report);
    } on PlatformException catch (error) {
      debugPrint('Process scan: $error');
      if (mounted) {
        setState(() {
          _report = null;
          _failed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final report = _report;
    if (!ProcessScanner.isSupported) {
      return PageScaffold(
        title: strings.processSafety,
        subtitle: strings.processSubtitle,
        child: SecurityCard(
          child: EmptyState(
            icon: AppIcons.monitor,
            title: strings.platformUnavailable,
            message: strings.platformUnavailableText,
          ),
        ),
      );
    }
    return PageScaffold(
      title: strings.processSafety,
      subtitle: strings.processSubtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Summary(
            report: report,
            busy: _busy,
            strings: strings,
            onScan: _scan,
          ),
          const SizedBox(height: GuardianSpace.lg),
          if (_failed)
            ErrorState(
              message: strings.processReadError,
              retryLabel: strings.retry,
              onRetry: _scan,
            )
          else if (_busy && report == null)
            LoadingState(label: strings.loading, count: 4, height: 48)
          else if (report != null)
            Reveal(
              child: ProcessTable(
                processes: report.processes,
                strings: strings,
              ),
            )
          else
            WhatIsChecked(
              strings: strings,
              texts: [
                for (final reason in ProcessReason.values)
                  strings.processReason(reason),
              ],
              icons: const [
                AppIcons.folderOpen,
                AppIcons.appWindow,
                AppIcons.fileWarning,
              ],
            ),
        ],
      ),
    );
  }
}

/// The answer in words and the three numbers behind it.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.report,
    required this.busy,
    required this.strings,
    required this.onScan,
  });

  final ProcessScanReport? report;
  final bool busy;
  final AppStrings strings;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final report = this.report;
    final suspicious = report?.suspicious.length ?? 0;
    final (state, title, text) = busy
        ? (ShieldState.scanning, strings.checkProcesses, strings.loading)
        : report == null
        ? (ShieldState.idle, strings.processIdle, strings.processIdleText)
        : suspicious == 0
        ? (ShieldState.safe, strings.processClean, strings.processCleanText)
        : (
            ShieldState.warning,
            strings.processesFound(suspicious),
            strings.processReviewAdvice,
          );
    final button = PrimaryButton(
      label: report == null ? strings.checkProcesses : strings.repeatCheck,
      icon: report == null ? AppIcons.scanSearch : AppIcons.refreshCw,
      busy: busy,
      onPressed: onScan,
    );
    return SecurityCard(
      padding: EdgeInsets.zero,
      tone: report == null || busy
          ? null
          : suspicious == 0
          ? Tone.success
          : Tone.warning,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(GuardianSpace.xl),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final words = Row(
                  children: [
                    ShieldEmblem(state: state, size: 76),
                    const SizedBox(width: GuardianSpace.xl),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: context.text.headlineSmall),
                            const SizedBox(height: GuardianSpace.xs),
                            Text(
                              text,
                              style: context.text.bodyMedium?.copyWith(
                                color: context.palette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
                if (constraints.maxWidth < 640) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      words,
                      const SizedBox(height: GuardianSpace.lg),
                      button,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: words),
                    const SizedBox(width: GuardianSpace.xl),
                    button,
                  ],
                );
              },
            ),
          ),
          if (report != null) ...[
            const Divider(),
            CellGrid(
              minimumWidth: 200,
              maximumColumns: 3,
              children: [
                MetricCard(
                  icon: AppIcons.cpu,
                  label: strings.processesChecked,
                  value: report.checked,
                ),
                MetricCard(
                  icon: AppIcons.shieldAlert,
                  label: strings.processesSuspicious,
                  value: suspicious,
                  tone: suspicious == 0 ? Tone.success : Tone.warning,
                ),
                MetricCard(
                  icon: AppIcons.eyeOff,
                  label: strings.processesHidden,
                  value: report.unreadable,
                ),
              ],
            ),
          ],
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GuardianSpace.xl,
              vertical: GuardianSpace.md,
            ),
            child: Row(
              children: [
                Expanded(child: PrivacyNote(strings.processDisclosure)),
                if (report != null)
                  Padding(
                    padding: const EdgeInsets.only(left: GuardianSpace.lg),
                    child: Text(
                      strings.updatedAt(report.finishedAt),
                      style: context.text.labelSmall,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
