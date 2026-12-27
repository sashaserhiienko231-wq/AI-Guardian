import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/mail.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/mail_protection.dart';
import '../services/scan_report.dart';
import 'shared_widgets.dart';

/// The connected mailbox: the account, the figures, what was found and how the
/// check works.
class GmailMailbox extends ConsumerWidget {
  const GmailMailbox({
    super.key,
    required this.status,
    required this.state,
    required this.strings,
    required this.onReconnect,
  });

  final MailStatus status;
  final MailState state;
  final AppStrings strings;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Account(
        status: status,
        state: state,
        strings: strings,
        onReconnect: onReconnect,
      ),
      const SizedBox(height: GuardianSpace.lg),
      SplitLayout(
        primary: _Findings(status: status, state: state, strings: strings),
        secondary: _MailSettings(
          status: status,
          busy: state.busy,
          strings: strings,
        ),
      ),
    ],
  );
}

class _Account extends ConsumerWidget {
  const _Account({
    required this.status,
    required this.state,
    required this.strings,
    required this.onReconnect,
  });

  final MailStatus status;
  final MailState state;
  final AppStrings strings;
  final VoidCallback onReconnect;

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    if (!await confirmAction(
      context,
      title: strings.disconnectGmail,
      content: Text(strings.disconnectGmailText),
      confirmLabel: strings.disconnect,
      cancelLabel: strings.cancel,
    )) {
      return;
    }
    final revoked = await ref.read(mailProvider.notifier).disconnect();
    if (revoked == null || !context.mounted) return;
    showNotice(
      context,
      revoked ? strings.gmailDisconnected : strings.gmailDisconnectedHere,
      icon: AppIcons.unplug,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checking = state.activity == MailActivity.checking;
    final account = Row(
      children: [
        const IconTile(AppIcons.mailCheck, size: 42),
        const SizedBox(width: GuardianSpace.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(strings.mailTitle, style: context.text.titleMedium),
              ),
              const SizedBox(height: 3),
              Wrap(
                spacing: GuardianSpace.sm,
                runSpacing: GuardianSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    status.email,
                    style: context.text.bodyMedium?.copyWith(
                      color: context.palette.muted,
                    ),
                  ),
                  StatusBadge(
                    label: status.active
                        ? strings.mailActive
                        : strings.mailExpired,
                    tone: status.active ? Tone.success : Tone.danger,
                    icon: status.active
                        ? AppIcons.circleCheck
                        : AppIcons.circleAlert,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    final actions = Wrap(
      spacing: GuardianSpace.sm,
      runSpacing: GuardianSpace.sm,
      children: [
        if (status.active)
          PrimaryButton(
            label: checking ? strings.mailChecking : strings.checkMail,
            icon: AppIcons.refreshCw,
            busy: checking,
            onPressed: state.busy
                ? null
                : ref.read(mailProvider.notifier).check,
          )
        else
          PrimaryButton(
            label: strings.reconnectGmail,
            icon: AppIcons.logIn,
            onPressed: onReconnect,
          ),
        SecondaryButton(
          onPressed: state.busy ? null : () => _disconnect(context, ref),
          icon: AppIcons.unplug,
          label: strings.disconnectGmail,
        ),
      ],
    );
    MetricCard figure(IconData icon, String label, int value, Tone tone) =>
        MetricCard(
          icon: icon,
          label: label,
          value: value,
          tone: value == 0 ? Tone.neutral : tone,
          format: strings.number,
        );
    return SecurityCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(GuardianSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) => constraints.maxWidth < 720
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            account,
                            const SizedBox(height: GuardianSpace.lg),
                            actions,
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: account),
                            const SizedBox(width: GuardianSpace.lg),
                            actions,
                          ],
                        ),
                ),
                // A failed check must not look like a mailbox without threats.
                if (status.lastError.isNotEmpty && state.error == null)
                  Padding(
                    padding: const EdgeInsets.only(top: GuardianSpace.lg),
                    child: NotificationCard(
                      tone: Tone.warning,
                      message:
                          strings.mailProblem(status.lastError) ??
                          strings.serverError,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(),
          CellGrid(
            minimumWidth: 170,
            maximumColumns: 4,
            minimumColumns: 2,
            children: [
              figure(
                AppIcons.mailOpen,
                strings.mailChecked,
                status.checked,
                Tone.accent,
              ),
              figure(
                AppIcons.shieldX,
                strings.mailThreats,
                status.threats,
                Tone.danger,
              ),
              figure(
                AppIcons.shieldAlert,
                strings.mailSuspicious,
                status.suspicious,
                Tone.warning,
              ),
              MetricCard(
                icon: AppIcons.clock,
                label: strings.mailLastCheck,
                text: status.lastCheck == null
                    ? strings.mailNeverChecked
                    : strings.dateTime(status.lastCheck!),
                tone: Tone.neutral,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MailSettings extends ConsumerWidget {
  const _MailSettings({
    required this.status,
    required this.busy,
    required this.strings,
  });

  final MailStatus status;
  final bool busy;
  final AppStrings strings;

  Future<void> _setConsent(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    if (value &&
        !await confirmAction(
          context,
          title: strings.mailAiTitle,
          content: Text(strings.mailAiConsent),
          confirmLabel: strings.allow,
          cancelLabel: strings.cancel,
          icon: AppIcons.sparkles,
          destructive: false,
        )) {
      return;
    }
    await ref.read(mailProvider.notifier).change(aiConsent: value);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(mailProvider.notifier);
    return SecurityCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(strings.mailSettings, icon: AppIcons.settings2),
          const SizedBox(height: GuardianSpace.sm),
          AppSwitchRow(
            title: strings.mailAuto,
            subtitle: strings.mailAutoText,
            value: status.autoCheck,
            onChanged: busy
                ? null
                : (value) => controller.change(autoCheck: value),
          ),
          if (status.autoCheck) ...[
            const SizedBox(height: GuardianSpace.sm),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: GuardianSpace.md,
              runSpacing: GuardianSpace.sm,
              children: [
                Text(strings.mailInterval, style: context.text.titleSmall),
                AppDropdown<int>(
                  value: status.interval,
                  label: strings.mailInterval,
                  items: {
                    for (final minutes in {
                      ...status.intervals,
                      status.interval,
                    })
                      minutes: strings.everyMinutes(minutes),
                  },
                  onChanged: busy
                      ? null
                      : (value) => controller.change(interval: value),
                ),
              ],
            ),
            const SizedBox(height: GuardianSpace.sm),
            const Divider(),
            MailNotificationsSwitch(strings: strings),
          ],
          const Divider(),
          AppSwitchRow(
            title: strings.mailAi,
            subtitle: status.aiAvailable
                ? strings.mailAiText
                : strings.mailAiMissing,
            value: status.aiConsent,
            onChanged: busy || !(status.aiAvailable || status.aiConsent)
                ? null
                : (value) => _setConsent(context, ref, value),
          ),
        ],
      ),
    );
  }
}

class _Findings extends ConsumerWidget {
  const _Findings({
    required this.status,
    required this.state,
    required this.strings,
  });

  final MailStatus status;
  final MailState state;
  final AppStrings strings;

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    if (await confirmAction(
      context,
      title: strings.clearMailFindings,
      content: Text(strings.clearMailFindingsText),
      confirmLabel: strings.delete,
      cancelLabel: strings.cancel,
    )) {
      await ref.read(mailProvider.notifier).clear();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => SecurityCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          strings.mailFindings,
          icon: AppIcons.mailWarning,
          trailing: state.findings.isEmpty
              ? null
              : AppIconButton(
                  tooltip: strings.clearMailFindings,
                  onPressed: state.busy ? null : () => _clear(context, ref),
                  icon: AppIcons.trash2,
                ),
        ),
        const SizedBox(height: GuardianSpace.md),
        if (state.findings.isEmpty)
          EmptyState(
            compact: true,
            icon: status.checked == 0
                ? AppIcons.mailSearch
                : AppIcons.shieldCheck,
            tone: status.checked == 0 ? Tone.neutral : Tone.success,
            title: status.checked == 0
                ? strings.mailNeverChecked
                : strings.mailClean,
            message: status.checked == 0
                ? strings.mailNothingChecked
                : strings.mailNothingFound,
          )
        else
          for (final (index, finding) in state.findings.indexed) ...[
            if (index > 0) const SizedBox(height: GuardianSpace.sm),
            Reveal(
              key: ValueKey(finding.id),
              order: index,
              child: _Finding(
                finding: finding,
                strings: strings,
                consent: status.aiConsent && status.aiAvailable,
                working: state.explaining.contains(finding.id),
              ),
            ),
          ],
      ],
    ),
  );
}

/// One message in the list. Its signs and the explanation open on demand.
class _Finding extends ConsumerWidget {
  const _Finding({
    required this.finding,
    required this.strings,
    required this.consent,
    required this.working,
  });

  final MailFinding finding;
  final AppStrings strings;
  final bool consent;
  final bool working;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = finding.isThreat ? RiskLevel.high : RiskLevel.elevated;
    final tone = level.tone;
    final risk = '${strings.level(level)} · ${finding.score}/100';
    return SecurityCard(
      color: context.palette.background,
      padding: const EdgeInsets.fromLTRB(
        GuardianSpace.md,
        GuardianSpace.xs,
        GuardianSpace.md,
        GuardianSpace.xs,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final roomy = constraints.maxWidth >= 480;
          return Disclosure(
            title: finding.subject.isEmpty
                ? strings.noSubject
                : finding.subject,
            subtitle: roomy ? finding.sender : '${finding.sender}\n$risk',
            leading: IconTile(level.icon, tone: tone),
            trailing: !roomy
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        risk,
                        style: context.text.labelMedium?.copyWith(
                          color: tone.of(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      ThreatIndicator(
                        level: level.steps(finding.score),
                        tone: tone,
                        width: 72,
                      ),
                    ],
                  ),
            child: _details(context, ref, tone),
          );
        },
      ),
    );
  }

  Widget _details(BuildContext context, WidgetRef ref, Tone tone) {
    final engine = ref.watch(securityEngineProvider);
    final controller = ref.read(mailProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        const SizedBox(height: GuardianSpace.xs),
        if (finding.received case final time?)
          ExplainedLine(icon: AppIcons.clock, title: strings.dateTime(time)),
        for (final code in finding.codes)
          ExplainedLine(
            icon: AppIcons.flag,
            tone: tone,
            title: engine.indicatorTitle(code, ukrainian: strings.uk) ?? code,
            text: engine.indicatorExplanation(code, ukrainian: strings.uk),
          ),
        if (finding.domains.isNotEmpty)
          ExplainedLine(
            icon: AppIcons.link2,
            title: '${strings.mailLinksLead}: ${finding.domains.join(', ')}',
          ),
        ExplainedLine(
          icon: AppIcons.lightbulb,
          tone: Tone.accent,
          title: strings.mailAdvice,
        ),
        if (finding.report case final report?)
          _AiReport(report: report, strings: strings),
        const SizedBox(height: GuardianSpace.xs),
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.xs,
          children: [
            if (consent && finding.report == null)
              SecondaryButton(
                onPressed: () => controller.explain(finding.id),
                busy: working,
                icon: AppIcons.sparkles,
                label: strings.explainWithGemini,
              ),
            TextButton.icon(
              onPressed: working ? null : () => controller.delete(finding.id),
              icon: const Icon(AppIcons.listX),
              label: Text(strings.removeFinding),
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.sm),
      ],
    );
  }
}

/// What Gemini said about the message, clearly marked as its words.
class _AiReport extends StatelessWidget {
  const _AiReport({required this.report, required this.strings});

  final MailReport report;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => Reveal(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: GuardianSpace.sm),
      child: InsetPanel(
        padding: const EdgeInsets.all(GuardianSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  AppIcons.sparkles,
                  size: 15,
                  color: context.palette.accent,
                ),
                const SizedBox(width: GuardianSpace.sm),
                Expanded(
                  child: Text(
                    '${strings.aiAnswer} · ${report.model}',
                    style: context.text.labelMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: GuardianSpace.sm),
            Text(report.summary),
            for (final (title, text) in [
              (strings.mailAiLevel, strings.aiRisk(report.level)),
              (
                strings.mailAiSigns,
                report.signs.map((sign) => '• $sign').join('\n'),
              ),
              (strings.sender, report.sender),
              (strings.mailAiLinks, report.links),
              (strings.mailAiReasoning, report.reasoning),
              (
                strings.whatToDo,
                report.recommendations.map((item) => '• $item').join('\n'),
              ),
            ])
              if (text.isNotEmpty) ...[
                const SizedBox(height: GuardianSpace.md),
                Text(title, style: context.text.titleSmall),
                Text(
                  text,
                  style: context.text.bodyMedium?.copyWith(
                    color: context.palette.muted,
                  ),
                ),
              ],
          ],
        ),
      ),
    ),
  );
}

/// Notifications of the system about dangerous messages.
class MailNotificationsSwitch extends ConsumerWidget {
  const MailNotificationsSwitch({
    super.key,
    required this.strings,
    this.enabled = true,
  });

  final AppStrings strings;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppSwitchRow(
    title: strings.mailNotify,
    subtitle: kIsWeb ? strings.mailNotifyInBrowser : strings.mailNotifyText,
    value: enabled && ref.watch(mailNotificationsProvider),
    onChanged: !enabled
        ? null
        : (value) async {
            final allowed = await ref
                .read(mailProvider.notifier)
                .setNotifications(value);
            if (allowed || !context.mounted) return;
            showNotice(
              context,
              strings.notificationsBlocked,
              icon: AppIcons.bellOff,
            );
          },
  );
}
