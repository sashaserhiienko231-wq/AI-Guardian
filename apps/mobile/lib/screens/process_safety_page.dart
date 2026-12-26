import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/emblem.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/process_scanner.dart';
import 'scanner_pages.dart';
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
    final palette = context.palette;
    final report = _report;
    if (!ProcessScanner.isSupported) {
      return PageScaffold(
        title: strings.processSafety,
        subtitle: strings.processSubtitle,
        child: SurfaceCard(
          child: EmptyState(
            icon: Icons.desktop_windows_outlined,
            title: strings.platformUnavailable,
            message: strings.platformUnavailableText,
          ),
        ),
      );
    }
    final (state, title, text) = _busy
        ? (ShieldState.scanning, strings.checkProcesses, strings.loading)
        : report == null
        ? (ShieldState.idle, strings.processIdle, strings.processIdleText)
        : report.findings.isEmpty
        ? (ShieldState.safe, strings.processClean, strings.processCleanText)
        : (
            ShieldState.warning,
            strings.processesFound(report.findings.length),
            strings.processReviewAdvice,
          );
    return PageScaffold(
      title: strings.processSafety,
      subtitle: strings.processSubtitle,
      maxWidth: 960,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurfaceCard(
            accent: report == null || _busy
                ? null
                : report.findings.isEmpty
                ? palette.success
                : palette.warning,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ShieldEmblem(state: state, size: 112),
                    const SizedBox(width: GuardianSpace.md),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: context.text.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: GuardianSpace.xs),
                            Text(
                              text,
                              style: context.text.bodyMedium?.copyWith(
                                color: palette.muted,
                              ),
                            ),
                            if (report != null && !_busy)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  strings.processTotals(
                                    report.checked,
                                    report.unreadable,
                                  ),
                                  style: context.text.bodySmall?.copyWith(
                                    color: palette.muted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: GuardianSpace.md),
                PrimaryButton(
                  label: strings.runProcessCheck,
                  icon: Icons.play_arrow_rounded,
                  busy: _busy,
                  onPressed: _scan,
                ),
                const SizedBox(height: 12),
                PrivacyNote(strings.processDisclosure),
              ],
            ),
          ),
          if (_failed)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: ErrorPanel(
                message: strings.processReadError,
                retryLabel: strings.retry,
                onRetry: _scan,
              ),
            ),
          if (report != null && !_busy)
            for (final (index, finding) in report.findings.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Reveal(
                  key: ValueKey('${finding.processId}${finding.path}'),
                  order: index,
                  child: _FindingCard(finding: finding, strings: strings),
                ),
              ),
        ],
      ),
    );
  }
}

class _FindingCard extends StatelessWidget {
  const _FindingCard({required this.finding, required this.strings});

  final ProcessFinding finding;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SurfaceCard(
      padding: const EdgeInsets.all(GuardianSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(Icons.memory_outlined, color: palette.warning),
          const SizedBox(width: GuardianSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${finding.name} · PID ${finding.processId}',
                  style: context.text.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                SelectableText(
                  finding.path,
                  style: context.text.bodySmall?.copyWith(color: palette.muted),
                ),
                const SizedBox(height: GuardianSpace.sm),
                for (final reason in finding.reasons)
                  Text(
                    strings.processReason(reason),
                    style: context.text.bodyMedium,
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: strings.copyPath,
            onPressed: () => copyText(context, finding.path, strings.copied),
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
        ],
      ),
    );
  }
}
