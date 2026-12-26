import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/protection.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/scan_report.dart';
import '../services/security_engine.dart';
import 'protection_panel.dart';
import 'scan_result.dart';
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
    const gap = SizedBox(height: GuardianSpace.lg);
    return PageScaffold(
      title: strings.linkScanner,
      subtitle: strings.linkSubtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SecurityCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _input(strings),
                const SizedBox(height: GuardianSpace.md),
                PrivacyNote(
                  configured
                      ? strings.linkPrivacyServer
                      : strings.linkPrivacyDevice,
                ),
                gap,
                const Divider(),
                gap,
                Text(strings.takePart, style: context.text.labelMedium),
                const SizedBox(height: GuardianSpace.sm),
                SourceBadges(
                  sources: const [
                    ProtectionSource.rules,
                    ProtectionSource.dns,
                    ProtectionSource.safeBrowsing,
                    ProtectionSource.blocklist,
                  ],
                  strings: strings,
                ),
              ],
            ),
          ),
          SwitchReveal(
            child: _busy && configured
                ? Padding(
                    key: const ValueKey('progress'),
                    padding: const EdgeInsets.only(top: GuardianSpace.lg),
                    child: ScanProgressCard(strings: strings),
                  )
                : _report != null
                ? Padding(
                    key: ObjectKey(_report),
                    padding: const EdgeInsets.only(top: GuardianSpace.lg),
                    child: ScanResultCard(report: _report!, link: _checkedLink),
                  )
                : const SizedBox(width: double.infinity),
          ),
          gap,
          WhatIsChecked(
            strings: strings,
            texts: strings.linkChecks,
            icons: const [
              AppIcons.building2,
              AppIcons.languages,
              AppIcons.route,
              AppIcons.download,
            ],
          ),
          _RecentLinks(strings: strings),
        ],
      ),
    );
  }

  Widget _input(AppStrings strings) {
    final field = Semantics(
      label: strings.scanUrlLabel,
      child: AppTextField(
        fieldKey: const Key('url-input'),
        controller: _controller,
        focusNode: _focus,
        enabled: !_busy,
        large: true,
        mono: true,
        hint: strings.scanUrlHint,
        error: _error,
        icon: AppIcons.link2,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.search,
        maxLength: 2048,
        onSubmitted: (_) => _scan(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        trailing: AppIconButton(
          icon: AppIcons.clipboardPaste,
          tooltip: strings.pasteFromClipboard,
          onPressed: _busy ? null : _paste,
        ),
      ),
    );
    final button = PrimaryButton(
      label: strings.scanUrlAction,
      icon: AppIcons.scanSearch,
      busy: _busy,
      large: true,
      onPressed: _scan,
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 560
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field,
                const SizedBox(height: GuardianSpace.md),
                button,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: field),
                const SizedBox(width: GuardianSpace.md),
                button,
              ],
            ),
    );
  }
}

class _RecentLinks extends ConsumerWidget {
  const _RecentLinks({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(deviceHistoryProvider);
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final recent = history.recent(4, kind: ScanKind.url);
        if (recent.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: GuardianSpace.lg),
          child: SecurityCard(
            padding: const EdgeInsets.fromLTRB(
              GuardianSpace.md,
              GuardianSpace.lg,
              GuardianSpace.md,
              GuardianSpace.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    GuardianSpace.sm,
                    0,
                    GuardianSpace.sm,
                    GuardianSpace.xs,
                  ),
                  child: SectionHeader(strings.recentLinks),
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
    );
  }
}
