import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/scan_report.dart';
import '../services/security_engine.dart';

extension RiskAppearance on RiskLevel {
  Tone get tone => switch (this) {
    RiskLevel.unknown => Tone.neutral,
    RiskLevel.low => Tone.success,
    RiskLevel.elevated => Tone.warning,
    RiskLevel.high => Tone.danger,
  };

  IconData get icon => switch (this) {
    RiskLevel.unknown => AppIcons.shieldQuestionMark,
    RiskLevel.low => AppIcons.shieldCheck,
    RiskLevel.elevated => AppIcons.shieldAlert,
    RiskLevel.high => AppIcons.shieldX,
  };

  ShieldState get shield => switch (this) {
    RiskLevel.unknown => ShieldState.unknown,
    RiskLevel.low => ShieldState.safe,
    RiskLevel.elevated => ShieldState.warning,
    RiskLevel.high => ShieldState.danger,
  };

  /// Filled steps of a [ThreatIndicator].
  int steps(int score) => switch (this) {
    RiskLevel.unknown => 0,
    RiskLevel.low => 1,
    RiskLevel.elevated => 2,
    RiskLevel.high => score >= 65 ? 4 : 3,
  };
}

extension KindAppearance on ScanKind {
  IconData get icon => switch (this) {
    ScanKind.url => AppIcons.link2,
    ScanKind.email => AppIcons.mail,
    ScanKind.qr => AppIcons.qrCode,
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
  if (context.mounted) showNotice(context, confirmation, icon: AppIcons.check);
}

/// What a page looks for, in words for everybody.
class WhatIsChecked extends StatelessWidget {
  const WhatIsChecked({
    super.key,
    required this.strings,
    required this.texts,
    required this.icons,
  });

  final AppStrings strings;
  final List<String> texts;
  final List<IconData> icons;

  @override
  Widget build(BuildContext context) => SecurityCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GuardianSpace.xl,
            GuardianSpace.lg,
            GuardianSpace.xl,
            GuardianSpace.md,
          ),
          child: SectionHeader(strings.howItWorks),
        ),
        const Divider(),
        CellGrid(
          minimumWidth: 210,
          maximumColumns: 4,
          children: [
            for (final (index, text) in texts.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: GuardianSpace.xl,
                  vertical: GuardianSpace.lg,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icons[index], size: 18, color: context.palette.accent),
                    const SizedBox(width: GuardianSpace.md),
                    Expanded(child: Text(text, style: context.text.bodySmall)),
                  ],
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

/// An icon, a statement and its explanation: a sign, a step or a fact.
class ExplainedLine extends StatelessWidget {
  const ExplainedLine({
    super.key,
    required this.icon,
    required this.title,
    this.text,
    this.tone,
  });

  final IconData icon;
  final String title;
  final String? text;

  /// Quiet grey when the line carries no meaning of its own.
  final Tone? tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            icon,
            size: 17,
            color: tone?.of(context) ?? context.palette.faint,
          ),
        ),
        const SizedBox(width: GuardianSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: text == null
                    ? context.text.bodyMedium
                    : context.text.titleSmall,
              ),
              if (text != null)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(text!, style: context.text.bodySmall),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Explains a long wait: a server on the internet sleeps while nobody uses it.
class SlowServerHint extends ConsumerWidget {
  const SlowServerHint({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(apiProvider).isNear) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(seconds: 4),
      curve: const Interval(0.9, 1),
      builder: (context, shown, child) => shown == 0
          ? const SizedBox.shrink()
          : Opacity(opacity: shown, child: child),
      child: Padding(
        padding: const EdgeInsets.only(top: GuardianSpace.sm),
        child: Text(
          ref.watch(stringsProvider).slowServer,
          style: context.text.bodySmall,
        ),
      ),
    );
  }
}

/// Explains in one line where the entered data goes.
class PrivacyNote extends StatelessWidget {
  const PrivacyNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(AppIcons.lock, size: 14, color: context.palette.faint),
      ),
      const SizedBox(width: GuardianSpace.sm),
      Expanded(child: Text(text, style: context.text.bodySmall)),
    ],
  );
}

/// The name and the explanation of a sign in the language of the person.
({String title, String? text}) describeFinding(
  Finding finding,
  SecurityEngine engine,
  AppStrings strings,
) => (
  title:
      engine.indicatorTitle(finding.code, ukrainian: strings.uk) ??
      finding.title ??
      finding.code,
  text:
      engine.indicatorExplanation(finding.code, ukrainian: strings.uk) ??
      finding.explanation,
);

/// The result in one or two words, always with its icon.
class RiskBadge extends StatelessWidget {
  const RiskBadge({super.key, required this.entry, required this.strings});

  final HistoryEntry entry;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => StatusBadge(
    label: strings.riskLabel(entry.category),
    tone: entry.level.tone,
    icon: entry.level.icon,
  );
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
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(GuardianRadius.medium),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        vertical: 9,
        horizontal: GuardianSpace.sm,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final roomy = constraints.maxWidth >= 380;
          final badge = RiskBadge(entry: entry, strings: strings);
          return Row(
            children: [
              IconTile(entry.kind.icon, tone: entry.level.tone),
              const SizedBox(width: GuardianSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.targetLabel(entry.kind, entry.target),
                      // The end of an address tells whose it is.
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleSmall,
                    ),
                    Text(
                      '${strings.kind(entry.kind)} · '
                      '${strings.dateTime(entry.createdAt)}',
                      style: context.text.labelSmall,
                    ),
                    if (!roomy) ...[const SizedBox(height: 6), badge],
                  ],
                ),
              ),
              if (roomy) ...[const SizedBox(width: GuardianSpace.md), badge],
              ?trailing,
            ],
          );
        },
      ),
    ),
  );
}

/// Everything that is known about a saved check.
Future<void> showHistoryDetails(
  BuildContext context,
  HistoryEntry entry,
  AppStrings strings,
  SecurityEngine engine,
) => showGuardianPanel<void>(
  context,
  title: strings.scanDetails,
  closeLabel: strings.close,
  builder: (context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          ShieldEmblem(state: entry.level.shield, size: 56),
          const SizedBox(width: GuardianSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.riskLabel(entry.category),
                  style: context.text.titleLarge?.copyWith(
                    color: entry.level.tone.of(context),
                  ),
                ),
                SelectableText(
                  strings.targetLabel(entry.kind, entry.target),
                  style: entry.kind == ScanKind.url
                      ? context.text.bodyMedium?.mono
                      : context.text.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: GuardianSpace.lg),
      RiskScoreIndicator(
        value: entry.score,
        tone: entry.level.tone,
        label: strings.riskScore,
        start: strings.levelLow,
        end: strings.levelHigh,
      ),
      const SizedBox(height: GuardianSpace.lg),
      InsetPanel(
        child: Column(
          children: [
            FactRow(label: strings.scanType, value: strings.kind(entry.kind)),
            FactRow(
              label: strings.checkedAt,
              value: strings.dateTime(entry.createdAt),
            ),
          ],
        ),
      ),
      const SizedBox(height: GuardianSpace.lg),
      SectionHeader(strings.findingsTitle),
      const SizedBox(height: GuardianSpace.xs),
      if (entry.findings.isEmpty)
        ExplainedLine(icon: AppIcons.circleCheck, title: strings.noFindings),
      for (final finding in entry.findings)
        if (describeFinding(finding, engine, strings) case (
          :final title,
          :final text,
        ))
          ExplainedLine(
            icon: AppIcons.flag,
            tone: entry.level.tone,
            title: title,
            text: text,
          ),
    ],
  ),
);
