import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/gemini.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';

/// Tests Gemini with real questions and shows exactly what came back.
class GeminiCard extends ConsumerWidget {
  const GeminiCard({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final configured = ref.watch(serverProvider).isConfigured;
    final state = ref.watch(geminiProvider);
    final muted = context.text.bodyMedium?.copyWith(color: palette.muted);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(strings.geminiTitle),
          const SizedBox(height: GuardianSpace.xs),
          Text(strings.geminiText, style: muted),
          const SizedBox(height: GuardianSpace.xs),
          Text(
            strings.geminiFreeTier,
            style: context.text.bodySmall?.copyWith(color: palette.muted),
          ),
          const SizedBox(height: GuardianSpace.md),
          if (!configured)
            NoticePanel(
              icon: Icons.dns_outlined,
              color: palette.info,
              message: strings.geminiNeedsServer,
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: PrimaryButton(
                label: state.checking
                    ? strings.geminiChecking
                    : strings.geminiCheck,
                icon: Icons.bolt_rounded,
                busy: state.checking,
                onPressed: ref.read(geminiProvider.notifier).check,
              ),
            ),
          if (state.report case final report?)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.md),
              child: Reveal(
                child: _Report(report: report, strings: strings),
              ),
            ),
          if (state.error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.md),
              child: Semantics(
                liveRegion: true,
                child: NoticePanel(
                  icon: Icons.error_outline_rounded,
                  color: palette.danger,
                  message: assistantError(error, strings),
                ),
              ),
            ),
          if (state.lastSuccess case final time?)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.md),
              child: Text(
                '${strings.lastSuccess}: ${strings.dateTime(time)}',
                style: context.text.bodySmall?.copyWith(color: palette.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _Report extends StatelessWidget {
  const _Report({required this.report, required this.strings});

  final GeminiReport report;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final reason = report.errorCode == null
        ? null
        : strings.aiError(report.errorCode!) ?? strings.serverError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: NoticePanel(
            icon: report.ok
                ? Icons.check_circle_outline_rounded
                : Icons.error_outline_rounded,
            color: report.ok ? palette.success : palette.danger,
            title: report.ok ? strings.geminiWorks : strings.geminiFails,
            message: [
              ?reason,
              if (report.providerMessage.isNotEmpty)
                strings.aiSaid(report.providerMessage),
              if (report.ok && report.activeProvider != 'gemini')
                strings.geminiNotActive,
              if (report.ok) '${strings.geminiModel}: ${report.model}',
              if (report.ok)
                '${strings.geminiTime}: '
                    '${strings.milliseconds(report.latency)}',
              if (report.tokens > 0)
                '${strings.geminiTokens}: ${report.tokens}',
            ].join('\n'),
          ),
        ),
        const SizedBox(height: GuardianSpace.sm),
        for (final check in report.checks)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Icon(
                  check.ok ? Icons.check_rounded : Icons.close_rounded,
                  size: 19,
                  color: check.ok ? palette.success : palette.danger,
                ),
                const SizedBox(width: GuardianSpace.sm),
                Expanded(child: Text(strings.geminiCheckName(check.id))),
                if (check.latency case final latency?)
                  Text(
                    strings.milliseconds(latency),
                    style: context.text.labelMedium?.copyWith(
                      color: palette.muted,
                    ),
                  ),
              ],
            ),
          ),
        if (report.answers.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: GuardianSpace.sm),
              title: Text(strings.geminiAnswers),
              children: [
                for (final item in report.answers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(item.question, style: context.text.labelLarge),
                        const SizedBox(height: 4),
                        SelectableText(
                          item.answer,
                          maxLines: 8,
                          style: context.text.bodyMedium?.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
