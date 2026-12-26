import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/scan_report.dart';
import '../services/security_engine.dart';
import 'gmail_card.dart';
import 'scan_result.dart';
import 'shared_widgets.dart';

/// The connected mailbox, and below it the check of a single message.
class EmailPage extends StatelessWidget {
  const EmailPage({super.key});

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      final strings = ref.watch(stringsProvider);
      return PageScaffold(
        title: strings.emailProtection,
        subtitle: strings.emailSubtitle,
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GmailCard(),
            SizedBox(height: GuardianSpace.xxl),
            _MessageCheck(),
          ],
        ),
      );
    },
  );
}

class _MessageCheck extends ConsumerStatefulWidget {
  const _MessageCheck();

  @override
  ConsumerState<_MessageCheck> createState() => _MessageCheckState();
}

class _MessageCheckState extends ConsumerState<_MessageCheck> {
  final _sender = TextEditingController();
  final _subject = TextEditingController();
  final _body = TextEditingController();
  final _headers = TextEditingController();
  String? _error;
  ScanReport? _report;
  bool _busy = false;

  @override
  void dispose() {
    for (final controller in [_sender, _subject, _body, _headers]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _scan() async {
    if (_busy) return;
    final strings = ref.read(stringsProvider);
    if ([_sender, _subject, _body].every((item) => item.text.trim().isEmpty)) {
      setState(() => _error = strings.emailInputRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _report = null;
    });
    try {
      final report = await ref
          .read(scanServiceProvider)
          .scanEmail(
            sender: _sender.text.trim(),
            subject: _subject.text,
            body: _body.text,
            headers: SecurityEngine.parseHeaders(_headers.text),
          );
      if (!mounted) return;
      HapticFeedback.selectionClick();
      setState(() => _report = report);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clear() {
    for (final controller in [_sender, _subject, _body, _headers]) {
      controller.clear();
    }
    setState(() {
      _error = null;
      _report = null;
    });
  }

  Widget _field(
    String key,
    TextEditingController controller, {
    required String label,
    required int maxLength,
    String? hint,
    int minLines = 1,
    int maxLines = 1,
    TextInputType? keyboardType,
    bool mono = false,
  }) => AppTextField(
    fieldKey: Key(key),
    controller: controller,
    enabled: !_busy,
    label: label,
    hint: hint,
    mono: mono,
    minLines: minLines,
    maxLines: maxLines,
    keyboardType: keyboardType,
    textInputAction: maxLines > 1
        ? TextInputAction.newline
        : TextInputAction.next,
    inputFormatters: [LengthLimitingTextInputFormatter(maxLength)],
  );

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final configured = ref.watch(serverProvider).isConfigured;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(strings.manualMailCheck),
        const SizedBox(height: GuardianSpace.md),
        SplitLayout(
          primary: _form(strings, configured),
          secondary: SwitchReveal(
            child: _busy && configured
                ? ScanProgressCard(
                    key: const ValueKey('progress'),
                    strings: strings,
                  )
                : _report != null
                ? ScanResultCard(key: ObjectKey(_report), report: _report!)
                : SecurityCard(
                    key: const ValueKey('empty'),
                    child: EmptyState(
                      icon: AppIcons.mailSearch,
                      title: strings.scanResult,
                      message: strings.resultWaiting,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _form(AppStrings strings, bool configured) => SecurityCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardGrid(
          minimumWidth: 220,
          maximumColumns: 2,
          children: [
            _field(
              'email-sender',
              _sender,
              label: strings.sender,
              hint: strings.senderHint,
              maxLength: 320,
              keyboardType: TextInputType.emailAddress,
            ),
            _field(
              'email-subject',
              _subject,
              label: strings.subject,
              maxLength: 1000,
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        _field(
          'email-body',
          _body,
          label: strings.message,
          hint: strings.emailBodyHint,
          maxLength: 100000,
          minLines: 7,
          maxLines: 14,
          keyboardType: TextInputType.multiline,
        ),
        const SizedBox(height: GuardianSpace.sm),
        Disclosure(
          key: const Key('email-headers-section'),
          title: strings.emailHeaders,
          icon: AppIcons.code,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(strings.emailHeadersHint, style: context.text.bodySmall),
              const SizedBox(height: GuardianSpace.md),
              _field(
                'email-headers',
                _headers,
                label: strings.emailHeaders,
                hint: 'Authentication-Results: …',
                maxLength: 20000,
                minLines: 3,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                mono: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: GuardianSpace.md),
        if (_error case final error?) ...[
          Semantics(
            liveRegion: true,
            child: NotificationCard(tone: Tone.danger, message: error),
          ),
          const SizedBox(height: GuardianSpace.md),
        ],
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            PrimaryButton(
              label: strings.analyzeEmail,
              icon: AppIcons.mailSearch,
              busy: _busy,
              onPressed: _scan,
            ),
            TextButton(
              onPressed: _busy ? null : _clear,
              child: Text(strings.clear),
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        PrivacyNote(
          configured ? strings.emailPrivacyServer : strings.emailPrivacyDevice,
        ),
      ],
    ),
  );
}
