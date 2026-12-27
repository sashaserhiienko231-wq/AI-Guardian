import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/mail.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import 'gmail_mailbox.dart';
import 'shared_widgets.dart';

/// Connects a Gmail mailbox and shows what the regular check has found.
class GmailCard extends ConsumerWidget {
  const GmailCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final server = ref.watch(serverProvider).isConfigured;
    final state = ref.watch(mailProvider);
    final status = state.status;
    final controller = ref.read(mailProvider.notifier);
    final connecting = state.activity == MailActivity.connecting;

    final Widget content;
    if (server &&
        !connecting &&
        status != null &&
        status.connected &&
        !status.awaitsCode) {
      content = GmailMailbox(
        status: status,
        state: state,
        strings: strings,
        onReconnect: controller.connect,
      );
    } else {
      content = SecurityCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconTile(AppIcons.mailCheck, size: 38),
                const SizedBox(width: GuardianSpace.md),
                Expanded(child: SectionHeader(strings.mailTitle)),
              ],
            ),
            const SizedBox(height: GuardianSpace.lg),
            if (!server)
              NotificationCard(
                icon: AppIcons.server,
                message: strings.mailNeedsServer,
                action: SecondaryButton(
                  onPressed: () => context.go('/settings?part=server'),
                  icon: AppIcons.settings,
                  label: strings.serverSettings,
                ),
              )
            else if (connecting)
              _SignIn(
                strings: strings,
                onOpen: switch (state.signInPage) {
                  final page? => () => ref.read(pageOpenerProvider)(page),
                  null => null,
                },
                onCancel: controller.cancelSignIn,
              )
            else if (status == null)
              state.error == null
                  ? LoadingState(label: strings.loading, count: 1, height: 96)
                  : const SizedBox.shrink()
            else if (status.awaitsCode)
              _Code(
                strings: strings,
                busy: state.busy,
                onConfirm: controller.confirm,
                onRestart: controller.connect,
              )
            else if (!status.configured)
              NotificationCard(
                icon: AppIcons.keyRound,
                tone: Tone.warning,
                title: strings.mailNotConfigured,
                message: strings.mailMissing(status.missing),
              )
            else
              _Invitation(strings: strings, onConnect: controller.connect),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchReveal(
          child: KeyedSubtree(
            key: ValueKey(
              '$server ${status?.connected} ${status?.awaitsCode} $connecting',
            ),
            child: content,
          ),
        ),
        if (state.error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: GuardianSpace.md),
            child: ErrorState(
              message: mailError(error, strings),
              retryLabel: strings.retry,
              onRetry: status == null ? controller.refresh : null,
            ),
          ),
      ],
    );
  }
}

/// What connecting means, before the person agrees to anything.
class _Invitation extends StatelessWidget {
  const _Invitation({required this.strings, required this.onConnect});

  final AppStrings strings;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(strings.mailInvitation, style: context.text.bodyLarge),
      const SizedBox(height: GuardianSpace.sm),
      CardGrid(
        minimumWidth: 320,
        maximumColumns: 2,
        gap: GuardianSpace.xs,
        children: [
          for (final (icon, text) in [
            (AppIcons.eye, strings.mailReadOnly),
            (AppIcons.hardDrive, strings.mailNotStored),
            (AppIcons.unplug, strings.mailRevocable),
            (AppIcons.server, strings.mailServerOwner),
          ])
            ExplainedLine(icon: icon, tone: Tone.accent, title: text),
        ],
      ),
      const SizedBox(height: GuardianSpace.lg),
      Align(
        alignment: Alignment.centerLeft,
        child: PrimaryButton(
          label: strings.connectGmail,
          icon: AppIcons.logIn,
          onPressed: onConnect,
        ),
      ),
    ],
  );
}

class _SignIn extends StatelessWidget {
  const _SignIn({
    required this.strings,
    required this.onOpen,
    required this.onCancel,
  });

  final AppStrings strings;
  final VoidCallback? onOpen;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => InsetPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SizedBox(width: GuardianSpace.xs),
            const BusyIndicator(size: 18),
            const SizedBox(width: GuardianSpace.lg),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(strings.mailSignIn),
              ),
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            SecondaryButton(
              label: strings.mailOpenSignIn,
              icon: AppIcons.externalLink,
              onPressed: onOpen,
            ),
            TextButton(onPressed: onCancel, child: Text(strings.cancel)),
          ],
        ),
      ],
    ),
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
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_code.text.length == 6 && !widget.busy) widget.onConfirm(_code.text);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(widget.strings.mailCodeText),
      const SizedBox(height: GuardianSpace.lg),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: AppTextField(
          fieldKey: const Key('mail-code'),
          controller: _code,
          focusNode: _focus,
          label: widget.strings.mailCode,
          icon: AppIcons.hash,
          mono: true,
          large: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 6,
          onSubmitted: (_) => _confirm(),
        ),
      ),
      const SizedBox(height: GuardianSpace.lg),
      Wrap(
        spacing: GuardianSpace.sm,
        runSpacing: GuardianSpace.sm,
        children: [
          PrimaryButton(
            label: widget.strings.confirm,
            icon: AppIcons.check,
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
