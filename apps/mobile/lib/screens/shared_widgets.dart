import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/design_system.dart';
import '../app/emblem.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/scan_report.dart';
import '../services/security_engine.dart';

extension RiskAppearance on RiskLevel {
  Color color(BuildContext context) => switch (this) {
    RiskLevel.unknown => context.palette.info,
    RiskLevel.low => context.palette.success,
    RiskLevel.elevated => context.palette.warning,
    RiskLevel.high => context.palette.danger,
  };

  IconData get icon => switch (this) {
    RiskLevel.unknown => Icons.help_outline_rounded,
    RiskLevel.low => Icons.verified_user_outlined,
    RiskLevel.elevated => Icons.error_outline_rounded,
    RiskLevel.high => Icons.gpp_bad_outlined,
  };

  ShieldState get shield => switch (this) {
    RiskLevel.unknown => ShieldState.unknown,
    RiskLevel.low => ShieldState.safe,
    RiskLevel.elevated => ShieldState.warning,
    RiskLevel.high => ShieldState.danger,
  };
}

extension KindAppearance on ScanKind {
  IconData get icon => switch (this) {
    ScanKind.url => Icons.link_rounded,
    ScanKind.email => Icons.mark_email_unread_outlined,
    ScanKind.qr => Icons.qr_code_2_rounded,
  };
}

/// Reads the clipboard and explains why there is nothing to paste.
Future<String?> readClipboardText(
  BuildContext context,
  AppStrings strings,
) async {
  try {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (text != null && text.isNotEmpty) return text;
    if (context.mounted) showNotice(context, strings.clipboardEmpty);
  } on PlatformException {
    if (context.mounted) showNotice(context, strings.clipboardReadError);
  }
  return null;
}

Future<void> copyText(
  BuildContext context,
  String text,
  String confirmation,
) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    showNotice(context, confirmation, icon: Icons.check_rounded);
  }
}

/// Two columns on a wide window, one below the other on a narrow one.
class SplitLayout extends StatelessWidget {
  const SplitLayout({
    super.key,
    required this.main,
    required this.side,
    this.sideWidth,
  });

  final Widget main;
  final Widget side;

  /// Fixed width of the second column; equal columns when null.
  final double? sideWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 20.0;
      if (constraints.maxWidth < 900) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            main,
            const SizedBox(height: gap),
            side,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: main),
          const SizedBox(width: gap),
          if (sideWidth == null)
            Expanded(child: side)
          else
            SizedBox(width: sideWidth, child: side),
        ],
      );
    },
  );
}

/// The real stages of a running check.
///
/// The rules on the device finish before the first frame, so this card is
/// visible only while the server is working.
class ScanProgressCard extends StatelessWidget {
  const ScanProgressCard({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    accent: context.palette.cyan,
    child: Semantics(
      liveRegion: true,
      child: Column(
        children: [
          Row(
            children: [
              const ShieldEmblem(state: ShieldState.scanning, size: 92),
              const SizedBox(width: GuardianSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Stage(label: strings.rulesRunning, done: true),
                    const SizedBox(height: GuardianSpace.sm),
                    _Stage(label: strings.serverRunning, done: false),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: GuardianSpace.md),
          LinearProgressIndicator(borderRadius: BorderRadius.circular(4)),
        ],
      ),
    ),
  );
}

class _Stage extends StatelessWidget {
  const _Stage({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (done)
        Icon(
          Icons.check_circle_rounded,
          size: 20,
          color: context.palette.success,
        )
      else
        const BusyIndicator(size: 20),
      const SizedBox(width: 10),
      Expanded(child: Text(label, style: context.text.bodyMedium)),
    ],
  );
}

class ScanResultCard extends ConsumerWidget {
  const ScanResultCard({super.key, required this.report, this.link});

  final ScanReport report;

  /// The checked address, when the result is about one that can be opened.
  final String? link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final engine = ref.watch(securityEngineProvider);
    final palette = context.palette;
    final color = report.level.color(context);
    final reason = report.reasonCode;
    final onServer = report.engine == ScanEngine.server;
    final actions = [
      for (final (index, code) in report.actionCodes.indexed)
        engine.actionText(code, ukrainian: strings.uk) ??
            report.serverActions.elementAtOrNull(index) ??
            code,
    ];

    return Semantics(
      liveRegion: true,
      container: true,
      child: SurfaceCard(
        accent: color,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Verdict(report: report, strings: strings),
            if (report.serverProblem != null) ...[
              const SizedBox(height: GuardianSpace.md),
              NoticePanel(
                icon: Icons.cloud_off_rounded,
                color: palette.warning,
                message: strings.serverFallback(
                  friendlyApiError(report.serverProblem!, strings),
                ),
              ),
            ],
            const SizedBox(height: GuardianSpace.lg),
            SectionHeading(strings.findingsTitle),
            const SizedBox(height: GuardianSpace.sm),
            if (report.findings.isEmpty)
              _Line(
                icon: Icons.check_circle_outline_rounded,
                color: palette.muted,
                title: strings.noFindings,
              )
            else
              for (final (index, finding) in report.findings.indexed)
                Reveal(
                  order: index + 2,
                  child: _Line(
                    icon: Icons.flag_outlined,
                    color: color,
                    title:
                        engine.indicatorTitle(
                          finding.code,
                          ukrainian: strings.uk,
                        ) ??
                        finding.title ??
                        finding.code,
                    text:
                        engine.indicatorExplanation(
                          finding.code,
                          ukrainian: strings.uk,
                        ) ??
                        finding.explanation,
                  ),
                ),
            if (reason != null)
              if (engine.errorText(reason, ukrainian: strings.uk)
                  case final text?)
                _Line(
                  icon: Icons.info_outline_rounded,
                  color: palette.muted,
                  title: text,
                ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: GuardianSpace.md),
              SectionHeading(strings.recommendedActions),
              const SizedBox(height: GuardianSpace.sm),
              for (final (index, action) in actions.indexed)
                Reveal(
                  order: report.findings.length + index + 3,
                  child: _Line(
                    icon: Icons.arrow_forward_rounded,
                    color: palette.blue,
                    title: action,
                    strong: false,
                  ),
                ),
            ],
            const SizedBox(height: GuardianSpace.md),
            Wrap(
              spacing: GuardianSpace.sm,
              runSpacing: GuardianSpace.sm,
              children: [
                StatusBadge(
                  label: onServer
                      ? strings.checkedOnServer
                      : strings.checkedOnDevice,
                  color: palette.info,
                  icon: onServer
                      ? Icons.cloud_done_outlined
                      : Icons.devices_rounded,
                ),
                for (final MapEntry(:key, :value) in report.checks.entries)
                  StatusBadge(
                    label:
                        '${strings.checkName(key)}: ${strings.checkState(value)}',
                    color: switch (value) {
                      'completed' || 'resolved' || 'clean' => palette.success,
                      'unsafe' || 'unresolved' => palette.danger,
                      'timeout' || 'unavailable' => palette.warning,
                      _ => palette.muted,
                    },
                  ),
              ],
            ),
            if (report.estimate case final estimate?) ...[
              const SizedBox(height: GuardianSpace.md),
              Text(
                strings.modelText((estimate.phishingProbability * 100).round()),
                style: context.text.bodySmall?.copyWith(color: palette.muted),
              ),
            ],
            const SizedBox(height: GuardianSpace.md),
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final roomy = constraints.maxWidth >= 470;
      final color = report.level.color(context);
      final target = report.target.isEmpty
          ? null
          : strings.targetLabel(report.kind, report.target);
      return Row(
        children: [
          ShieldEmblem(state: report.level.shield, size: roomy ? 104 : 80),
          SizedBox(width: roomy ? GuardianSpace.md : GuardianSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.riskLabel(report.category),
                  style: context.text.titleLarge?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (target != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: SelectableText(
                      target,
                      maxLines: 2,
                      style: context.text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const SizedBox(height: GuardianSpace.xs),
                Text(
                  strings.verdictText(report.level),
                  style: context.text.bodyMedium?.copyWith(
                    color: context.palette.muted,
                  ),
                ),
                if (!roomy)
                  Padding(
                    padding: const EdgeInsets.only(top: GuardianSpace.xs),
                    child: Text(
                      '${strings.riskScore}: ${report.score}/100',
                      style: context.text.labelLarge,
                    ),
                  ),
              ],
            ),
          ),
          if (roomy) ...[
            const SizedBox(width: GuardianSpace.md),
            ScoreRing(
              value: report.score,
              color: color,
              size: 104,
              caption: strings.riskScore,
            ),
          ],
        ],
      );
    },
  );
}

class _Line extends StatelessWidget {
  const _Line({
    required this.icon,
    required this.color,
    required this.title,
    this.text,
    this.strong = true,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? text;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 19, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: context.text.bodyMedium?.copyWith(
                  fontWeight: strong && text != null ? FontWeight.w600 : null,
                ),
              ),
              if (text != null)
                Text(
                  text!,
                  style: context.text.bodyMedium?.copyWith(
                    color: context.palette.muted,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(risky ? strings.riskyLinkText : strings.unknownLinkText),
            const SizedBox(height: GuardianSpace.md),
            Text(
              report.target,
              style: const TextStyle(fontWeight: FontWeight.w700),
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
      showNotice(
        context,
        strings.couldNotOpenLink,
        icon: Icons.error_outline_rounded,
      );
    }
  }

  String _report(SecurityEngine engine) => [
    'AI Guardian: ${strings.riskLabel(report.category)}, '
        '${strings.riskScore.toLowerCase()} ${report.score}/100',
    if (report.target.isNotEmpty)
      strings.targetLabel(report.kind, report.target),
    for (final finding in report.findings)
      '• ${engine.indicatorTitle(finding.code, ukrainian: strings.uk) ?? finding.title ?? finding.code}',
  ].join('\n');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uri = _uri;
    final dangerous = report.level == RiskLevel.high;
    void open() => _open(context, uri!);
    return Wrap(
      spacing: GuardianSpace.sm,
      runSpacing: GuardianSpace.sm,
      children: [
        if (uri != null)
          dangerous
              ? TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: context.palette.danger,
                  ),
                  onPressed: open,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: Text(strings.openAnyway),
                )
              : OutlinedButton.icon(
                  onPressed: open,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: Text(strings.openLink),
                ),
        TextButton.icon(
          onPressed: () => copyText(
            context,
            _report(ref.read(securityEngineProvider)),
            strings.copied,
          ),
          icon: const Icon(Icons.copy_rounded, size: 18),
          label: Text(strings.copyReport),
        ),
      ],
    );
  }
}

/// One saved check in a list.
class HistoryTile extends StatelessWidget {
  const HistoryTile({
    super.key,
    required this.entry,
    required this.strings,
    this.onTap,
    this.trailing,
  });

  final HistoryEntry entry;
  final AppStrings strings;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final color = entry.level.color(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(GuardianRadius.small),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final roomy = constraints.maxWidth >= 420;
            final badge = StatusBadge(
              label: strings.riskLabel(entry.category),
              color: color,
              icon: entry.level.icon,
            );
            return Row(
              children: [
                IconTile(entry.kind.icon, color: color, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.targetLabel(entry.kind, entry.target),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodyLarge?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${strings.kind(entry.kind)} · '
                        '${strings.dateTime(entry.createdAt)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(
                          color: context.palette.muted,
                        ),
                      ),
                      if (!roomy) ...[const SizedBox(height: 6), badge],
                    ],
                  ),
                ),
                if (roomy) ...[const SizedBox(width: 12), badge],
                ?trailing,
              ],
            );
          },
        ),
      ),
    );
  }
}

Future<void> showHistoryDetails(
  BuildContext context,
  HistoryEntry entry,
  AppStrings strings,
  SecurityEngine engine,
) => showGuardianPanel<void>(
  context,
  title: strings.scanDetails,
  closeLabel: strings.close,
  builder: (context) {
    final color = entry.level.color(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ShieldEmblem(state: entry.level.shield, size: 88),
            const SizedBox(width: GuardianSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.riskLabel(entry.category),
                    style: context.text.titleLarge?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SelectableText(
                    strings.targetLabel(entry.kind, entry.target),
                    style: context.text.bodyLarge,
                  ),
                  Text(
                    '${strings.riskScore}: ${entry.score}/100 · '
                    '${strings.dateTime(entry.createdAt)}',
                    style: context.text.bodyMedium?.copyWith(
                      color: context.palette.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        SectionHeading(strings.findingsTitle),
        const SizedBox(height: GuardianSpace.xs),
        if (entry.findings.isEmpty)
          _Line(
            icon: Icons.check_circle_outline_rounded,
            color: context.palette.muted,
            title: strings.noFindings,
          ),
        for (final finding in entry.findings)
          _Line(
            icon: Icons.flag_outlined,
            color: color,
            title:
                engine.indicatorTitle(finding.code, ukrainian: strings.uk) ??
                finding.title ??
                finding.code,
            text: engine.indicatorExplanation(
              finding.code,
              ukrainian: strings.uk,
            ),
          ),
      ],
    );
  },
);
