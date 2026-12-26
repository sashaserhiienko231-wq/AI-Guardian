import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/mail.dart';
import '../app/protection.dart';
import '../app/providers.dart';
import '../app/strings.dart';

IconData _icon(ProtectionSource source) => switch (source) {
  ProtectionSource.rules => AppIcons.shieldHalf,
  ProtectionSource.server => AppIcons.server,
  ProtectionSource.gemini => AppIcons.sparkles,
  ProtectionSource.gmail => AppIcons.mail,
  ProtectionSource.dns => AppIcons.network,
  ProtectionSource.safeBrowsing => AppIcons.globeLock,
  ProtectionSource.blocklist => AppIcons.shieldBan,
};

(Tone, IconData) _look(SourceStatus status) => switch (status.state) {
  // Something is still missing, so it is not shown like a success.
  SourceState.connected when status.code.isNotEmpty => (
    Tone.accent,
    AppIcons.info,
  ),
  SourceState.ready ||
  SourceState.connected ||
  SourceState.verified => (Tone.success, AppIcons.circleCheck),
  SourceState.checking => (Tone.accent, AppIcons.refreshCw),
  SourceState.notConfigured => (Tone.neutral, AppIcons.circleDashed),
  SourceState.stale ||
  SourceState.authRequired ||
  SourceState.unavailable => (Tone.warning, AppIcons.triangleAlert),
  SourceState.error => (Tone.danger, AppIcons.circleAlert),
};

/// What the last real test of every source has shown.
class ProtectionPanel extends ConsumerWidget {
  const ProtectionPanel({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checking = ref.watch(sourceCheckProvider);
    final rulesVersion = ref.watch(securityEngineProvider).version;
    // A running test says nothing about the source yet.
    final sources = {
      for (final MapEntry(key: source, value: status)
          in ref.watch(protectionProvider).entries)
        source: checking.contains(source)
            ? SourceStatus(
                SourceState.checking,
                checkedAt: status.checkedAt,
                details: status.details,
              )
            : status,
    };
    return SecurityCard(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 520;
          final summary = _Summary(
            sources: sources.values.toList(),
            strings: strings,
          );
          final tiles = [
            for (final MapEntry(key: source, value: status) in sources.entries)
              _SourceTile(
                key: ValueKey(source),
                source: source,
                status: status,
                caption: _caption(source, status, rulesVersion),
                compact: compact,
                strings: strings,
              ),
          ];
          return compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    summary,
                    for (final tile in tiles) ...[const Divider(), tile],
                  ],
                )
              : CellGrid(
                  minimumWidth: 236,
                  maximumColumns: 4,
                  children: [summary, ...tiles],
                );
        },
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

/// How many sources take part, as a sentence and as a row of segments.
class _Summary extends StatelessWidget {
  const _Summary({required this.sources, required this.strings});

  final List<SourceStatus> sources;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final working = sources.where((status) => status.isWorking).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GuardianSpace.xl,
        GuardianSpace.md,
        GuardianSpace.sm,
        GuardianSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    strings.servicesTitle,
                    style: context.text.titleMedium,
                  ),
                ),
              ),
              AppIconButton(
                tooltip: strings.settings,
                onPressed: () => context.go('/settings'),
                icon: AppIcons.settings2,
              ),
            ],
          ),
          const SizedBox(height: GuardianSpace.xs),
          Text.rich(
            TextSpan(
              text: '$working',
              style: context.text.headlineLarge?.digits,
              children: [
                TextSpan(
                  text: ' ${strings.ofTotal(sources.length)}',
                  style: context.text.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: GuardianSpace.sm),
          Padding(
            padding: const EdgeInsets.only(right: GuardianSpace.md),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (final (index, status) in sources.indexed) ...[
                    if (index > 0) const SizedBox(width: 3),
                    Expanded(
                      child: AnimatedContainer(
                        duration: Motion.of(context, Motion.normal),
                        height: 5,
                        decoration: BoxDecoration(
                          color: status.state == SourceState.notConfigured
                              ? context.palette.outlineStrong
                              : _look(status).$1.of(context),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One source: its real state first, then what is known about it.
class _SourceTile extends StatelessWidget {
  const _SourceTile({
    super.key,
    required this.source,
    required this.status,
    required this.caption,
    required this.compact,
    required this.strings,
  });

  final ProtectionSource source;
  final SourceStatus status;
  final String caption;

  /// One line in a list instead of a cell.
  final bool compact;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final (tone, icon) = _look(status);
    final off = status.state == SourceState.notConfigured;
    // Large text needs the whole width of the line.
    final large = MediaQuery.textScalerOf(context).scale(10) > 11.5;
    final name = Text(
      strings.sourceName(source),
      style: context.text.titleSmall,
    );
    final state = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: tone.of(context)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            strings.sourceState(status.state),
            style: context.text.labelMedium?.copyWith(
              color: tone.of(context),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    final facts = [
      if (caption.isNotEmpty) Text(caption, style: context.text.labelSmall),
      if (status.checkedAt case final time?)
        Tooltip(
          message: strings.testedAt,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.clock, size: 12, color: context.palette.faint),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  strings.dateTime(time),
                  style: context.text.labelSmall,
                ),
              ),
            ],
          ),
        ),
    ];
    final tile = IconTile(
      _icon(source),
      tone: off ? Tone.neutral : tone,
      size: 32,
    );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => showGuardianPanel<void>(
          context,
          title: strings.sourceName(source),
          closeLabel: strings.close,
          builder: (_) => _SourceDetails(source: source),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? GuardianSpace.lg : GuardianSpace.xl,
            vertical: compact ? GuardianSpace.md : GuardianSpace.lg,
          ),
          child: compact
              ? Row(
                  children: [
                    tile,
                    const SizedBox(width: GuardianSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [name, if (large) state, ...facts],
                      ),
                    ),
                    if (!large) ...[
                      const SizedBox(width: GuardianSpace.sm),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: state,
                      ),
                    ],
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        tile,
                        const SizedBox(width: 10),
                        Expanded(child: name),
                        Icon(
                          AppIcons.chevronRight,
                          size: 15,
                          color: context.palette.faint,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    state,
                    const SizedBox(height: 5),
                    ...facts,
                  ],
                ),
        ),
      ),
    );
  }
}

/// Which of [sources] really take part in a check right now.
class SourceBadges extends ConsumerWidget {
  const SourceBadges({super.key, required this.sources, required this.strings});

  final List<ProtectionSource> sources;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final states = ref.watch(protectionProvider);
    return Wrap(
      spacing: GuardianSpace.sm,
      runSpacing: GuardianSpace.sm,
      children: [
        for (final source in sources)
          if (states[source] case final status?)
            Tooltip(
              message: strings.sourceState(status.state),
              child: StatusBadge(
                label: strings.sourceName(source),
                tone: status.isWorking ? Tone.success : Tone.neutral,
                icon: _look(status).$2,
              ),
            ),
      ],
    );
  }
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
    final status = ref.watch(protectionProvider)[source]!;
    final busy = ref.watch(sourceCheckProvider).contains(source);
    final (tone, icon) = _look(status);
    final needsServer = status.code == 'needs_server';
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
        ? strings.sourceSetup(source, needsServer: needsServer)
        : const <String>[];
    final facts = _facts(strings, status);
    const gap = SizedBox(height: GuardianSpace.lg);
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
              tone: busy ? Tone.accent : tone,
              icon: busy ? AppIcons.refreshCw : icon,
            ),
          ),
        ),
        const SizedBox(height: GuardianSpace.md),
        Text(
          strings.sourceAbout(source),
          style: context.text.bodyMedium?.copyWith(
            color: context.palette.muted,
          ),
        ),
        if (reason != null) ...[
          gap,
          NotificationCard(icon: icon, tone: tone, message: reason),
        ],
        if (_error case final error?) ...[
          gap,
          NotificationCard(
            tone: Tone.danger,
            message: source == ProtectionSource.gmail
                ? mailError(error, strings)
                : assistantError(error, strings),
          ),
        ],
        if (facts.isNotEmpty) ...[
          gap,
          InsetPanel(
            child: Column(
              children: [
                for (final (name, value) in facts)
                  FactRow(label: name, value: value),
              ],
            ),
          ),
        ],
        if (steps.isNotEmpty) gap,
        for (final (index, step) in steps.indexed)
          _SetupStep(number: index + 1, text: step),
        gap,
        _actions(strings, status, busy: busy, needsServer: needsServer),
      ],
    );
  }

  Widget _actions(
    AppStrings strings,
    SourceStatus status, {
    required bool busy,
    required bool needsServer,
  }) {
    final source = widget.source;
    final controller = ref.read(sourceCheckProvider.notifier);
    return Wrap(
      spacing: GuardianSpace.sm,
      runSpacing: GuardianSpace.sm,
      children: [
        if (source == ProtectionSource.gemini &&
            !needsServer &&
            status.state != SourceState.notConfigured)
          PrimaryButton(
            label: strings.askGemini,
            icon: AppIcons.sparkles,
            busy: busy,
            onPressed: () => _run(controller.askGemini),
          ),
        if (source == ProtectionSource.gmail &&
            status.state == SourceState.authRequired &&
            status.code != 'server_token')
          PrimaryButton(
            label: strings.connectGmail,
            icon: AppIcons.logIn,
            onPressed: () => _open('/email'),
          )
        else if (!needsServer)
          SecondaryButton(
            onPressed: busy ? null : () => _run(() => controller.check(source)),
            icon: AppIcons.refreshCw,
            label: strings.checkAgain,
          ),
        if (source != ProtectionSource.rules)
          TextButton(
            onPressed: () => _open(
              source == ProtectionSource.gmail && !needsServer
                  ? '/email'
                  : source == ProtectionSource.gemini && !needsServer
                  ? '/settings?part=gemini'
                  : '/settings?part=server',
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

class _SetupStep extends StatelessWidget {
  const _SetupStep({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: GuardianSpace.md),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 28,
          child: Text(
            '$number.',
            style: context.text.titleSmall?.copyWith(
              color: context.palette.accent,
            ),
          ),
        ),
        Expanded(child: SelectableText(text, style: context.text.bodyMedium)),
      ],
    ),
  );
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
      padding: const EdgeInsets.only(bottom: GuardianSpace.lg),
      child: NotificationCard(
        icon: AppIcons.mailCheck,
        title: strings.ownGmailTitle,
        message: strings.ownGmailText,
        action: Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.xs,
          children: [
            SecondaryButton(
              onPressed: () => context.go('/email'),
              icon: AppIcons.logIn,
              label: strings.connectGmail,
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
