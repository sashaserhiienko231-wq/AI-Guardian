import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/mail.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/mail_protection.dart';
import '../services/scan_report.dart';
import 'shared_widgets.dart';

/// Connects a Gmail mailbox and shows what the regular check has found.
class GmailCard extends ConsumerWidget {
  const GmailCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final palette = context.palette;
    final server = ref.watch(serverProvider).isConfigured;
    final state = ref.watch(mailProvider);
    final status = state.status;
    final controller = ref.read(mailProvider.notifier);

    final Widget content;
    if (!server) {
      content = NoticePanel(
        icon: Icons.dns_outlined,
        color: palette.info,
        message: strings.mailNeedsServer,
        action: TextButton(
          onPressed: () => context.go('/settings'),
          child: Text(strings.serverSettings),
        ),
      );
    } else if (state.activity == MailActivity.connecting) {
      content = _SignIn(strings: strings, onCancel: controller.cancelSignIn);
    } else if (status?.awaitsCode ?? false) {
      content = _Code(
        strings: strings,
        busy: state.busy,
        onConfirm: controller.confirm,
        onRestart: controller.connect,
      );
    } else if (status == null) {
      content = state.error == null
          ? LoadingBlocks(label: strings.loading, count: 1)
          : const SizedBox.shrink();
    } else if (!status.configured) {
      content = NoticePanel(
        icon: Icons.key_off_outlined,
        color: palette.warning,
        title: strings.mailNotConfigured,
        message: strings.mailMissing(status.missing),
      );
    } else if (!status.connected) {
      content = _Invitation(strings: strings, onConnect: controller.connect);
    } else {
      content = _Mailbox(
        status: status,
        state: state,
        strings: strings,
        onReconnect: controller.connect,
      );
    }
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconTile(Icons.mark_email_read_outlined, color: palette.cyan),
              const SizedBox(width: GuardianSpace.md),
              Expanded(child: SectionHeading(strings.mailTitle)),
            ],
          ),
          const SizedBox(height: GuardianSpace.md),
          SwitchReveal(
            child: KeyedSubtree(
              key: ValueKey(
                '$server ${status?.connected} ${status?.awaitsCode} '
                '${state.activity == MailActivity.connecting}',
              ),
              child: content,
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
                  message: mailError(error, strings),
                  action: status == null
                      ? TextButton(
                          onPressed: controller.refresh,
                          child: Text(strings.retry),
                        )
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Invitation extends StatelessWidget {
  const _Invitation({required this.strings, required this.onConnect});

  final AppStrings strings;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(strings.mailInvitation),
      const SizedBox(height: GuardianSpace.md),
      for (final (icon, text) in [
        (Icons.visibility_outlined, strings.mailReadOnly),
        (Icons.delete_outline_rounded, strings.mailNotStored),
        (Icons.link_off_rounded, strings.mailRevocable),
        (Icons.dns_outlined, strings.mailServerOwner),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: context.palette.cyan),
              const SizedBox(width: GuardianSpace.sm),
              Expanded(child: Text(text)),
            ],
          ),
        ),
      const SizedBox(height: GuardianSpace.sm),
      Align(
        alignment: Alignment.centerLeft,
        child: PrimaryButton(
          label: strings.connectGmail,
          icon: Icons.login_rounded,
          onPressed: onConnect,
        ),
      ),
    ],
  );
}

class _SignIn extends StatelessWidget {
  const _SignIn({required this.strings, required this.onCancel});

  final AppStrings strings;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const BusyIndicator(),
      const SizedBox(width: GuardianSpace.md),
      Expanded(
        child: Semantics(liveRegion: true, child: Text(strings.mailSignIn)),
      ),
      TextButton(onPressed: onCancel, child: Text(strings.cancel)),
    ],
  );
}

/// Asks for the number that proves whose browser agreed at Google.
class _Code extends StatefulWidget {
  const _Code({
    required this.strings,
    required this.busy,
    required this.onConfirm,
    required this.onRestart,
  });

  final AppStrings strings;
  final bool busy;
  final ValueChanged<String> onConfirm;
  final VoidCallback onRestart;

  @override
  State<_Code> createState() => _CodeState();
}

class _CodeState extends State<_Code> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_code.text.length == 6 && !widget.busy) widget.onConfirm(_code.text);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(widget.strings.mailCodeText),
      const SizedBox(height: GuardianSpace.md),
      TextField(
        key: const Key('mail-code'),
        controller: _code,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 6,
        decoration: InputDecoration(
          labelText: widget.strings.mailCode,
          prefixIcon: const Icon(Icons.pin_outlined),
        ),
        onSubmitted: (_) => _confirm(),
      ),
      const SizedBox(height: GuardianSpace.sm),
      Wrap(
        spacing: GuardianSpace.sm,
        runSpacing: GuardianSpace.sm,
        children: [
          PrimaryButton(
            label: widget.strings.confirm,
            icon: Icons.check_rounded,
            busy: widget.busy,
            onPressed: _confirm,
          ),
          TextButton(
            onPressed: widget.busy ? null : widget.onRestart,
            child: Text(widget.strings.startAgain),
          ),
        ],
      ),
    ],
  );
}

class _Mailbox extends ConsumerWidget {
  const _Mailbox({
    required this.status,
    required this.state,
    required this.strings,
    required this.onReconnect,
  });

  final MailStatus status;
  final MailState state;
  final AppStrings strings;
  final VoidCallback onReconnect;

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
          icon: Icons.auto_awesome_outlined,
          destructive: false,
        )) {
      return;
    }
    await ref.read(mailProvider.notifier).change(aiConsent: value);
  }

  Future<void> _setNotifications(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    final allowed = await ref
        .read(mailProvider.notifier)
        .setNotifications(value);
    if (!allowed && context.mounted) {
      showNotice(
        context,
        strings.notificationsBlocked,
        icon: Icons.notifications_off_outlined,
      );
    }
  }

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
      icon: Icons.link_off_rounded,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final controller = ref.read(mailProvider.notifier);
    final checking = state.activity == MailActivity.checking;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(status.email, style: context.text.titleMedium),
            StatusBadge(
              label: status.active ? strings.mailActive : strings.mailExpired,
              color: status.active ? palette.success : palette.danger,
              icon: status.active
                  ? Icons.check_circle_outline_rounded
                  : Icons.error_outline_rounded,
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.xs),
        Text(
          status.lastCheck == null
              ? strings.mailNeverChecked
              : '${strings.mailLastCheck}: ${strings.dateTime(status.lastCheck!)}',
          style: context.text.bodySmall?.copyWith(color: palette.muted),
        ),
        // A failed check must not look like a mailbox without threats.
        if (status.lastError.isNotEmpty && state.error == null)
          Padding(
            padding: const EdgeInsets.only(top: GuardianSpace.sm),
            child: NoticePanel(
              icon: Icons.warning_amber_rounded,
              color: palette.warning,
              message:
                  strings.mailProblem(status.lastError) ?? strings.serverError,
            ),
          ),
        const SizedBox(height: GuardianSpace.md),
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            StatusBadge(
              label: '${strings.mailChecked}: ${status.checked}',
              color: palette.blue,
              icon: Icons.mail_outline_rounded,
            ),
            StatusBadge(
              label: '${strings.mailThreats}: ${status.threats}',
              color: status.threats > 0 ? palette.danger : palette.muted,
              icon: Icons.gpp_bad_outlined,
            ),
            StatusBadge(
              label: '${strings.mailSuspicious}: ${status.suspicious}',
              color: status.suspicious > 0 ? palette.warning : palette.muted,
              icon: Icons.help_outline_rounded,
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            if (status.active)
              PrimaryButton(
                label: checking ? strings.mailChecking : strings.checkMail,
                icon: Icons.refresh_rounded,
                busy: checking,
                onPressed: state.busy ? null : controller.check,
              )
            else
              PrimaryButton(
                label: strings.reconnectGmail,
                icon: Icons.login_rounded,
                onPressed: onReconnect,
              ),
            OutlinedButton.icon(
              onPressed: state.busy ? null : () => _disconnect(context, ref),
              icon: const Icon(Icons.link_off_rounded, size: 19),
              label: Text(strings.disconnectGmail),
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.sm),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(strings.mailAuto),
          subtitle: Text(strings.mailAutoText),
          value: status.autoCheck,
          onChanged: state.busy
              ? null
              : (value) => controller.change(autoCheck: value),
        ),
        if (status.autoCheck) ...[
          const SizedBox(height: GuardianSpace.sm),
          DropdownButtonFormField<int>(
            key: ValueKey('${strings.uk} ${status.interval}'),
            initialValue: status.interval,
            isExpanded: true,
            borderRadius: BorderRadius.circular(GuardianRadius.small),
            dropdownColor: palette.surfaceHigh,
            decoration: InputDecoration(labelText: strings.mailInterval),
            items: [
              for (final minutes in {...status.intervals, status.interval})
                DropdownMenuItem(
                  value: minutes,
                  child: Text(strings.everyMinutes(minutes)),
                ),
            ],
            onChanged: state.busy
                ? null
                : (value) => controller.change(interval: value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.mailNotify),
            subtitle: Text(strings.mailNotifyText),
            value: ref.watch(mailNotificationsProvider),
            onChanged: (value) => _setNotifications(context, ref, value),
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(strings.mailAi),
          subtitle: Text(
            status.aiAvailable ? strings.mailAiText : strings.mailAiMissing,
          ),
          value: status.aiConsent,
          onChanged: state.busy || !(status.aiAvailable || status.aiConsent)
              ? null
              : (value) => _setConsent(context, ref, value),
        ),
        const SizedBox(height: GuardianSpace.md),
        SectionHeading(
          strings.mailFindings,
          trailing: state.findings.isEmpty
              ? null
              : IconButton(
                  tooltip: strings.clearMailFindings,
                  onPressed: state.busy ? null : () => _clear(context, ref),
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
        ),
        const SizedBox(height: GuardianSpace.sm),
        if (state.findings.isEmpty)
          Text(
            status.checked == 0
                ? strings.mailNothingChecked
                : strings.mailNothingFound,
            style: context.text.bodyMedium?.copyWith(color: palette.muted),
          )
        else
          for (final finding in state.findings)
            Reveal(
              key: ValueKey(finding.id),
              child: _Finding(
                finding: finding,
                strings: strings,
                consent: status.aiConsent && status.aiAvailable,
                working: state.explaining.contains(finding.id),
              ),
            ),
      ],
    );
  }
}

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
    final palette = context.palette;
    final engine = ref.watch(securityEngineProvider);
    final controller = ref.read(mailProvider.notifier);
    final level = finding.isThreat ? RiskLevel.high : RiskLevel.elevated;
    final color = level.color(context);
    final muted = context.text.bodySmall?.copyWith(color: palette.muted);
    return Padding(
      padding: const EdgeInsets.only(bottom: GuardianSpace.sm),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GuardianRadius.small),
            side: BorderSide(color: color.withValues(alpha: 0.5)),
          ),
          collapsedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GuardianRadius.small),
            side: BorderSide(color: palette.outline),
          ),
          leading: Icon(level.icon, color: color),
          title: Text(
            finding.subject.isEmpty ? strings.noSubject : finding.subject,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${finding.sender}\n${strings.level(level)} · ${finding.score}/100',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: muted,
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (finding.received case final time?)
              Text(strings.dateTime(time), style: muted),
            const SizedBox(height: GuardianSpace.sm),
            for (final code in finding.codes)
              _Line(
                Icons.error_outline_rounded,
                color,
                engine.indicatorTitle(code, ukrainian: strings.uk) ?? code,
              ),
            if (finding.domains.isNotEmpty)
              _Line(
                Icons.link_rounded,
                palette.blue,
                '${strings.mailLinksLead}: ${finding.domains.join(', ')}',
              ),
            _Line(
              Icons.lightbulb_outline_rounded,
              palette.cyan,
              strings.mailAdvice,
            ),
            if (finding.report case final report?)
              _AiReport(report: report, strings: strings),
            Wrap(
              spacing: GuardianSpace.sm,
              children: [
                if (consent && finding.report == null)
                  TextButton.icon(
                    onPressed: working
                        ? null
                        : () => controller.explain(finding.id),
                    icon: working
                        ? const BusyIndicator()
                        : const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: Text(strings.explainWithGemini),
                  ),
                TextButton.icon(
                  onPressed: working
                      ? null
                      : () => controller.delete(finding.id),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(strings.removeFinding),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AiReport extends StatelessWidget {
  const _AiReport({required this.report, required this.strings});

  final MailReport report;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget part(String title, String text) => text.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: context.text.labelLarge),
                Text(text),
              ],
            ),
          );
    return Reveal(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: GuardianSpace.sm),
        padding: const EdgeInsets.all(GuardianSpace.md),
        decoration: BoxDecoration(
          color: palette.purple.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(GuardianRadius.small),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${strings.aiAnswer} · ${report.model}',
              style: context.text.labelMedium?.copyWith(color: palette.muted),
            ),
            const SizedBox(height: 4),
            Text(report.summary),
            part(strings.mailAiLevel, strings.aiRisk(report.level)),
            part(
              strings.mailAiSigns,
              report.signs.map((e) => '• $e').join('\n'),
            ),
            part(strings.sender, report.sender),
            part(strings.mailAiLinks, report.links),
            part(strings.mailAiReasoning, report.reasoning),
            part(
              strings.whatToDo,
              report.recommendations.map((e) => '• $e').join('\n'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.color, this.text);

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: color),
        const SizedBox(width: GuardianSpace.sm),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
