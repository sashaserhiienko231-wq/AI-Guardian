import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/scan_report.dart';
import '../services/security_engine.dart';
import 'gmail_card.dart';
import 'shared_widgets.dart';

class UrlScannerPage extends ConsumerStatefulWidget {
  const UrlScannerPage({super.key, this.initialUrl});

  /// An address from another screen that should be checked at once.
  final String? initialUrl;

  /// Adds the scheme that people leave out when they type an address.
  static String completeAddress(String input) {
    final text = input.trim();
    return RegExp(r'^[^\s/@:]+\.[^\s/@:]+(?:[/?#]\S*)?$').hasMatch(text)
        ? 'https://$text'
        : text;
  }

  @override
  ConsumerState<UrlScannerPage> createState() => _UrlScannerPageState();
}

class _UrlScannerPageState extends ConsumerState<UrlScannerPage> {
  late final _controller = TextEditingController(text: widget.initialUrl);
  final _focus = FocusNode();
  String? _error;
  ScanReport? _report;
  String? _checkedLink;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_busy || !mounted) return;
    final address = UrlScannerPage.completeAddress(_controller.text);
    if (address != _controller.text) {
      _controller.value = TextEditingValue(
        text: address,
        selection: TextSelection.collapsed(offset: address.length),
      );
    }
    setState(() {
      _busy = true;
      _error = null;
      _report = null;
    });
    try {
      final report = await ref.read(scanServiceProvider).scanUrl(address);
      if (!mounted) return;
      HapticFeedback.selectionClick();
      setState(() {
        _report = report;
        _checkedLink = address;
      });
    } on UrlValidationException catch (error) {
      if (!mounted) return;
      final strings = ref.read(stringsProvider);
      setState(
        () => _error = switch (error.code) {
          'EMPTY_URL' || 'UNSUPPORTED_SCHEME' => strings.invalidUrl,
          final code =>
            ref
                    .read(securityEngineProvider)
                    .errorText(code, ukrainian: strings.uk) ??
                strings.invalidUrl,
        },
      );
      _focus.requestFocus();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _paste() async {
    final text = await readClipboardText(context, ref.read(stringsProvider));
    if (text == null || !mounted) return;
    _controller.text = text;
    await _scan();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final configured = ref.watch(serverProvider).isConfigured;
    return PageScaffold(
      title: strings.linkScanner,
      subtitle: strings.linkSubtitle,
      child: SplitLayout(
        sideWidth: 340,
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('url-input'),
                    controller: _controller,
                    focusNode: _focus,
                    enabled: !_busy,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.search,
                    autocorrect: false,
                    enableSuggestions: false,
                    maxLength: 2048,
                    buildCounter:
                        (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                    onSubmitted: (_) => _scan(),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    decoration: InputDecoration(
                      labelText: strings.scanUrlLabel,
                      hintText: strings.scanUrlHint,
                      errorText: _error,
                      prefixIcon: const Icon(Icons.link_rounded),
                      suffixIcon: IconButton(
                        tooltip: strings.pasteFromClipboard,
                        onPressed: _busy ? null : _paste,
                        icon: const Icon(Icons.content_paste_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(height: GuardianSpace.md),
                  PrimaryButton(
                    label: strings.scanUrlAction,
                    icon: Icons.search_rounded,
                    busy: _busy,
                    onPressed: _scan,
                  ),
                  const SizedBox(height: 12),
                  PrivacyNote(
                    configured
                        ? strings.linkPrivacyServer
                        : strings.linkPrivacyDevice,
                  ),
                ],
              ),
            ),
            SwitchReveal(
              child: _busy && configured
                  ? Padding(
                      key: const ValueKey('progress'),
                      padding: const EdgeInsets.only(top: 20),
                      child: ScanProgressCard(strings: strings),
                    )
                  : _report != null
                  ? Padding(
                      key: ObjectKey(_report),
                      padding: const EdgeInsets.only(top: 20),
                      child: ScanResultCard(
                        report: _report!,
                        link: _checkedLink,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
        side: _LinkSidePanel(strings: strings),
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
      Icon(Icons.lock_outline_rounded, size: 17, color: context.palette.muted),
      const SizedBox(width: GuardianSpace.sm),
      Expanded(
        child: Text(
          text,
          style: context.text.bodySmall?.copyWith(color: context.palette.muted),
        ),
      ),
    ],
  );
}

class _LinkSidePanel extends ConsumerWidget {
  const _LinkSidePanel({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(deviceHistoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(strings.howItWorks),
              const SizedBox(height: GuardianSpace.sm),
              for (final item in strings.linkChecks)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.done_rounded,
                        size: 18,
                        color: context.palette.cyan,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(item, style: context.text.bodyMedium),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        ListenableBuilder(
          listenable: history,
          builder: (context, _) {
            final recent = history.recent(4, kind: ScanKind.url);
            if (recent.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 20),
              child: SurfaceCard(
                padding: const EdgeInsets.all(GuardianSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(6),
                      child: SectionHeading(strings.recentLinks),
                    ),
                    for (final entry in recent)
                      HistoryTile(
                        entry: entry,
                        strings: strings,
                        onTap: () => showHistoryDetails(
                          context,
                          entry,
                          strings,
                          ref.read(securityEngineProvider),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class EmailPage extends ConsumerStatefulWidget {
  const EmailPage({super.key});

  @override
  ConsumerState<EmailPage> createState() => _EmailPageState();
}

class _EmailPageState extends ConsumerState<EmailPage> {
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
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      key: Key(key),
      controller: controller,
      enabled: !_busy,
      minLines: minLines,
      maxLines: maxLines,
      keyboardType: keyboardType,
      textInputAction: maxLines > 1
          ? TextInputAction.newline
          : TextInputAction.next,
      inputFormatters: [LengthLimitingTextInputFormatter(maxLength)],
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        alignLabelWithHint: maxLines > 1,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final configured = ref.watch(serverProvider).isConfigured;
    return PageScaffold(
      title: strings.emailProtection,
      subtitle: strings.emailSubtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const GmailCard(),
          const SizedBox(height: GuardianSpace.lg),
          SectionHeading(strings.manualMailCheck),
          const SizedBox(height: GuardianSpace.sm),
          _manual(strings, configured),
        ],
      ),
    );
  }

  Widget _manual(AppStrings strings, bool configured) => SplitLayout(
    main: SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const Key('email-headers-section'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(strings.emailHeaders, style: context.text.labelLarge),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    strings.emailHeadersHint,
                    style: context.text.bodySmall?.copyWith(
                      color: context.palette.muted,
                    ),
                  ),
                ),
                _field(
                  'email-headers',
                  _headers,
                  label: strings.emailHeaders,
                  hint: 'Authentication-Results: …',
                  maxLength: 20000,
                  minLines: 3,
                  maxLines: 8,
                  keyboardType: TextInputType.multiline,
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: context.palette.danger),
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: PrimaryButton(
                  label: strings.analyzeEmail,
                  icon: Icons.search_rounded,
                  busy: _busy,
                  onPressed: _scan,
                ),
              ),
              const SizedBox(width: GuardianSpace.sm),
              TextButton(
                onPressed: _busy ? null : _clear,
                child: Text(strings.clear),
              ),
            ],
          ),
          const SizedBox(height: 12),
          PrivacyNote(
            configured
                ? strings.emailPrivacyServer
                : strings.emailPrivacyDevice,
          ),
        ],
      ),
    ),
    side: SwitchReveal(
      child: _busy && configured
          ? ScanProgressCard(key: const ValueKey('progress'), strings: strings)
          : _report != null
          ? ScanResultCard(key: ObjectKey(_report), report: _report!)
          : SurfaceCard(
              key: const ValueKey('empty'),
              child: EmptyState(
                icon: Icons.mark_email_unread_outlined,
                title: strings.scanResult,
                message: strings.emailBodyHint,
              ),
            ),
    ),
  );
}
