import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/learning_progress.dart';
import '../app/mail.dart';
import '../app/protection.dart';
import '../app/providers.dart';
import '../app/server_history.dart';
import '../app/strings.dart';
import '../services/process_scanner.dart';
import '../services/scan_report.dart';
import 'dashboard_analytics.dart';
import 'protection_panel.dart';
import 'shared_widgets.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final configured = ref.watch(serverProvider).isConfigured;
    final useServer = configured && ref.watch(serverHistoryProvider);
    final server = useServer ? ref.watch(serverDashboardProvider) : null;
    final history = ref.watch(deviceHistoryProvider);
    final sources = ref.watch(protectionProvider).values;
    final working = sources.where((status) => status.isWorking).length;

    void refresh() {
      ref.invalidate(serverDashboardProvider);
      ref.invalidate(serverEntriesProvider);
      ref.invalidate(serverStatusProvider);
    }

    return PageScaffold(
      title: strings.overview,
      subtitle:
          '${strings.greeting(DateTime.now())}! '
          '${strings.sourcesWorking(working, sources.length)}.',
      scope: configured ? SourceSwitch(strings: strings) : null,
      actions: [
        if (configured)
          AppIconButton(
            icon: AppIcons.refreshCw,
            tooltip: strings.refresh,
            onPressed: refresh,
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (server case AsyncError(:final error)) ...[
            NotificationCard(
              icon: AppIcons.serverOff,
              tone: Tone.warning,
              title: strings.dashboardServerError,
              message:
                  '${friendlyApiError(error, strings)} '
                  '${strings.dashboardServerErrorText}',
              action: SecondaryButton(
                icon: AppIcons.refreshCw,
                onPressed: refresh,
                label: strings.retry,
              ),
            ),
            const SizedBox(height: GuardianSpace.lg),
          ],
          if (server != null && server.isLoading && !server.hasValue)
            LoadingState(label: strings.loading, count: 3, height: 150)
          else if (server case AsyncData(:final value))
            _DashboardBody(data: value, onServer: true, strings: strings)
          else
            ListenableBuilder(
              listenable: history,
              builder: (context, _) => _DashboardBody(
                data: DashboardData.ofDevice(history),
                onServer: false,
                strings: strings,
              ),
            ),
        ],
      ),
    );
  }
}

/// Chooses between the checks of this device and the history of the server.
class SourceSwitch extends ConsumerWidget {
  const SourceSwitch({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppSegments<bool>(
    expanded: MediaQuery.sizeOf(context).width < 600,
    value: ref.watch(serverHistoryProvider),
    items: {
      false: (strings.thisDevice, AppIcons.monitorSmartphone),
      true: (strings.server, AppIcons.server),
    },
    onChanged: ref.read(serverHistoryProvider.notifier).useServer,
  );
}

class _DashboardBody extends ConsumerWidget {
  const _DashboardBody({
    required this.data,
    required this.onServer,
    required this.strings,
  });

  static const _gap = SizedBox(height: GuardianSpace.lg);

  final DashboardData data;
  final bool onServer;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final empty = data.statistics.total == 0;
    final mailThreats = ref.watch(mailProvider).status?.threats ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mailThreats > 0) ...[
          Reveal(
            child: NotificationCard(
              icon: AppIcons.mailWarning,
              tone: Tone.danger,
              message: strings.dangerousMail(mailThreats),
              action: SecondaryButton(
                label: strings.viewAll,
                onPressed: () => context.go('/email'),
              ),
            ),
          ),
          _gap,
        ],
        Reveal(
          child: _SecurityOverview(data: data, strings: strings),
        ),
        _gap,
        GmailInvitation(strings: strings),
        Reveal(order: 1, child: ProtectionPanel(strings: strings)),
        _gap,
        if (!empty) ...[
          Reveal(
            order: 2,
            child: DashboardAnalytics(onServer: onServer, strings: strings),
          ),
          _gap,
        ],
        if (empty)
          _LearningCard(strings: strings)
        else
          SplitLayout(
            primary: _EntriesCard(
              title: strings.recentActivity,
              entries: data.recent,
              strings: strings,
              showAll: true,
            ),
            secondary: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _EntriesCard(
                  title: strings.latestWarnings,
                  entries: data.warnings,
                  strings: strings,
                  emptyText: strings.noWarnings,
                ),
                _gap,
                _LearningCard(strings: strings),
              ],
            ),
          ),
      ],
    );
  }
}

/// The state of protection in one card: what the checks say, the main task of
/// the application and the totals.
class _SecurityOverview extends StatelessWidget {
  const _SecurityOverview({required this.data, required this.strings});

  final DashboardData data;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final statistics = data.statistics;
    final score = statistics.score;
    final (state, title, text) = score == null
        ? (ShieldState.idle, strings.statusEmpty, strings.statusEmptyText)
        : statistics.threats > 0
        ? (
            ShieldState.danger,
            strings.highRiskChecks(statistics.threats),
            strings.statusThreatText,
          )
        : (ShieldState.idle, strings.statusCalm, strings.statusCalmText);
    final facts = Wrap(
      spacing: GuardianSpace.lg,
      runSpacing: GuardianSpace.xs,
      children: [
        _Fact(AppIcons.listChecks, strings.checks(statistics.total)),
        if (data.recent.isNotEmpty)
          _Fact(
            AppIcons.clock,
            '${strings.mailLastCheck}: '
            '${strings.dateTime(data.recent.first.createdAt)}',
          ),
      ],
    );
    final explanation = Text(
      text,
      style: context.text.bodyMedium?.copyWith(color: context.palette.muted),
    );
    Widget gauge(double size) => score == null
        ? SizedBox.square(
            dimension: size,
            child: Center(
              child: ShieldEmblem(state: state, size: size * 0.66),
            ),
          )
        : Tooltip(
            message: strings.scoreFormula,
            child: ScoreRing(
              value: score,
              size: size,
              tone: switch (score) {
                >= 90 => Tone.success,
                >= 60 => Tone.warning,
                _ => Tone.danger,
              },
              caption: strings.securityScore,
              emblem: size < 150
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: ShieldEmblem(state: state, size: 36),
                    ),
            ),
          );
    return SecurityCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(GuardianSpace.xl),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final start = _QuickStart(strings: strings);
                if (constraints.maxWidth < 560) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          gauge(112),
                          const SizedBox(width: GuardianSpace.lg),
                          Expanded(
                            child: Text(
                              title,
                              style: context.text.headlineSmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: GuardianSpace.md),
                      explanation,
                      if (score != null) ...[
                        const SizedBox(height: GuardianSpace.sm),
                        facts,
                      ],
                      const SizedBox(height: GuardianSpace.lg),
                      start,
                    ],
                  );
                }
                final status = Row(
                  children: [
                    gauge(172),
                    const SizedBox(width: GuardianSpace.xxl),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.protectionState.toUpperCase(),
                            style: context.text.labelSmall?.copyWith(
                              fontSize: 11,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: GuardianSpace.sm),
                          Text(title, style: context.text.headlineLarge),
                          const SizedBox(height: GuardianSpace.xs),
                          explanation,
                          if (score != null) ...[
                            const SizedBox(height: GuardianSpace.lg),
                            facts,
                          ],
                        ],
                      ),
                    ),
                  ],
                );
                if (constraints.maxWidth < 980) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      status,
                      const SizedBox(height: GuardianSpace.xl),
                      start,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(flex: 3, child: status),
                    const SizedBox(width: GuardianSpace.xxl),
                    Expanded(flex: 2, child: start),
                  ],
                );
              },
            ),
          ),
          const Divider(),
          _Totals(statistics: statistics, strings: strings),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: context.palette.faint),
      const SizedBox(width: 6),
      Flexible(child: Text(text, style: context.text.labelSmall?.digits)),
    ],
  );
}

/// How much has been checked and found. Every figure leads to its page.
class _Totals extends ConsumerWidget {
  const _Totals({required this.statistics, required this.strings});

  final ScanStatistics statistics;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mail = ref.watch(mailProvider).status;
    final mailThreats = mail?.threats ?? 0;
    MetricCard metric(
      IconData icon,
      String label,
      int value,
      String page, [
      Tone tone = Tone.accent,
    ]) => MetricCard(
      icon: icon,
      label: label,
      value: value,
      tone: value == 0 ? Tone.neutral : tone,
      format: strings.number,
      onTap: () => context.go(page),
    );
    return CellGrid(
      minimumWidth: 165,
      minimumColumns: 2,
      children: [
        metric(AppIcons.link2, strings.linksChecked, statistics.links, '/link'),
        metric(
          AppIcons.mailCheck,
          strings.mailsChecked,
          statistics.messages + (mail?.checked ?? 0),
          '/email',
        ),
        metric(
          AppIcons.keyRound,
          strings.passwordsChecked,
          ref.watch(passwordChecksProvider),
          '/password',
        ),
        metric(
          AppIcons.shieldAlert,
          strings.threatsDetected,
          statistics.threats + mailThreats,
          '/history',
          Tone.danger,
        ),
        metric(
          AppIcons.octagonAlert,
          strings.criticalThreats,
          statistics.critical,
          '/history',
          Tone.danger,
        ),
      ],
    );
  }
}

/// The main task of the application, available on the first screen.
class _QuickStart extends StatefulWidget {
  const _QuickStart({required this.strings});

  final AppStrings strings;

  @override
  State<_QuickStart> createState() => _QuickStartState();
}

class _QuickStartState extends State<_QuickStart> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _open(String? text) {
    final link = text?.trim() ?? '';
    context.go('/link', extra: link.isEmpty ? null : link);
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final field = AppTextField(
      fieldKey: const Key('dashboard-url'),
      controller: _controller,
      hint: strings.scanUrlHint,
      icon: AppIcons.link2,
      keyboardType: TextInputType.url,
      textInputAction: TextInputAction.search,
      onSubmitted: _open,
      trailing: AppIconButton(
        icon: AppIcons.clipboardPaste,
        tooltip: strings.pasteFromClipboard,
        onPressed: () async {
          final text = await readClipboardText(context, strings);
          if (text != null && mounted) _controller.text = text;
        },
      ),
    );
    final button = PrimaryButton(
      label: strings.scanUrlAction,
      icon: AppIcons.scanSearch,
      onPressed: () => _open(_controller.text),
    );
    return InsetPanel(
      padding: const EdgeInsets.all(GuardianSpace.lg),
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.quickCheck, style: context.text.titleSmall),
            const SizedBox(height: GuardianSpace.md),
            if (constraints.maxWidth < 520) ...[
              field,
              const SizedBox(height: GuardianSpace.sm),
              button,
            ] else
              Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: GuardianSpace.sm),
                  button,
                ],
              ),
            const SizedBox(height: GuardianSpace.sm),
            _OtherChecks(
              strings: strings,
              columns: constraints.maxWidth < 380 ? 2 : 4,
            ),
          ],
        ),
      ),
    );
  }
}

class _OtherChecks extends StatelessWidget {
  const _OtherChecks({required this.strings, required this.columns});

  final AppStrings strings;
  final int columns;

  @override
  Widget build(BuildContext context) => CardGrid(
    minimumColumns: columns,
    maximumColumns: columns,
    gap: GuardianSpace.xs,
    children: [
      for (final (path, icon, label, action) in [
        ('/qr', AppIcons.scanQrCode, strings.aQrCode, strings.scanQrAction),
        ('/email', AppIcons.mail, strings.aMessage, strings.reviewEmail),
        (
          '/password',
          AppIcons.keyRound,
          strings.aPassword,
          strings.checkPassword,
        ),
        if (ProcessScanner.isSupported)
          ('/processes', AppIcons.cpu, strings.aProcess, strings.checkProcesses)
        else
          (
            '/learning',
            AppIcons.graduationCap,
            strings.aLesson,
            strings.learnAction,
          ),
      ])
        Tooltip(
          message: action,
          child: TextButton.icon(
            onPressed: () => context.go(path),
            style: TextButton.styleFrom(
              foregroundColor: context.palette.muted,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: context.text.labelMedium,
              iconSize: 16,
            ),
            icon: Icon(icon),
            label: Text(label, maxLines: 1, softWrap: false),
          ),
        ),
    ],
  );
}

class _EntriesCard extends ConsumerWidget {
  const _EntriesCard({
    required this.title,
    required this.entries,
    required this.strings,
    this.showAll = false,
    this.emptyText,
  });

  final String title;
  final List<HistoryEntry> entries;
  final AppStrings strings;
  final bool showAll;
  final String? emptyText;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SecurityCard(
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
          padding: const EdgeInsets.symmetric(horizontal: GuardianSpace.sm),
          child: SectionHeader(
            title,
            trailing: showAll
                ? TextButton(
                    onPressed: () => context.go('/history'),
                    child: Text(strings.viewAll),
                  )
                : null,
          ),
        ),
        const SizedBox(height: GuardianSpace.xs),
        if (entries.isEmpty && emptyText != null)
          Padding(
            padding: const EdgeInsets.all(GuardianSpace.sm),
            child: Text(emptyText!, style: context.text.bodySmall),
          ),
        for (final (index, entry) in entries.indexed)
          Reveal(
            order: index,
            child: HistoryTile(
              entry: entry,
              strings: strings,
              onTap: () => showHistoryDetails(
                context,
                entry,
                strings,
                ref.read(securityEngineProvider),
              ),
            ),
          ),
      ],
    ),
  );
}

class _LearningCard extends ConsumerWidget {
  const _LearningCard({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(learningOverviewProvider);
    final next = overview.next;
    return SecurityCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            strings.learningCenter,
            subtitle: next == null
                ? strings.allLessonsDone
                : '${overview.isStarted ? strings.continueWith : strings.recommended}: '
                      '${next.title.of(ukrainian: strings.uk)}',
            trailing: Text(
              '${overview.percent}%',
              style: context.text.titleLarge?.digits,
            ),
          ),
          const SizedBox(height: GuardianSpace.lg),
          AnimatedBar(
            value: overview.percent / 100,
            color: context.palette.accent,
          ),
          const SizedBox(height: GuardianSpace.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.lessonsDone(overview.done, overview.lessons.length),
                  style: context.text.bodySmall,
                ),
              ),
              const SizedBox(width: GuardianSpace.sm),
              SecondaryButton(
                onPressed: () => context.go('/learning'),
                icon: AppIcons.graduationCap,
                label: strings.openLearning,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
