import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/server_history.dart';
import '../app/strings.dart';
import '../services/history_analytics.dart';
import '../services/scan_report.dart';
import 'shared_widgets.dart';

/// The checks of a period as charts: how many, what they found, of which kind,
/// and how that compares with the period before.
class DashboardAnalytics extends ConsumerStatefulWidget {
  const DashboardAnalytics({
    super.key,
    required this.onServer,
    required this.strings,
  });

  final bool onServer;
  final AppStrings strings;

  @override
  ConsumerState<DashboardAnalytics> createState() => _DashboardAnalyticsState();
}

class _DashboardAnalyticsState extends ConsumerState<DashboardAnalytics> {
  int _days = HistoryAnalytics.periods.first;

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final entries = widget.onServer
        ? ref.watch(serverEntriesProvider)
        : AsyncData(ref.watch(deviceHistoryProvider).entries);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: GuardianSpace.lg,
          runSpacing: GuardianSpace.sm,
          children: [
            Semantics(
              header: true,
              child: Text(strings.analytics, style: context.text.titleMedium),
            ),
            AppSegments<int>(
              value: _days,
              items: {
                for (final days in HistoryAnalytics.periods)
                  days: (strings.days(days), null),
              },
              onChanged: (days) => setState(() => _days = days),
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        switch (entries) {
          AsyncValue(:final value?) => _Charts(
            data: HistoryAnalytics.of(value, days: _days),
            strings: strings,
          ),
          AsyncError(:final error) => ErrorState(
            message: friendlyApiError(error, strings),
            retryLabel: strings.retry,
            onRetry: () => ref.invalidate(serverEntriesProvider),
          ),
          _ => LoadingState(
            label: strings.loading,
            count: 1,
            columns: 2,
            height: 260,
          ),
        },
      ],
    );
  }
}

class _Charts extends ConsumerWidget {
  const _Charts({required this.data, required this.strings});

  final HistoryAnalytics data;
  final AppStrings strings;

  String _name(AnalyticsStep step, {bool short = false}) {
    if (step.first == step.last) {
      final weekday = strings.weekday(step.last);
      return short
          ? data.days <= 7
                ? weekday
                : '${step.last.day}.${step.last.month.toString().padLeft(2, '0')}'
          : '$weekday, ${strings.shortDate(step.last)}';
    }
    return short
        ? '${step.last.day}.${step.last.month.toString().padLeft(2, '0')}'
        : '${strings.shortDate(step.first)} – ${strings.shortDate(step.last)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (data.total == 0) {
      return SecurityCard(
        child: EmptyState(
          compact: true,
          icon: AppIcons.chartColumn,
          title: strings.analyticsEmpty,
          message: strings.analyticsEmptyText,
        ),
      );
    }
    final activity = _activity(context);
    final threats = _threats(context);
    const gap = GuardianSpace.lg;
    return LayoutBuilder(
      builder: (context, constraints) {
        final beside = constraints.maxWidth >= 720;
        final levels = _levels(fill: beside);
        final types = _types(ref, fill: beside);
        Widget pair(Widget wide, Widget narrow) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 3, child: wide),
              const SizedBox(width: gap),
              Expanded(flex: 2, child: narrow),
            ],
          ),
        );
        return beside
            ? Column(
                children: [
                  pair(activity, levels),
                  const SizedBox(height: gap),
                  pair(threats, types),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, card) in [
                    activity,
                    levels,
                    threats,
                    types,
                  ].indexed) ...[
                    if (index > 0) const SizedBox(height: gap),
                    card,
                  ],
                ],
              );
      },
    );
  }

  Widget _activity(BuildContext context) {
    final colors = chartColors(context);
    final before = data.previousTotal;
    return ChartCard(
      title: strings.activityChart,
      subtitle: [
        strings.checks(data.total),
        if (before != null) strings.comparedWithBefore(data.total, before),
      ].join(', '),
      legend: [
        LegendItem(color: colors.threats, label: strings.threatsDetected),
        LegendItem(color: colors.all, label: strings.activityOther),
      ],
      description: [
        for (final step in data.steps)
          '${_name(step)}: ${strings.checks(step.total)}, '
              '${strings.threatsDetected.toLowerCase()}: ${step.threats}',
      ].join('; '),
      child: ColumnChart(
        points: [
          for (final step in data.steps)
            ChartPoint(
              axis: _name(step, short: true),
              title: _name(step),
              value: step.total,
              part: step.threats,
            ),
        ],
        tooltip: (point) => [
          ('${point.value}', strings.activityChart.toLowerCase()),
          ('${point.part}', strings.threatsDetected.toLowerCase()),
        ],
      ),
    );
  }

  Widget _threats(BuildContext context) {
    final colors = chartColors(context);
    final before = data.previousThreats;
    final nothing = data.threats == 0 && (before ?? 0) == 0;
    return ChartCard(
      title: strings.threatsChart,
      subtitle: before == null
          ? strings.threatsChartText
          : '${strings.threatsDetected}: ${data.threats}, '
                '${strings.comparedWithBefore(data.threats, before)}',
      empty: nothing ? strings.noWarnings : null,
      legend: [
        LegendItem(
          color: colors.threats,
          label: strings.thisPeriod,
          line: true,
        ),
        if (before != null)
          LegendItem(
            color: colors.past,
            label: strings.periodBefore,
            line: true,
          ),
      ],
      description: [
        for (final step in data.steps)
          '${_name(step)}: ${step.threatsSoFar}'
              '${step.threatsBefore == null ? '' : ' (${strings.periodBefore.toLowerCase()}: ${step.threatsBefore})'}',
      ].join('; '),
      child: TrendChart(
        points: [
          for (final step in data.steps)
            ChartPoint(
              axis: _name(step, short: true),
              title: _name(step),
              value: step.threatsSoFar,
              past: step.threatsBefore,
            ),
        ],
        tooltip: (point) => [
          ('${point.value}', strings.thisPeriod.toLowerCase()),
          if (point.past case final past?)
            ('$past', strings.periodBefore.toLowerCase()),
        ],
      ),
    );
  }

  Widget _levels({required bool fill}) {
    final bars = BarList(
      items: [
        for (final level in const [
          RiskLevel.high,
          RiskLevel.elevated,
          RiskLevel.unknown,
          RiskLevel.low,
        ])
          (
            label: strings.level(level),
            value: data.levels[level]!,
            tone: level.tone,
            icon: level.icon,
          ),
      ],
    );
    return SecurityCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(strings.riskProfile),
          const SizedBox(height: GuardianSpace.sm),
          if (fill) Expanded(child: bars) else bars,
        ],
      ),
    );
  }

  Widget _types(WidgetRef ref, {required bool fill}) {
    const shown = 5;
    final engine = ref.watch(securityEngineProvider);
    final rest = data.types
        .skip(shown)
        .fold(0, (sum, item) => sum + item.count);
    final bars = BarList(
      items: [
        for (final (:code, :count) in data.types.take(shown))
          (
            label: engine.indicatorTitle(code, ukrainian: strings.uk) ?? code,
            value: count,
            tone: null,
            icon: null,
          ),
        if (rest > 0)
          (label: strings.otherTypes, value: rest, tone: null, icon: null),
      ],
    );
    return SecurityCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(strings.threatTypes, subtitle: strings.threatTypesText),
          const SizedBox(height: GuardianSpace.sm),
          if (data.types.isEmpty)
            ExplainedLine(
              icon: AppIcons.circleCheck,
              title: strings.noThreatTypes,
            )
          else if (fill)
            Expanded(child: bars)
          else
            bars,
        ],
      ),
    );
  }
}
