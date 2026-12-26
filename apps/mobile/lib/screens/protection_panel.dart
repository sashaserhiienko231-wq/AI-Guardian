import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/mail.dart';
import '../app/protection.dart';
import '../app/providers.dart';
import '../app/strings.dart';

IconData _icon(ProtectionSource source) => switch (source) {
  ProtectionSource.rules => Icons.rule_rounded,
  ProtectionSource.server => Icons.cloud_outlined,
  ProtectionSource.gemini => Icons.auto_awesome_outlined,
  ProtectionSource.gmail => Icons.alternate_email_rounded,
  ProtectionSource.dns => Icons.dns_outlined,
  ProtectionSource.safeBrowsing => Icons.travel_explore_rounded,
  ProtectionSource.blocklist => Icons.block_rounded,
};

(Color, IconData) _look(SourceStatus status, GuardianPalette palette) =>
    switch (status.state) {
      // Something is still missing, so it is not shown like a success.
      SourceState.connected when status.code.isNotEmpty => (
        palette.info,
        Icons.info_outline_rounded,
      ),
      SourceState.ready || SourceState.connected || SourceState.verified => (
        palette.success,
        Icons.check_circle_outline_rounded,
      ),
      SourceState.checking => (palette.info, Icons.sync_rounded),
      SourceState.notConfigured => (
        palette.muted,
        Icons.remove_circle_outline_rounded,
      ),
      SourceState.stale ||
      SourceState.authRequired ||
      SourceState.unavailable => (palette.warning, Icons.warning_amber_rounded),
      SourceState.error => (palette.danger, Icons.error_outline_rounded),
    };

/// What the last real test of every source has shown.
class ProtectionPanel extends ConsumerWidget {
  const ProtectionPanel({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final sources = ref.watch(protectionProvider);
    final checking = ref.watch(sourceCheckProvider);
    final rulesVersion = ref.watch(securityEngineProvider).version;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(
            strings.servicesTitle,
            trailing: IconButton(
              tooltip: strings.settings,
              onPressed: () => context.go('/settings'),
              icon: const Icon(Icons.settings_outlined, size: 20),
            ),
          ),
          for (final MapEntry(key: source, value: status) in sources.entries)
            InkWell(
              key: ValueKey(source),
              borderRadius: BorderRadius.circular(GuardianRadius.small),
              onTap: () => showGuardianPanel<void>(
                context,
                title: strings.sourceName(source),
                closeLabel: strings.close,
                builder: (_) => _SourceDetails(source: source),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    Icon(_icon(source), size: 19, color: palette.muted),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.sourceName(source),
                            style: context.text.bodyMedium,
                          ),
                          if (_caption(source, status, rulesVersion)
                              case final caption when caption.isNotEmpty)
                            Text(
                              caption,
                              style: context.text.bodySmall?.copyWith(
                                color: palette.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: GuardianSpace.sm),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Text(
                        checking.contains(source)
                            ? strings.sourceState(SourceState.checking)
                            : strings.sourceState(status.state),
                        textAlign: TextAlign.end,
                        style: context.text.labelMedium?.copyWith(
                          color: checking.contains(source)
                              ? palette.info
                              : _look(status, palette).$1,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: palette.muted,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _caption(
    ProtectionSource source,
    SourceStatus status,
    String rulesVersion,
  ) => switch (source) {
    ProtectionSource.rules => strings.rulesVersion(rulesVersion),
    ProtectionSource.gemini => status.details['model']?.toString() ?? '',
    ProtectionSource.gmail when status.checkedAt != null =>
      '${strings.mailLastCheck}: ${strings.dateTime(status.checkedAt!)}',
    ProtectionSource.blocklist => switch (SourceStatus.time(
      status.details['updated_at'],
    )) {
      final updated? => strings.listUpdated(updated),
      null => strings.additionalSource,
    },
    ProtectionSource.safeBrowsing => strings.additionalSource,
    _ => '',
  };
}

/// The result of the last test, its reason, and what to do about it.
class _SourceDetails extends ConsumerStatefulWidget {
  const _SourceDetails({required this.source});

  final ProtectionSource source;

  @override
  ConsumerState<_SourceDetails> createState() => _SourceDetailsState();
}

class _SourceDetailsState extends ConsumerState<_SourceDetails> {
  Object? _error;

  Future<void> _run(Future<Object?> Function() test) async {
    setState(() => _error = null);
    final error = await test();
    if (mounted) setState(() => _error = error);
  }

  void _open(String page) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(page);
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final strings = ref.watch(stringsProvider);
    final palette = context.palette;
    final status = ref.watch(protectionProvider)[source]!;
    final busy = ref.watch(sourceCheckProvider).contains(source);
    final controller = ref.read(sourceCheckProvider.notifier);
    final (color, icon) = _look(status, palette);
    final reason =
        source == ProtectionSource.gmail && status.code == 'not_configured'
        ? strings.mailMissing(
            ref.watch(mailProvider).status?.missing ?? const [],
          )
        : strings.sourceReason(source, status.code);
    final steps =
        status.state == SourceState.notConfigured ||
            status.code == 'invalid_key' ||
            status.code == 'api_disabled'
        ? strings.sourceSetup(
            source,
            needsServer: status.code == 'needs_server',
          )
        : const <String>[];
    final needsServer = status.code == 'needs_server';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            liveRegion: true,
            child: StatusBadge(
              label: strings.sourceState(
                busy ? SourceState.checking : status.state,
              ),
              color: busy ? palette.info : color,
              icon: busy ? Icons.sync_rounded : icon,
            ),
          ),
        ),
        const SizedBox(height: GuardianSpace.md),
        Text(strings.sourceAbout(source)),
        if (reason != null) ...[
          const SizedBox(height: GuardianSpace.md),
          NoticePanel(icon: icon, color: color, message: reason),
        ],
        if (_error case final error?) ...[
          const SizedBox(height: GuardianSpace.md),
          NoticePanel(
            icon: Icons.error_outline_rounded,
            color: palette.danger,
            message: source == ProtectionSource.gmail
                ? mailError(error, strings)
                : assistantError(error, strings),
          ),
        ],
        const SizedBox(height: GuardianSpace.md),
        for (final (name, value) in _facts(strings, status))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text.rich(
              TextSpan(
                text: '$name: ',
                style: context.text.bodyMedium?.copyWith(color: palette.muted),
                children: [
                  TextSpan(text: value, style: context.text.bodyMedium),
                ],
              ),
            ),
          ),
        for (final (index, step) in steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: GuardianSpace.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 24, child: Text('${index + 1}.')),
                Expanded(child: SelectableText(step)),
              ],
            ),
          ),
        const SizedBox(height: GuardianSpace.sm),
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            if (source == ProtectionSource.gemini &&
                !needsServer &&
                status.state != SourceState.notConfigured)
              PrimaryButton(
                label: strings.askGemini,
                icon: Icons.bolt_rounded,
                busy: busy,
                onPressed: () => _run(controller.askGemini),
              ),
            if (source == ProtectionSource.gmail &&
                status.state == SourceState.authRequired &&
                status.code != 'server_token')
              PrimaryButton(
                label: strings.connectGmail,
                icon: Icons.login_rounded,
                onPressed: () => _open('/email'),
              )
            else if (!needsServer)
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => _run(() => controller.check(source)),
                icon: const Icon(Icons.refresh_rounded, size: 19),
                label: Text(strings.checkAgain),
              ),
            if (source != ProtectionSource.rules)
              TextButton(
                onPressed: () => _open(
                  source == ProtectionSource.gmail && !needsServer
                      ? '/email'
                      : '/settings',
                ),
                child: Text(
                  source == ProtectionSource.gmail && !needsServer
                      ? strings.mailTitle
                      : source == ProtectionSource.gemini && !needsServer
                      ? strings.geminiAnswers
                      : strings.serverSettings,
                ),
              ),
          ],
        ),
      ],
    );
  }

  List<(String, String)> _facts(AppStrings strings, SourceStatus status) {
    final details = status.details;
    final verified = SourceStatus.time(details['verified_at']);
    final assistant = ref.watch(serverStatusProvider).value?.assistant ?? '';
    return [
      if (widget.source == ProtectionSource.rules)
        (strings.version, ref.watch(securityEngineProvider).version),
      if (widget.source == ProtectionSource.server &&
          status.code != 'needs_server')
        (strings.serverAddress, ref.watch(serverProvider).url),
      if (details['model'] case final String model) (strings.model, model),
      if (widget.source == ProtectionSource.gemini &&
          details['active'] == false &&
          assistant.isNotEmpty)
        (strings.assistantAnswers, strings.assistantName(assistant)),
      if (verified != null) (strings.lastAnswer, strings.dateTime(verified)),
      if (details['domains'] case final int domains when domains > 0)
        (strings.sitesInLists, strings.number(domains)),
      if (details['sources'] case final List sources)
        for (final item in sources.whereType<Map>())
          (
            item['name']?.toString() ?? '',
            strings.listState(
              domains: item['domains'] as int? ?? 0,
              updated: SourceStatus.time(item['updated_at']),
              current: item['current'] == true,
              error: item['error']?.toString() ?? '',
            ),
          ),
      if (details['own_domains'] case final int own when own > 0)
        (strings.ownList, strings.number(own)),
      if (status.checkedAt case final time?)
        (
          strings.testedAt,
          [
            strings.dateTime(time),
            if (status.latency case final latency?)
              strings.milliseconds(latency.inMilliseconds),
          ].join(' · '),
        ),
    ];
  }
}

/// Everybody connects an own mailbox, so the first screen offers it once.
class GmailInvitation extends ConsumerStatefulWidget {
  const GmailInvitation({super.key, required this.strings});

  final AppStrings strings;

  @override
  ConsumerState<GmailInvitation> createState() => _GmailInvitationState();
}

class _GmailInvitationState extends ConsumerState<GmailInvitation> {
  static const _key = 'gmail_invitation_closed';

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final preferences = ref.watch(sharedPreferencesProvider);
    final status = ref.watch(mailProvider).status;
    final waiting =
        !ref.watch(serverProvider).isConfigured ||
        (status != null && !status.connected);
    if (!waiting || (preferences.getBool(_key) ?? false)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: NoticePanel(
        icon: Icons.mark_email_read_outlined,
        color: context.palette.cyan,
        title: strings.ownGmailTitle,
        message: strings.ownGmailText,
        action: Wrap(
          children: [
            TextButton(
              onPressed: () => context.go('/email'),
              child: Text(strings.connectGmail),
            ),
            TextButton(
              onPressed: () async {
                await preferences.setBool(_key, true);
                if (mounted) setState(() {});
              },
              child: Text(strings.notNow),
            ),
          ],
        ),
      ),
    );
  }
}
