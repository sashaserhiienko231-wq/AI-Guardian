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

/// For whoever looks for the cause, for example `HTTP 400 · API_KEY_INVALID`.
String _errorCode(SourceStatus status) {
  if (status.state != SourceState.error &&
      status.state != SourceState.unavailable) {
    return '';
  }
  final reason = status.details['reason']?.toString() ?? '';
  return [
    if (status.details['http_status'] case final int http) 'HTTP $http',
    if (reason.isEmpty) status.code else reason,
  ].join(' · ');
}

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
                onCheck:
                    source == ProtectionSource.safeBrowsing &&
                        status.code != 'needs_server'
                    ? () => _check(context, ref, source)
                    : null,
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

  /// The card may look the same afterwards, so the result is also told.
  Future<void> _check(
    BuildContext context,
    WidgetRef ref,
    ProtectionSource source,
  ) async {
    final error = await ref.read(sourceCheckProvider.notifier).check(source);
    if (!context.mounted) return;
    final status = ref.read(protectionProvider)[source]!;
    final code = _errorCode(status);
    showNotice(
      context,
      error != null
          ? assistantError(error, strings)
          : [
              strings.checkResult(source, status),
              if (code.isNotEmpty) code,
            ].join(' · '),
      icon: error != null ? AppIcons.circleAlert : _look(status).$2,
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
    ProtectionSource.safeBrowsing => switch (status.details) {
      {'api_version': _} when status.code.isNotEmpty => strings.checkResult(
        source,
        status,
      ),
      {'api_version': final version, 'answer_ms': final time} => [
        'API $version',
        if (time is int) strings.milliseconds(time),
      ].join(' · '),
      _ => strings.additionalSource,
    },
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
    this.onCheck,
  });

  final ProtectionSource source;
  final SourceStatus status;
  final String caption;

  /// One line in a list instead of a cell.
  final bool compact;
  final AppStrings strings;

  /// Adds buttons to the card, for a source that depends on a key.
  final VoidCallback? onCheck;

  void _open(BuildContext context, {bool setup = false}) =>
      showGuardianPanel<void>(
        context,
        title: strings.sourceName(source),
        closeLabel: strings.close,
        builder: (_) => _SourceDetails(source: source, setup: setup),
      );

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
    final actions = onCheck == null
        ? null
        // A second press on the busy button must not open the card behind it.
        : GestureDetector(
            excludeFromSemantics: true,
            onTap: () {},
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconButton(
                  icon: AppIcons.refreshCw,
                  tooltip: strings.checkAgain,
                  busy: status.state == SourceState.checking,
                  onPressed: onCheck,
                ),
                AppIconButton(
                  icon: AppIcons.settings2,
                  tooltip: strings.setUpKey,
                  onPressed: () => _open(context, setup: true),
                ),
              ],
            ),
          );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => _open(context),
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
                    if (!large || actions != null) ...[
                      const SizedBox(width: GuardianSpace.sm),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [if (!large) state, ?actions],
                        ),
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
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: facts,
                          ),
                        ),
                        ?actions,
                      ],
                    ),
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
  const _SourceDetails({required this.source, this.setup = false});

  final ProtectionSource source;

  /// Shows the steps also while the source works.
  final bool setup;

  @override
  ConsumerState<_SourceDetails> createState() => _SourceDetailsState();
}

class _SourceDetailsState extends ConsumerState<_SourceDetails> {
  late bool _setup = widget.setup;
  Object? _error;

  /// When the check that the person asked for has ended.
  DateTime? _answeredAt;

  Future<void> _run(Future<Object?> Function() test) async {
    final error = await test();
    if (!mounted) return;
    setState(() {
      _error = error;
      _answeredAt = DateTime.now();
    });
    // The result pushes the buttons down, and both have to stay in view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: 1);
    });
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
        _setup ||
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
        if (_answeredAt case final time?) ...[
          gap,
          _outcome(strings, status, time, busy: busy),
        ],
        gap,
        _actions(
          strings,
          status,
          busy: busy,
          needsServer: needsServer,
          setup: steps.isNotEmpty,
        ),
      ],
    );
  }

  /// Answers every press of the button, also when nothing has changed.
  Widget _outcome(
    AppStrings strings,
    SourceStatus status,
    DateTime time, {
    required bool busy,
  }) {
    final source = widget.source;
    final (tone, icon) = _look(status);
    final code = _errorCode(status);
    return Semantics(
      liveRegion: true,
      child: Reveal(
        key: ValueKey(busy ? null : time),
        child: switch (_error) {
          _ when busy => NotificationCard(
            icon: AppIcons.refreshCw,
            title: strings.sourceState(SourceState.checking),
            message: strings.sourceName(source),
          ),
          final error? => NotificationCard(
            tone: Tone.danger,
            message: source == ProtectionSource.gmail
                ? mailError(error, strings)
                : assistantError(error, strings),
          ),
          null => NotificationCard(
            tone: tone,
            icon: icon,
            title: strings.checkResult(source, status),
            message: [
              strings.clock(time, seconds: true),
              if (code.isNotEmpty) code,
            ].join(' · '),
          ),
        },
      ),
    );
  }

  Widget _actions(
    AppStrings strings,
    SourceStatus status, {
    required bool busy,
    required bool needsServer,
    required bool setup,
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
            busy: busy,
            onPressed: () => _run(() => controller.check(source)),
            icon: AppIcons.refreshCw,
            label: strings.checkAgain,
          ),
        if (source == ProtectionSource.safeBrowsing && !needsServer && !setup)
          TextButton(
            onPressed: () => setState(() => _setup = true),
            child: Text(strings.setUpKey),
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
      if (widget.source == ProtectionSource.safeBrowsing &&
          status.code != 'needs_server')
        ..._path(strings, status),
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

  /// Every step from this device to Google, so that the broken one is visible.
  List<(String, String)> _path(AppStrings strings, SourceStatus status) {
    final server = ref.watch(protectionProvider)[ProtectionSource.server]!;
    final details = status.details;
    final success = SourceStatus.time(details['last_success_at']);
    final answer = [
      if (details['http_status'] case final int http) 'HTTP $http',
      if (details['answer_ms'] case final int time) strings.milliseconds(time),
    ].join(' · ');
    return [
      (
        strings.server,
        '${strings.sourceState(server.state)} · ${ref.watch(serverProvider).url}',
      ),
      // An older server does not tell the rest.
      if (details['api_version'] case final String version) ...[
        (strings.serverKey, strings.keyLoaded(details['key_loaded'] == true)),
        (strings.apiVersion, version),
        (
          strings.requestToGoogle,
          strings.requestSent(details['request_sent'] == true),
        ),
        (strings.answerOfGoogle, answer.isEmpty ? strings.noAnswer : answer),
        if (success != null) (strings.lastSuccess, strings.dateTime(success)),
        if (details['last_error'] case final Map failure)
          (
            strings.lastError,
            _failure(strings, SourceStatus.fromJson(failure)),
          ),
      ],
    ];
  }

  String _failure(AppStrings strings, SourceStatus last) => [
    if (SourceStatus.time(last.details['at']) case final time?)
      strings.dateTime(time),
    strings.checkResult(widget.source, last),
    _errorCode(last),
  ].join(' · ');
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

/// What is missing for the whole protection: first a server, then the own
/// mailbox. The first screen offers each of them until it is declined.
class NextStep extends ConsumerStatefulWidget {
  const NextStep({super.key, required this.strings});

  final AppStrings strings;

  @override
  ConsumerState<NextStep> createState() => _NextStepState();
}

class _NextStepState extends ConsumerState<NextStep> {
  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final preferences = ref.watch(sharedPreferencesProvider);
    final status = ref.watch(mailProvider).status;
    final server = ref.watch(serverProvider).isConfigured;
    final (closed, icon, title, text, button, page) = server
        ? (
            'gmail_invitation_closed',
            AppIcons.mailCheck,
            strings.ownGmailTitle,
            strings.ownGmailText,
            strings.connectGmail,
            '/email',
          )
        : (
            'server_invitation_closed',
            AppIcons.server,
            strings.fullProtection,
            strings.connectServerText,
            strings.connectServer,
            '/settings?part=server',
          );
    final done = server && (status == null || status.connected);
    if (done || (preferences.getBool(closed) ?? false)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: GuardianSpace.lg),
      child: NotificationCard(
        icon: icon,
        title: title,
        message: text,
        action: Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.xs,
          children: [
            SecondaryButton(
              onPressed: () => context.go(page),
              icon: AppIcons.logIn,
              label: button,
            ),
            TextButton(
              onPressed: () async {
                await preferences.setBool(closed, true);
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
