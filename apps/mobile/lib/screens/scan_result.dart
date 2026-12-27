import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/scan_report.dart';
import '../services/security_engine.dart';
import 'shared_widgets.dart';

/// The real stages of a running check.
///
/// The rules on the device finish before the first frame, so this card is
/// visible only while the server is working.
class ScanProgressCard extends StatelessWidget {
  const ScanProgressCard({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) => SecurityCard(
    child: Semantics(
      liveRegion: true,
      child: Row(
        children: [
          const ShieldEmblem(state: ShieldState.scanning, size: 72),
          const SizedBox(width: GuardianSpace.xl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.checkRunning, style: context.text.titleMedium),
                const SizedBox(height: GuardianSpace.xs),
                ProgressSteps(
                  steps: [strings.rulesRunning, strings.serverRunning],
                  current: 1,
                ),
                const SlowServerHint(),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// The answer to a check: the verdict first, then the reasons, the advice and
/// who has taken part.
class ScanResultCard extends ConsumerWidget {
  const ScanResultCard({super.key, required this.report, this.link});

  final ScanReport report;

  /// The checked address, when the result is about one that can be opened.
  final String? link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final engine = ref.watch(securityEngineProvider);
    return Semantics(
      liveRegion: true,
      container: true,
      child: SecurityCard(
        tone: report.level.tone,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Verdict(report: report, strings: strings),
            const SizedBox(height: GuardianSpace.lg),
            RiskScoreIndicator(
              value: report.score,
              tone: report.level.tone,
              label: strings.riskScore,
              start: strings.levelLow,
              end: strings.levelHigh,
            ),
            if (report.serverProblem != null) ...[
              const SizedBox(height: GuardianSpace.lg),
              NotificationCard(
                icon: AppIcons.serverOff,
                tone: Tone.warning,
                message: strings.serverFallback(
                  friendlyApiError(report.serverProblem!, strings),
                ),
              ),
            ],
            const SizedBox(height: GuardianSpace.xl),
            LayoutBuilder(
              builder: (context, constraints) {
                final reasons = _Reasons(
                  report: report,
                  engine: engine,
                  strings: strings,
                );
                final advice = _Advice(
                  report: report,
                  engine: engine,
                  strings: strings,
                );
                if (advice.isEmpty) return reasons;
                return constraints.maxWidth < 640
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          reasons,
                          const SizedBox(height: GuardianSpace.lg),
                          advice,
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: reasons),
                          const SizedBox(width: GuardianSpace.xxl),
                          Expanded(child: advice),
                        ],
                      );
              },
            ),
            const SizedBox(height: GuardianSpace.lg),
            const Divider(),
            const SizedBox(height: GuardianSpace.lg),
            _Sources(report: report, strings: strings),
            const SizedBox(height: GuardianSpace.lg),
            _ResultActions(report: report, link: link, strings: strings),
          ],
        ),
      ),
    );
  }
}

class _Verdict extends StatelessWidget {
  const _Verdict({required this.report, required this.strings});

  final ScanReport report;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ShieldEmblem(
        state: report.level.shield,
        size: MediaQuery.sizeOf(context).width < 480 ? 56 : 72,
      ),
      const SizedBox(width: GuardianSpace.lg),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                strings.riskLabel(report.category),
                style: context.text.headlineSmall?.copyWith(
                  color: report.level.tone.of(context),
                ),
              ),
            ),
            if (report.target.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: SelectableText(
                  strings.targetLabel(report.kind, report.target),
                  minLines: 1,
                  maxLines: 2,
                  style: report.kind == ScanKind.url
                      ? context.text.titleSmall?.mono
                      : context.text.titleSmall,
                ),
              ),
            const SizedBox(height: GuardianSpace.xs),
            Text(
              strings.verdictText(report.level),
              style: context.text.bodyMedium?.copyWith(
                color: context.palette.muted,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _Reasons extends StatelessWidget {
  const _Reasons({
    required this.report,
    required this.engine,
    required this.strings,
  });

  final ScanReport report;
  final SecurityEngine engine;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final reason = report.reasonCode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(strings.findingsTitle),
        const SizedBox(height: GuardianSpace.xs),
        if (report.findings.isEmpty)
          ExplainedLine(icon: AppIcons.circleCheck, title: strings.noFindings),
        for (final (index, finding) in report.findings.indexed)
          if (describeFinding(finding, engine, strings) case (
            :final title,
            :final text,
          ))
            Reveal(
              order: index + 1,
              child: ExplainedLine(
                icon: AppIcons.flag,
                tone: report.level.tone,
                title: title,
                text: text,
              ),
            ),
        if (reason != null)
          if (engine.errorText(reason, ukrainian: strings.uk) case final text?)
            ExplainedLine(icon: AppIcons.info, title: text),
      ],
    );
  }
}

class _Advice extends StatelessWidget {
  const _Advice({
    required this.report,
    required this.engine,
    required this.strings,
  });

  final ScanReport report;
  final SecurityEngine engine;
  final AppStrings strings;

  bool get isEmpty => report.actionCodes.isEmpty;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(strings.recommendedActions),
      const SizedBox(height: GuardianSpace.xs),
      for (final (index, code) in report.actionCodes.indexed)
        Reveal(
          order: report.findings.length + index + 1,
          child: ExplainedLine(
            icon: AppIcons.arrowRight,
            tone: Tone.accent,
            title:
                engine.actionText(code, ukrainian: strings.uk) ??
                report.serverActions.elementAtOrNull(index) ??
                code,
          ),
        ),
    ],
  );
}

/// Who has taken part in the check and what each of them said.
class _Sources extends StatelessWidget {
  const _Sources({required this.report, required this.strings});

  final ScanReport report;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final onServer = report.engine == ScanEngine.server;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            StatusBadge(
              label: onServer
                  ? strings.checkedOnServer
                  : strings.checkedOnDevice,
              tone: Tone.accent,
              icon: onServer ? AppIcons.server : AppIcons.monitorSmartphone,
            ),
            for (final MapEntry(:key, :value) in report.checks.entries)
              StatusBadge(
                label:
                    '${strings.checkName(key)}: ${strings.checkState(value)}',
                tone: switch (value) {
                  'completed' || 'resolved' || 'clean' => Tone.success,
                  'unsafe' || 'unresolved' => Tone.danger,
                  'timeout' || 'unavailable' => Tone.warning,
                  _ => Tone.neutral,
                },
              ),
          ],
        ),
        if (report.estimate case final estimate?) ...[
          const SizedBox(height: GuardianSpace.md),
          Text(
            strings.modelText((estimate.phishingProbability * 100).round()),
            style: context.text.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _ResultActions extends ConsumerWidget {
  const _ResultActions({
    required this.report,
    required this.link,
    required this.strings,
  });

  final ScanReport report;
  final String? link;
  final AppStrings strings;

  Uri? get _uri {
    final uri = Uri.tryParse(link?.trim() ?? '');
    return uri != null &&
            {'http', 'https'}.contains(uri.scheme) &&
            uri.host.isNotEmpty
        ? uri
        : null;
  }

  Future<void> _open(BuildContext context, Uri uri) async {
    final level = report.level;
    if (level != RiskLevel.low) {
      final risky = level != RiskLevel.unknown;
      final confirmed = await confirmAction(
        context,
        title: risky ? strings.riskyLinkTitle : strings.unknownLinkTitle,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(risky ? strings.riskyLinkText : strings.unknownLinkText),
            const SizedBox(height: GuardianSpace.md),
            InsetPanel(
              child: Text(report.target, style: context.text.bodyMedium?.mono),
            ),
          ],
        ),
        confirmLabel: strings.openAnyway,
        cancelLabel: strings.cancel,
        destructive: level == RiskLevel.high,
      );
      if (!confirmed) return;
    }
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      opened = false;
    }
    if (!opened && context.mounted) {
      showNotice(context, strings.couldNotOpenLink, icon: AppIcons.circleAlert);
    }
  }

  String _report(SecurityEngine engine) => [
    'AI Guardian: ${strings.riskLabel(report.category)}, '
        '${strings.riskScore.toLowerCase()} ${report.score}/100',
    if (report.target.isNotEmpty)
      strings.targetLabel(report.kind, report.target),
    for (final finding in report.findings)
      '• ${describeFinding(finding, engine, strings).title}',
  ].join('\n');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uri = _uri;
    final dangerous = report.level == RiskLevel.high;
    return Wrap(
      spacing: GuardianSpace.sm,
      runSpacing: GuardianSpace.sm,
      children: [
        SecondaryButton(
          icon: AppIcons.copy,
          label: strings.copyReport,
          onPressed: () => copyText(
            context,
            _report(ref.read(securityEngineProvider)),
            strings.copied,
          ),
        ),
        if (uri != null)
          TextButton.icon(
            style: dangerous
                ? TextButton.styleFrom(foregroundColor: context.palette.danger)
                : null,
            onPressed: () => _open(context, uri),
            icon: const Icon(AppIcons.externalLink),
            label: Text(dangerous ? strings.openAnyway : strings.openLink),
          ),
      ],
    );
  }
}
