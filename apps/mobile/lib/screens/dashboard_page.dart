import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/emblem.dart';
import '../app/learning_progress.dart';
import '../app/mail.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/server_history.dart';
import '../app/strings.dart';
import '../services/process_scanner.dart';
import '../services/scan_report.dart';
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

    void refresh() {
      ref.invalidate(serverDashboardProvider);
      ref.invalidate(serverStatusProvider);
    }

    return PageScaffold(
      title: strings.overview,
      subtitle: strings.dashboardSubtitle,
      actions: [
        if (configured)
          IconButton(
            tooltip: strings.refresh,
            onPressed: refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (configured) ...[
            SourceSwitch(strings: strings),
            const SizedBox(height: GuardianSpace.md),
          ],
          if (server case AsyncError(:final error)) ...[
            NoticePanel(
              icon: Icons.cloud_off_rounded,
              color: context.palette.warning,
              title: strings.dashboardServerError,
              message:
                  '${friendlyApiError(error, strings)} '
                  '${strings.dashboardServerErrorText}',
              action: TextButton(
                onPressed: refresh,
                child: Text(strings.retry),
              ),
            ),
            const SizedBox(height: GuardianSpace.md),
          ],
          if (server != null && server.isLoading && !server.hasValue)
            LoadingBlocks(label: strings.loading, count: 3, height: 130)
          else if (server case AsyncData(:final value))
            _DashboardBody(data: value, strings: strings)
          else
            ListenableBuilder(
              listenable: history,
              builder: (context, _) => _DashboardBody(
                data: DashboardData.ofDevice(history),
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
  Widget build(BuildContext context, WidgetRef ref) => Align(
    alignment: Alignment.centerLeft,
    child: SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: false,
          icon: const Icon(Icons.devices_rounded, size: 18),
          label: Text(strings.thisDevice),
        ),
        ButtonSegment(
          value: true,
          icon: const Icon(Icons.cloud_outlined, size: 18),
          label: Text(strings.server),
        ),
      ],
      selected: {ref.watch(serverHistoryProvider)},
      onSelectionChanged: (value) =>
          ref.read(serverHistoryProvider.notifier).useServer(value.single),
    ),
  );
}

class _DashboardBody extends ConsumerWidget {
  const _DashboardBody({required this.data, required this.strings});

  static const _gap = SizedBox(height: 20);

  final DashboardData data;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statistics = data.statistics;
    final palette = context.palette;
    final empty = statistics.total == 0;
    final mail = ref.watch(mailProvider).status;
    final mailThreats = mail?.threats ?? 0;
    final mails = statistics.messages + (mail?.checked ?? 0);
    final passwords = ref.watch(passwordChecksProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mailThreats > 0) ...[
          Reveal(
            scale: 0.97,
            child: NoticePanel(
              icon: Icons.mark_email_unread_outlined,
              color: palette.danger,
              message: strings.dangerousMail(mailThreats),
              action: TextButton(
                onPressed: () => context.go('/email'),
                child: Text(strings.viewAll),
              ),
            ),
          ),
          _gap,
        ],
        Reveal(
          child: _StatusCard(statistics: statistics, strings: strings),
        ),
        _gap,
        GmailInvitation(strings: strings),
        if (!empty || mails + passwords > 0) ...[
          CardGrid(
            minimumWidth: 200,
            minimumColumns: 2,
            children: [
              MetricCard(
                icon: Icons.link_rounded,
                label: strings.linksChecked,
                value: statistics.links,
                tint: palette.blue,
              ),
              MetricCard(
                icon: Icons.mark_email_read_outlined,
                label: strings.mailsChecked,
                value: mails,
                tint: palette.cyan,
              ),
              MetricCard(
                icon: Icons.key_outlined,
                label: strings.passwordsChecked,
                value: passwords,
                tint: palette.purple,
              ),
              MetricCard(
                icon: Icons.gpp_bad_outlined,
                label: strings.threatsDetected,
                value: statistics.threats + mailThreats,
                tint: palette.danger,
              ),
            ],
          ),
          _gap,
        ],
        SectionHeading(strings.quickActions),
        const SizedBox(height: 12),
        _QuickActions(strings: strings),
        _gap,
        if (empty)
          CardGrid(
            minimumWidth: 320,
            maximumColumns: 2,
            children: [
              _LearningCard(strings: strings),
              ProtectionPanel(strings: strings),
            ],
          )
        else
          SplitLayout(
            sideWidth: 370,
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ActivityCard(activity: statistics.activity, strings: strings),
                _gap,
                _EntriesCard(
                  title: strings.recentActivity,
                  entries: data.recent,
                  strings: strings,
                  showAll: true,
                ),
              ],
            ),
            side: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _RiskCard(statistics: statistics, strings: strings),
                _gap,
                _EntriesCard(
                  title: strings.latestWarnings,
                  entries: data.warnings,
                  strings: strings,
                  emptyText: strings.noWarnings,
                ),
                _gap,
                _LearningCard(strings: strings),
                _gap,
                ProtectionPanel(strings: strings),
              ],
            ),
          ),
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.statistics, required this.strings});

  final ScanStatistics statistics;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final score = statistics.score;
    final (state, color, title, text) = score == null
        ? (
            ShieldState.idle,
            palette.cyan,
            strings.statusEmpty,
            strings.statusEmptyText,
          )
        : statistics.threats > 0
        ? (
            ShieldState.danger,
            palette.danger,
            strings.highRiskChecks(statistics.threats),
            strings.statusThreatText,
          )
        : (
            ShieldState.idle,
            palette.cyan,
            strings.statusCalm,
            strings.statusCalmText,
          );
    final scoreColor = switch (score) {
      null => palette.muted,
      >= 90 => palette.success,
      >= 60 => palette.warning,
      _ => palette.danger,
    };
    return SurfaceCard(
      accent: color,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 720;
          final shield = ShieldEmblem(state: state, size: wide ? 148 : 92);
          final ring = score == null
              ? null
              : Tooltip(
                  message: strings.scoreFormula,
                  child: ScoreRing(
                    value: score,
                    color: scoreColor,
                    size: wide ? 138 : 116,
                    caption: strings.securityScore,
                  ),
                );
          final heading = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: context.text.headlineSmall?.copyWith(
                  fontSize: wide ? 24 : 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: GuardianSpace.xs),
              Text(
                text,
                style: context.text.bodyMedium?.copyWith(color: palette.muted),
              ),
            ],
          );
          final input = _QuickLinkInput(strings: strings);
          if (wide) {
            return Row(
              children: [
                shield,
                const SizedBox(width: GuardianSpace.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      heading,
                      const SizedBox(height: GuardianSpace.md),
                      input,
                    ],
                  ),
                ),
                if (ring != null) ...[
                  const SizedBox(width: GuardianSpace.lg),
                  ring,
                ],
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [shield, ?ring],
              ),
              const SizedBox(height: GuardianSpace.sm),
              heading,
              const SizedBox(height: GuardianSpace.md),
              input,
            ],
          );
        },
      ),
    );
  }
}

/// The main task of the application, available on the first screen.
class _QuickLinkInput extends StatefulWidget {
  const _QuickLinkInput({required this.strings});

  final AppStrings strings;

  @override
  State<_QuickLinkInput> createState() => _QuickLinkInputState();
}

class _QuickLinkInputState extends State<_QuickLinkInput> {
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
    final field = TextField(
      key: const Key('dashboard-url'),
      controller: _controller,
      keyboardType: TextInputType.url,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: _open,
      decoration: InputDecoration(
        hintText: strings.scanUrlHint,
        prefixIcon: const Icon(Icons.link_rounded),
        suffixIcon: IconButton(
          tooltip: strings.pasteFromClipboard,
          onPressed: () async {
            final text = await readClipboardText(context, strings);
            if (text != null && mounted) _controller.text = text;
          },
          icon: const Icon(Icons.content_paste_rounded),
        ),
      ),
    );
    final button = PrimaryButton(
      label: strings.scanUrlAction,
      icon: Icons.search_rounded,
      onPressed: () => _open(_controller.text),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 460
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [field, const SizedBox(height: 10), button],
            )
          : Row(
              children: [
                Expanded(child: field),
                const SizedBox(width: 10),
                button,
              ],
            ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final actions = [
      (
        '/qr',
        Icons.qr_code_scanner_rounded,
        strings.scanQrAction,
        palette.cyan,
      ),
      (
        '/email',
        Icons.mark_email_unread_outlined,
        strings.reviewEmail,
        palette.blue,
      ),
      ('/password', Icons.key_outlined, strings.checkPassword, palette.purple),
      if (ProcessScanner.isSupported)
        (
          '/processes',
          Icons.memory_outlined,
          strings.checkProcesses,
          palette.cyan,
        )
      else
        ('/learning', Icons.school_outlined, strings.learnAction, palette.cyan),
    ];
    return CardGrid(
      minimumWidth: 200,
      minimumColumns: 2,
      children: [
        for (final (path, icon, label, color) in actions)
          InteractiveSurfaceCard(
            accent: color,
            onTap: () => context.go(path),
            child: Row(
              children: [
                IconTile(icon, color: color, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: context.text.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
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
  Widget build(BuildContext context, WidgetRef ref) => SurfaceCard(
    padding: const EdgeInsets.all(GuardianSpace.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: SectionHeading(
            title,
            trailing: showAll
                ? TextButton(
                    onPressed: () => context.go('/history'),
                    child: Text(strings.viewAll),
                  )
                : null,
          ),
        ),
        if (entries.isEmpty && emptyText != null)
          Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              emptyText!,
              style: context.text.bodyMedium?.copyWith(
                color: context.palette.muted,
              ),
            ),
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

class _RiskCard extends StatelessWidget {
  const _RiskCard({required this.statistics, required this.strings});

  final ScanStatistics statistics;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          strings.riskProfile,
          trailing: Text(
            strings.checks(statistics.total),
            style: context.text.labelMedium?.copyWith(
              color: context.palette.muted,
            ),
          ),
        ),
        const SizedBox(height: GuardianSpace.sm),
        for (final (level, count) in [
          (RiskLevel.high, statistics.threats),
          (RiskLevel.elevated, statistics.elevated),
          (RiskLevel.unknown, statistics.unknown),
          (RiskLevel.low, statistics.low),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(level.icon, size: 18, color: level.color(context)),
                    const SizedBox(width: GuardianSpace.sm),
                    Expanded(child: Text(strings.level(level))),
                    AnimatedCount(count, style: context.text.labelLarge),
                  ],
                ),
                const SizedBox(height: 6),
                AnimatedBar(
                  value: count / statistics.total,
                  color: level.color(context),
                  height: 6,
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.activity, required this.strings});

  final List<DayActivity> activity;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final most = activity.fold(0, (value, day) => math.max(value, day.total));
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(strings.activityTitle),
          const SizedBox(height: 12),
          if (most == 0)
            Text(
              strings.activityEmpty,
              style: context.text.bodyMedium?.copyWith(color: palette.muted),
            )
          else ...[
            Wrap(
              spacing: GuardianSpace.md,
              runSpacing: GuardianSpace.xs,
              children: [
                _Legend(color: palette.danger, label: strings.threatsDetected),
                _Legend(color: palette.primary, label: strings.activityOther),
              ],
            ),
            const SizedBox(height: GuardianSpace.md),
            Semantics(
              label: [
                for (final day in activity)
                  '${strings.weekday(day.date)}: ${strings.checks(day.total)}',
              ].join(', '),
              child: ExcludeSemantics(
                child: SizedBox(
                  height: 190,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: Motion.of(context, Motion.slow),
                    curve: Motion.curve,
                    builder: (context, growth, _) =>
                        _chart(context, most, growth),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chart(BuildContext context, int most, double growth) {
    final palette = context.palette;
    final step = (most / 4).ceil().toDouble();
    final axis = context.text.labelSmall?.copyWith(color: palette.muted);
    return BarChart(
      duration: Duration.zero,
      BarChartData(
        maxY: step * (most / step).ceil(),
        alignment: BarChartAlignment.spaceAround,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: step,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: palette.outline, strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              interval: step,
              getTitlesWidget: (value, _) =>
                  Text('${value.round()}', style: axis),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (value, _) => Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  strings.weekday(activity[value.round()].date),
                  style: axis,
                ),
              ),
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => const Color(0xFF1B2643),
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItem: (group, _, _, _) {
              final day = activity[group.x];
              return BarTooltipItem(
                '${strings.checks(day.total)}\n'
                '${strings.threatsDetected}: ${day.threats}',
                const TextStyle(color: Colors.white, fontSize: 12.5),
              );
            },
          ),
        ),
        barGroups: [
          for (final (index, day) in activity.indexed)
            BarChartGroupData(
              x: index,
              barRods: [
                BarChartRodData(
                  toY: day.total * growth,
                  width: 22,
                  color: palette.primary,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                  rodStackItems: [
                    if (day.threats > 0)
                      BarChartRodStackItem(
                        0,
                        day.threats * growth,
                        palette.danger,
                        borderSide: BorderSide(color: palette.surface),
                      ),
                    if (day.total > day.threats)
                      BarChartRodStackItem(
                        day.threats * growth,
                        day.total * growth,
                        palette.primary,
                        borderSide: BorderSide(color: palette.surface),
                      ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 11,
        height: 11,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 7),
      Text(label, style: context.text.bodySmall),
    ],
  );
}

class _LearningCard extends ConsumerWidget {
  const _LearningCard({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final overview = ref.watch(learningOverviewProvider);
    final next = overview.next;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(
            strings.learningCenter,
            trailing: Text(
              '${overview.percent}%',
              style: context.text.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: palette.purple,
              ),
            ),
          ),
          const SizedBox(height: 12),
          AnimatedBar(value: overview.percent / 100, color: palette.purple),
          const SizedBox(height: 10),
          Text(
            strings.lessonsDone(overview.done, overview.lessons.length),
            style: context.text.bodyMedium,
          ),
          Text(
            next == null
                ? strings.allLessonsDone
                : '${overview.isStarted ? strings.continueWith : strings.recommended}: '
                      '${next.title.of(ukrainian: strings.uk)}',
            style: context.text.bodySmall?.copyWith(color: palette.muted),
          ),
          const SizedBox(height: GuardianSpace.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => context.go('/learning'),
              icon: const Icon(Icons.school_outlined, size: 19),
              label: Text(strings.openLearning),
            ),
          ),
        ],
      ),
    );
  }
}
