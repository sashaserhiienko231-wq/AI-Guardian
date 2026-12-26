import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_shell.dart';
import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/api_client.dart';
import 'gemini_card.dart';
import 'shared_widgets.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    const gap = SizedBox(height: 20);
    return PageScaffold(
      title: strings.settings,
      subtitle: strings.settingsSubtitle,
      child: SplitLayout(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _AppearanceCard(strings: strings),
            gap,
            _HistoryCard(strings: strings),
          ],
        ),
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ServerCard(strings: strings),
            gap,
            GeminiCard(strings: strings),
            gap,
            _AboutCard(strings: strings),
          ],
        ),
      ),
    );
  }
}

class _AppearanceCard extends ConsumerWidget {
  const _AppearanceCard({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(strings.appearance),
        const SizedBox(height: GuardianSpace.sm),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(strings.darkTheme),
          value: ref.watch(darkThemeProvider),
          onChanged: ref.read(darkThemeProvider.notifier).set,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(strings.reduceMotion),
          subtitle: Text(strings.reduceMotionText),
          value: ref.watch(reduceMotionProvider),
          onChanged: ref.read(reduceMotionProvider.notifier).set,
        ),
        const SizedBox(height: GuardianSpace.sm),
        Text(strings.language, style: context.text.bodyLarge),
        const SizedBox(height: GuardianSpace.sm),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: true, label: Text(strings.ukrainian)),
            ButtonSegment(value: false, label: Text(strings.english)),
          ],
          selected: {strings.uk},
          onSelectionChanged: (value) =>
              ref.read(localeProvider.notifier).set(value.single),
        ),
      ],
    ),
  );
}

class _ServerCard extends ConsumerStatefulWidget {
  const _ServerCard({required this.strings});

  final AppStrings strings;

  @override
  ConsumerState<_ServerCard> createState() => _ServerCardState();
}

class _ServerCardState extends ConsumerState<_ServerCard> {
  late final _address = TextEditingController(
    text: ref.read(serverProvider).url,
  );
  late final _token = TextEditingController(
    text: ref.read(serverProvider).token,
  );
  late final _key = TextEditingController(text: ref.read(deviceKeyProvider));
  bool _hidden = true;
  bool _busy = false;
  String? _addressError;
  String? _keyError;
  ({String text, bool success})? _outcome;

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final strings = widget.strings;
    final url = ServerSettings.normalize(_address.text);
    if (url == null || url.isEmpty) {
      setState(() {
        _addressError = strings.serverAddressInvalid;
        _outcome = null;
      });
      return;
    }
    final key = _key.text.trim();
    if (!DeviceKeyController.isUsable(key)) {
      setState(() {
        _keyError = strings.personalKeyInvalid;
        _outcome = null;
      });
      return;
    }
    _address.text = url;
    setState(() {
      _busy = true;
      _addressError = _keyError = null;
      _outcome = null;
    });
    if (key != ref.read(deviceKeyProvider)) {
      try {
        await ref.read(deviceKeyProvider.notifier).save(key);
      } on PlatformException {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _keyError = strings.personalKeyNotStored;
        });
        return;
      }
    }
    final stored = await ref
        .read(serverProvider.notifier)
        .save(ServerSettings(url: url, token: _token.text.trim()));
    if (!mounted) return;
    String text;
    var success = false;
    try {
      await checkServer(ref.read(apiProvider));
      success = true;
      text = stored ? strings.serverSaved : strings.tokenNotStored;
    } on DioException catch (error) {
      text = friendlyApiError(error, strings);
    } on FormatException catch (error) {
      text = friendlyApiError(error, strings);
    }
    if (!mounted) return;
    ref.invalidate(serverStatusProvider);
    setState(() {
      _busy = false;
      _outcome = (text: text, success: success);
    });
  }

  Future<void> _disconnect() async {
    await ref.read(serverProvider.notifier).save(const ServerSettings());
    if (!mounted) return;
    _address.clear();
    _token.clear();
    setState(() {
      _addressError = null;
      _outcome = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final palette = context.palette;
    final outcome = _outcome;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(strings.server),
          const SizedBox(height: GuardianSpace.xs),
          Text(
            strings.serverText,
            style: context.text.bodyMedium?.copyWith(color: palette.muted),
          ),
          const SizedBox(height: GuardianSpace.md),
          if (ref.watch(serverProvider).isConfigured) ...[
            _ConnectionStatus(strings: strings),
            const SizedBox(height: GuardianSpace.md),
          ],
          TextField(
            key: const Key('server-address'),
            controller: _address,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: strings.serverAddress,
              hintText: strings.serverAddressHint,
              errorText: _addressError,
              prefixIcon: const Icon(Icons.dns_outlined),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('server-token'),
            controller: _token,
            enabled: !_busy,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            decoration: InputDecoration(
              labelText: strings.serverToken,
              helperText:
                  '${strings.serverTokenHint}. '
                  '${strings.serverTokenStorage}',
              prefixIcon: const Icon(Icons.key_outlined),
              suffixIcon: IconButton(
                tooltip: _hidden ? strings.showPassword : strings.hidePassword,
                onPressed: () => setState(() => _hidden = !_hidden),
                icon: Icon(
                  _hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: GuardianSpace.sm),
          ExpansionTile(
            key: const Key('personal-key-section'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: GuardianSpace.sm),
            shape: const Border(),
            title: Text(
              strings.personalKeyTitle,
              style: context.text.bodyMedium,
            ),
            children: [
              Text(
                strings.personalKeyText,
                style: context.text.bodySmall?.copyWith(color: palette.muted),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const Key('personal-key'),
                controller: _key,
                enabled: !_busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                decoration: InputDecoration(
                  labelText: strings.personalKey,
                  errorText: _keyError,
                  errorMaxLines: 3,
                  prefixIcon: const Icon(Icons.badge_outlined),
                  suffixIcon: IconButton(
                    tooltip: strings.copy,
                    onPressed: () =>
                        copyText(context, _key.text, strings.personalKeyCopied),
                    icon: const Icon(Icons.copy_rounded),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: GuardianSpace.sm),
          Wrap(
            spacing: GuardianSpace.sm,
            runSpacing: GuardianSpace.sm,
            children: [
              PrimaryButton(
                label: strings.saveAndCheck,
                icon: Icons.cloud_sync_outlined,
                busy: _busy,
                onPressed: _save,
              ),
              if (ref.watch(serverProvider).isConfigured)
                TextButton(
                  onPressed: _busy ? null : _disconnect,
                  child: Text(strings.disconnectServer),
                ),
            ],
          ),
          if (outcome != null) ...[
            const SizedBox(height: GuardianSpace.md),
            Semantics(
              liveRegion: true,
              child: NoticePanel(
                icon: outcome.success
                    ? Icons.check_circle_outline_rounded
                    : Icons.error_outline_rounded,
                color: outcome.success ? palette.success : palette.danger,
                message: outcome.text,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// What the server answered just now, and when it last did.
class _ConnectionStatus extends ConsumerWidget {
  const _ConnectionStatus({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final status = ref.watch(serverStatusProvider);
    final seen = ref.watch(sharedPreferencesProvider).getInt(serverSeenKey);
    final failed = status.hasError;
    final (label, color, icon) = status.isLoading
        ? (strings.serverChecking, palette.info, Icons.sync_rounded)
        : failed
        ? (strings.serverUnavailable, palette.danger, Icons.cloud_off_rounded)
        : (strings.serverConnected, palette.success, Icons.cloud_done_outlined);
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusBadge(label: label, color: color, icon: icon),
              const Spacer(),
              IconButton(
                tooltip: strings.checkConnection,
                onPressed: status.isLoading
                    ? null
                    : () => ref.invalidate(serverStatusProvider),
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          if (failed && !status.isLoading)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.xs),
              child: Text(
                '${strings.reason}: ${friendlyApiError(status.error!, strings)}'
                '${ref.watch(serverProvider).isThisDevice ? '\n${strings.serverHere}' : ''}',
              ),
            ),
          const SizedBox(height: GuardianSpace.xs),
          Text(
            '${strings.lastConnection}: '
            '${seen == null ? strings.never : strings.dateTime(DateTime.fromMillisecondsSinceEpoch(seen))}',
            style: context.text.bodySmall?.copyWith(color: palette.muted),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends ConsumerWidget {
  const _HistoryCard({required this.strings});

  final AppStrings strings;

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final history = ref.read(deviceHistoryProvider);
    final confirmed = await confirmAction(
      context,
      title: strings.clearHistory,
      content: Text(
        strings.clearHistoryConfirm(history.length, onServer: false),
      ),
      confirmLabel: strings.clearHistory,
      cancelLabel: strings.cancel,
      icon: Icons.delete_sweep_outlined,
    );
    if (confirmed) await history.clear();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(deviceHistoryProvider);
    final days = ref.watch(retentionProvider);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(strings.historyStorage),
          const SizedBox(height: GuardianSpace.xs),
          ListenableBuilder(
            listenable: history,
            builder: (context, _) => Text(
              strings.storedChecks(history.length),
              style: context.text.bodyMedium?.copyWith(
                color: context.palette.muted,
              ),
            ),
          ),
          const SizedBox(height: GuardianSpace.md),
          DropdownButtonFormField<int>(
            key: ValueKey(strings.uk),
            initialValue: days,
            isExpanded: true,
            borderRadius: BorderRadius.circular(GuardianRadius.small),
            dropdownColor: context.palette.surfaceHigh,
            decoration: InputDecoration(labelText: strings.keepHistory),
            items: [
              for (final option in RetentionController.options)
                DropdownMenuItem(
                  value: option,
                  child: Text(strings.keepPeriod(option)),
                ),
            ],
            onChanged: (value) =>
                ref.read(retentionProvider.notifier).set(value!),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: ListenableBuilder(
              listenable: history,
              builder: (context, _) => TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: context.palette.danger,
                ),
                onPressed: history.length == 0
                    ? null
                    : () => _clear(context, ref),
                icon: const Icon(Icons.delete_sweep_outlined, size: 19),
                label: Text(strings.clearHistory),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(strings.privacy),
          const SizedBox(height: GuardianSpace.sm),
          for (final fact in strings.privacyFacts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 18,
                    color: palette.cyan,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(fact)),
                ],
              ),
            ),
          const SizedBox(height: GuardianSpace.sm),
          const Divider(),
          const SizedBox(height: GuardianSpace.sm),
          Text(
            '${strings.appName} · ${strings.appVersion} $appVersion',
            style: context.text.bodyMedium?.copyWith(color: palette.muted),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () => showAboutGuardian(context, strings),
                child: Text(strings.aboutApplication),
              ),
              TextButton(
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: strings.appName,
                  applicationVersion: appVersion,
                ),
                child: Text(strings.licenses),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
