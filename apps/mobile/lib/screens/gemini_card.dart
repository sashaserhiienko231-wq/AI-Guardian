import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/gemini.dart';
import '../app/providers.dart';
import '../app/strings.dart';

/// Tests Gemini with real questions and shows exactly what came back.
class GeminiCard extends ConsumerWidget {
  const GeminiCard({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(serverProvider).isConfigured;
    final state = ref.watch(geminiProvider);
    return SettingsSection(
      title: strings.geminiTitle,
      icon: AppIcons.sparkles,
      subtitle: strings.geminiText,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!configured)
              NotificationCard(
                icon: AppIcons.server,
                message: strings.geminiNeedsServer,
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: PrimaryButton(
                  label: state.checking
                      ? strings.geminiChecking
                      : strings.geminiCheck,
                  icon: AppIcons.zap,
                  busy: state.checking,
                  onPressed: ref.read(geminiProvider.notifier).check,
                ),
              ),
            if (state.report case final report?)
              Padding(
                padding: const EdgeInsets.only(top: GuardianSpace.lg),
                child: Reveal(
                  child: _Report(report: report, strings: strings),
                ),
              ),
            if (state.error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: GuardianSpace.lg),
                child: Semantics(
                  liveRegion: true,
                  child: NotificationCard(
                    icon: AppIcons.circleAlert,
                    tone: Tone.danger,
                    message: assistantError(error, strings),
                  ),
                ),
              ),
            if (state.lastSuccess case final time?)
              Padding(
                padding: const EdgeInsets.only(top: GuardianSpace.md),
                child: Text(
                  '${strings.lastSuccess}: ${strings.dateTime(time)}',
                  style: context.text.labelSmall,
                ),
              ),
            const SizedBox(height: GuardianSpace.md),
            Text(strings.geminiFreeTier, style: context.text.labelSmall),
          ],
        ),
      ],
    );
  }
}

class _Report extends StatelessWidget {
  const _Report({required this.report, required this.strings});

  final GeminiReport report;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final reason = report.errorCode == null
        ? null
        : strings.aiError(report.errorCode!) ?? strings.serverError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: NotificationCard(
            icon: report.ok ? AppIcons.circleCheck : AppIcons.circleAlert,
            tone: report.ok ? Tone.success : Tone.danger,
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
        const SizedBox(height: GuardianSpace.md),
        for (final check in report.checks)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Icon(
                  check.ok ? AppIcons.circleCheck : AppIcons.circleX,
                  size: 16,
                  color: (check.ok ? Tone.success : Tone.danger).of(context),
                ),
                const SizedBox(width: GuardianSpace.md),
                Expanded(
                  child: Text(
                    strings.geminiCheckName(check.id),
                    style: context.text.bodyMedium,
                  ),
                ),
                if (check.latency case final latency?)
                  Text(
                    strings.milliseconds(latency),
                    style: context.text.labelMedium?.digits,
                  ),
              ],
            ),
          ),
        if (report.answers.isNotEmpty) ...[
          const SizedBox(height: GuardianSpace.sm),
          Disclosure(
            title: strings.geminiAnswers,
            icon: AppIcons.messagesSquare,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in report.answers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: GuardianSpace.md),
                    child: InsetPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(item.question, style: context.text.titleSmall),
                          const SizedBox(height: GuardianSpace.xs),
                          SelectableText(
                            item.answer,
                            minLines: 1,
                            maxLines: 8,
                            style: context.text.bodyMedium?.copyWith(
                              color: context.palette.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
