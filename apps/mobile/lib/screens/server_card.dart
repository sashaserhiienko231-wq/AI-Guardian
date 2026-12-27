import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/mail.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/api_client.dart';
import 'password_generator_card.dart' show VisibilityButton;
import 'shared_widgets.dart';

/// The address of the server, its token and the key of this person.
class ServerCard extends ConsumerStatefulWidget {
  const ServerCard({super.key, required this.strings});

  final AppStrings strings;

  @override
  ConsumerState<ServerCard> createState() => _ServerCardState();
}

class _ServerCardState extends ConsumerState<ServerCard> {
  late final _address = TextEditingController(text: _knownAddress);
  late final _token = TextEditingController(
    text: ref.read(serverProvider).token,
  );
  late final _key = TextEditingController(text: ref.read(deviceKeyProvider));
  bool _hidden = true;
  bool _busy = false;
  String? _addressError;
  String? _keyError;
  ({String text, bool success})? _outcome;
  int _addressLength = 0;

  @override
  void initState() {
    super.initState();
    _address.addListener(_addressChanged);
  }

  String get _knownAddress {
    final url = ref.read(serverProvider).url;
    return url.isEmpty ? suggestedServer : url;
  }

  /// Divides a pasted invitation at once, so that the token is not left visible.
  /// Where a typed one ends is only known when the person saves it.
  void _addressChanged() {
    final text = _address.text;
    final added = text.length - _addressLength;
    _addressLength = text.length;
    // Behind the cursor stands the rest of the old address, if it was not selected.
    final end = _address.selection.end;
    if (added > 1 && end > 0) _divideInvitation(text.substring(0, end));
  }

  void _divideInvitation(String text) {
    final invitation = ServerSettings.invitation(text);
    if (invitation == null) return;
    _token.text = invitation.token;
    _address.text = invitation.url;
  }

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final strings = widget.strings;
    _divideInvitation(_address.text);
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

  Future<void> _copyKey() async {
    await ref.read(passwordClipboardProvider).copy(_key.text);
    if (!mounted) return;
    final strings = widget.strings;
    showNotice(
      context,
      kIsWeb ? strings.personalKeyCopiedInBrowser : strings.personalKeyCopied,
      icon: AppIcons.check,
    );
  }

  Future<void> _deleteData() async {
    final strings = widget.strings;
    if (!await confirmAction(
          context,
          title: strings.deleteServerData,
          content: Text(strings.deleteServerDataText),
          confirmLabel: strings.deleteServerData,
          cancelLabel: strings.cancel,
          icon: AppIcons.trash2,
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _outcome = null;
    });
    final server = ref.read(serverProvider.notifier);
    ({String text, bool success}) outcome;
    try {
      final answer = await ref.read(apiProvider).delete('/api/v1/me');
      // Also when the person has left this page: it was promised.
      await server.save(const ServerSettings());
      if (!mounted) return;
      _clearFields();
      outcome = (
        text: [
          strings.serverDataDeleted,
          if (answer case {'revoked': false}) strings.gmailDisconnectedHere,
        ].join(' '),
        success: true,
      );
    } on DioException catch (error) {
      outcome = (text: friendlyApiError(error, strings), success: false);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
    });
  }

  Future<void> _disconnect() async {
    await ref.read(serverProvider.notifier).save(const ServerSettings());
    if (mounted) setState(_clearFields);
  }

  void _clearFields() {
    _address.text = _knownAddress;
    _token.clear();
    _addressError = null;
    _outcome = null;
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final configured = ref.watch(serverProvider).isConfigured;
    final outcome = _outcome;
    final withoutMail =
        configured && ref.watch(mailProvider).status?.connected == false;
    return SettingsSection(
      title: strings.server,
      icon: AppIcons.server,
      subtitle: strings.serverText,
      children: [
        if (configured)
          _ConnectionStatus(strings: strings)
        else
          ExplainedLine(icon: AppIcons.serverOff, title: strings.serverMissing),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              fieldKey: const Key('server-address'),
              controller: _address,
              enabled: !_busy,
              label: strings.serverAddress,
              hint: strings.serverAddressHint,
              error: _addressError,
              icon: AppIcons.globe,
              mono: true,
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: GuardianSpace.lg),
            AppTextField(
              fieldKey: const Key('server-token'),
              controller: _token,
              enabled: !_busy,
              label: strings.serverToken,
              helper:
                  '${strings.serverTokenHint}. '
                  '${kIsWeb ? strings.serverTokenInBrowser : strings.serverTokenStorage}',
              icon: AppIcons.keyRound,
              mono: true,
              secret: true,
              obscure: _hidden,
              trailing: VisibilityButton(
                hidden: _hidden,
                strings: strings,
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
          ],
        ),
        Disclosure(
          title: strings.personalKeyTitle,
          icon: AppIcons.monitorSmartphone,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(strings.personalKeyText, style: context.text.bodySmall),
              const SizedBox(height: GuardianSpace.md),
              AppTextField(
                fieldKey: const Key('personal-key'),
                controller: _key,
                enabled: !_busy,
                label: strings.personalKey,
                error: _keyError,
                icon: AppIcons.fingerprintPattern,
                mono: true,
                secret: true,
                obscure: true,
                trailing: AppIconButton(
                  icon: AppIcons.copy,
                  tooltip: strings.copy,
                  onPressed: _copyKey,
                ),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: GuardianSpace.sm,
              runSpacing: GuardianSpace.sm,
              children: [
                PrimaryButton(
                  label: strings.saveAndCheck,
                  icon: AppIcons.plugZap,
                  busy: _busy,
                  onPressed: _save,
                ),
                if (configured) ...[
                  SecondaryButton(
                    label: strings.disconnectServer,
                    icon: AppIcons.unplug,
                    onPressed: _busy ? null : _disconnect,
                  ),
                  SecondaryButton(
                    label: strings.deleteServerData,
                    icon: AppIcons.trash2,
                    tone: Tone.danger,
                    onPressed: _busy ? null : _deleteData,
                  ),
                ],
              ],
            ),
            if (outcome != null) ...[
              const SizedBox(height: GuardianSpace.md),
              Semantics(
                liveRegion: true,
                child: NotificationCard(
                  icon: outcome.success
                      ? AppIcons.circleCheck
                      : AppIcons.circleAlert,
                  tone: outcome.success ? Tone.success : Tone.danger,
                  message: outcome.text,
                  action: outcome.success && withoutMail
                      ? SecondaryButton(
                          icon: AppIcons.logIn,
                          label: strings.connectGmail,
                          onPressed: () => context.go('/email'),
                        )
                      : null,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// What the server answered just now, and when it last did.
class _ConnectionStatus extends ConsumerWidget {
  const _ConnectionStatus({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(serverStatusProvider);
    final seen = ref.watch(sharedPreferencesProvider).getInt(serverSeenKey);
    final failed = status.hasError;
    final (label, tone, icon) = switch (status) {
      AsyncValue(isLoading: true) => (
        strings.serverChecking,
        Tone.accent,
        AppIcons.refreshCw,
      ),
      AsyncValue(
        error: DioException(response: Response(statusCode: 401 || 403)),
      ) =>
        (strings.serverUnauthorized, Tone.warning, AppIcons.lockKeyhole),
      AsyncValue(hasError: true) => (
        strings.serverUnavailable,
        Tone.danger,
        AppIcons.serverOff,
      ),
      _ => (strings.serverConnected, Tone.success, AppIcons.circleCheck),
    };
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: GuardianSpace.md,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(label: label, tone: tone, icon: icon),
                    Text(
                      '${strings.lastConnection}: '
                      '${seen == null ? strings.never : strings.dateTime(DateTime.fromMillisecondsSinceEpoch(seen))}',
                      style: context.text.labelSmall,
                    ),
                  ],
                ),
              ),
              AppIconButton(
                icon: AppIcons.refreshCw,
                tooltip: strings.checkConnection,
                onPressed: status.isLoading
                    ? null
                    : () => ref.invalidate(serverStatusProvider),
              ),
            ],
          ),
          if (status.isLoading)
            const SlowServerHint()
          else if (failed)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.sm),
              child: Text(
                '${strings.reason}: ${friendlyApiError(status.error!, strings)}'
                '${ref.watch(serverProvider).isThisDevice ? '\n${strings.serverHere}' : ''}',
                style: context.text.bodySmall?.copyWith(
                  color: context.palette.text,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
