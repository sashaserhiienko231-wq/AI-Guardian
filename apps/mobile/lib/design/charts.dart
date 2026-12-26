import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'motion.dart';
import 'surfaces.dart';
import 'tokens.dart';

/// Fills of charts. Both pairs were checked for colour blindness and contrast
/// on the cards of their theme; texts never use them.
({Color all, Color threats, Color past}) chartColors(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? (
        all: const Color(0xFF4C82F0),
        threats: const Color(0xFFE25765),
        past: const Color(0xFF7D8CAA),
      )
    : (
        all: const Color(0xFF2E6BEA),
        threats: const Color(0xFFC93A4C),
        past: const Color(0xFF76859F),
      );

/// One step on the time axis.
class ChartPoint {
  const ChartPoint({
    required this.axis,
    required this.title,
    required this.value,
    this.part = 0,
    this.past,
  });

  /// Short name below the axis.
  final String axis;

  /// Full name in the tooltip.
  final String title;
  final int value;

  /// The share of [value] that is drawn in the colour of threats.
  final int part;

  /// The same step of the period before.
  final int? past;
}

class LegendItem extends StatelessWidget {
  const LegendItem({
    super.key,
    required this.color,
    required this.label,
    this.line = false,
  });

  final Color color;
  final String label;
  final bool line;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: line ? 14 : 10,
        height: line ? 2 : 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(line ? 1 : 3),
        ),
      ),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.text.labelSmall?.copyWith(
            color: context.palette.muted,
          ),
        ),
      ),
    ],
  );
}

/// The title, the legend and the drawing of a chart. A screen reader gets
/// [description] with every value instead of the drawing.
class ChartCard extends StatelessWidget {
  const ChartCard({
    super.key,
    required this.title,
    required this.description,
    required this.child,
    this.subtitle,
    this.legend = const [],
    this.height = 190,
    this.empty,
  });

  final String title;
  final String? subtitle;
  final String description;
  final List<LegendItem> legend;
  final double height;
  final Widget child;

  /// Shown instead of the drawing when there is nothing to draw.
  final String? empty;

  @override
  Widget build(BuildContext context) => SecurityCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title, subtitle: subtitle),
        const SizedBox(height: GuardianSpace.md),
        if (empty != null)
          SizedBox(
            height: height,
            child: Center(
              child: Text(
                empty!,
                textAlign: TextAlign.center,
                style: context.text.bodySmall,
              ),
            ),
          )
        else ...[
          if (legend.isNotEmpty) ...[
            Wrap(
              spacing: GuardianSpace.lg,
              runSpacing: GuardianSpace.xs,
              children: legend,
            ),
            const SizedBox(height: GuardianSpace.md),
          ],
          Semantics(
            label: description,
            image: true,
            child: ExcludeSemantics(
              child: RepaintBoundary(
                child: SizedBox(height: height, child: child),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// How far the axis goes and where its lines are: whole numbers, at most four.
({double step, double top}) _scale(int most) {
  final step = math.max(1, (most / 4).ceil());
  return (step: step.toDouble(), top: (most / step).ceil() * step.toDouble());
}

/// Shows every n-th name, so that names never touch.
int _every(int count, double width) {
  final fits = math.max(2, width ~/ 44);
  return (count / fits).ceil();
}

FlTitlesData _titles(
  BuildContext context,
  List<ChartPoint> points,
  double step,
  double width,
) {
  final style = context.text.labelSmall?.digits;
  final every = _every(points.length, width - 30);
  return FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 30,
        interval: step,
        getTitlesWidget: (value, _) => Text('${value.round()}', style: style),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 26,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final index = value.round();
          final shown =
              value == index &&
              index >= 0 &&
              index < points.length &&
              // Counted from the end: the last step is today.
              (points.length - 1 - index) % every == 0;
          return shown
              ? SideTitleWidget(
                  meta: meta,
                  space: 8,
                  fitInside: SideTitleFitInsideData.fromTitleMeta(
                    meta,
                    distanceFromEdge: 0,
                  ),
                  child: Text(points[index].axis, style: style),
                )
              : const SizedBox.shrink();
        },
      ),
    ),
  );
}

FlGridData _grid(BuildContext context, double step) => FlGridData(
  drawVerticalLine: false,
  horizontalInterval: step,
  getDrawingHorizontalLine: (_) =>
      FlLine(color: context.palette.outline, strokeWidth: 1),
);

const _tooltipColor = Color(0xFF24314D);
const _tooltipText = TextStyle(
  fontFamily: GuardianFonts.text,
  color: Color(0xFFC9D4EA),
  fontSize: 12.5,
  height: 1.45,
);
final _tooltipValue = _tooltipText.copyWith(
  color: Colors.white,
  fontWeight: FontWeight.w600,
);

/// Runs [builder] from 0 to 1 once and after every change of [points].
class _Growth extends StatelessWidget {
  const _Growth({required this.points, required this.builder});

  final List<ChartPoint> points;
  final Widget Function(BuildContext context, double growth, double width)
  builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => TweenAnimationBuilder<double>(
      key: ObjectKey(points),
      tween: Tween(begin: 0, end: 1),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.curve,
      builder: (context, growth, _) =>
          builder(context, growth, constraints.maxWidth),
    ),
  );
}

/// Columns over time. The lower part of a column stands for threats.
class ColumnChart extends StatelessWidget {
  const ColumnChart({super.key, required this.points, required this.tooltip});

  final List<ChartPoint> points;

  /// The lines below the title of a point.
  final List<(String value, String name)> Function(ChartPoint point) tooltip;

  @override
  Widget build(BuildContext context) => _Growth(
    points: points,
    builder: (context, growth, width) {
      final colors = chartColors(context);
      final surface = context.palette.surface;
      final most = points.fold(1, (most, point) => math.max(most, point.value));
      final (:step, :top) = _scale(most);
      final slot = (width - 30) / points.length;
      final thickness = math.min(22, math.max(2.5, slot * 0.62)).toDouble();
      final gap = thickness > 6 ? 1.0 : 0.0;
      return BarChart(
        duration: Duration.zero,
        BarChartData(
          maxY: top,
          alignment: BarChartAlignment.spaceAround,
          borderData: FlBorderData(show: false),
          gridData: _grid(context, step),
          titlesData: _titles(context, points, step, width),
          barTouchData: BarTouchData(
            touchExtraThreshold: EdgeInsets.symmetric(
              horizontal: math.max(0, (slot - thickness) / 2),
              vertical: 200,
            ),
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => _tooltipColor,
              tooltipBorderRadius: BorderRadius.circular(GuardianRadius.small),
              tooltipPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (group, _, _, _) {
                final point = points[group.x];
                return BarTooltipItem(
                  point.title,
                  _tooltipText,
                  textAlign: TextAlign.start,
                  children: [
                    for (final (value, name) in tooltip(point)) ...[
                      TextSpan(text: '\n$value ', style: _tooltipValue),
                      TextSpan(text: name),
                    ],
                  ],
                );
              },
            ),
          ),
          barGroups: [
            for (final (index, point) in points.indexed)
              BarChartGroupData(
                x: index,
                barRods: [
                  BarChartRodData(
                    toY: point.value * growth,
                    width: thickness,
                    color: colors.all,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(math.min(4, thickness / 2)),
                    ),
                    rodStackItems: [
                      if (point.part > 0)
                        BarChartRodStackItem(
                          0,
                          point.part * growth,
                          colors.threats,
                          borderSide: BorderSide(color: surface, width: gap),
                        ),
                      if (point.value > point.part)
                        BarChartRodStackItem(
                          point.part * growth,
                          point.value * growth,
                          colors.all,
                          borderSide: BorderSide(color: surface, width: gap),
                        ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      );
    },
  );
}

/// The running total of a period next to the period before it.
class TrendChart extends StatelessWidget {
  const TrendChart({super.key, required this.points, required this.tooltip});

  final List<ChartPoint> points;
  final List<(String value, String name)> Function(ChartPoint point) tooltip;

  @override
  Widget build(BuildContext context) => _Growth(
    points: points,
    builder: (context, growth, width) {
      final colors = chartColors(context);
      final palette = context.palette;
      final most = points.fold(
        1,
        (most, point) => math.max(most, math.max(point.value, point.past ?? 0)),
      );
      final (:step, :top) = _scale(most);
      LineChartBarData line(
        Color color,
        int Function(ChartPoint point) value, {
        bool main = false,
      }) => LineChartBarData(
        spots: [
          for (final (index, point) in points.indexed)
            FlSpot(index.toDouble(), value(point) * growth),
        ],
        color: color,
        barWidth: 2,
        isStrokeCapRound: true,
        isStrokeJoinRound: true,
        belowBarData: BarAreaData(
          show: main,
          color: color.withValues(alpha: 0.1),
        ),
        dotData: FlDotData(
          show: main,
          // Only the end is marked: that is the number the chart is about.
          checkToShowDot: (spot, bar) => spot.x == bar.spots.last.x,
          getDotPainter: (_, _, _, _) => FlDotCirclePainter(
            radius: 4.5,
            color: color,
            strokeWidth: 2,
            strokeColor: palette.surface,
          ),
        ),
      );
      return LineChart(
        duration: Duration.zero,
        LineChartData(
          minY: 0,
          maxY: top,
          minX: 0,
          maxX: math.max(1, points.length - 1).toDouble(),
          borderData: FlBorderData(show: false),
          gridData: _grid(context, step),
          titlesData: _titles(context, points, step, width),
          lineBarsData: [
            if (points.any((point) => point.past != null))
              line(colors.past, (point) => point.past ?? 0),
            line(colors.threats, (point) => point.value, main: true),
          ],
          lineTouchData: LineTouchData(
            touchSpotThreshold: width,
            getTouchedSpotIndicator: (bar, indexes) => [
              for (final _ in indexes)
                TouchedSpotIndicatorData(
                  FlLine(color: palette.outlineStrong, strokeWidth: 1),
                  FlDotData(
                    getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                      radius: 4.5,
                      color: bar.color ?? colors.threats,
                      strokeWidth: 2,
                      strokeColor: palette.surface,
                    ),
                  ),
                ),
            ],
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => _tooltipColor,
              tooltipBorderRadius: BorderRadius.circular(GuardianRadius.small),
              tooltipPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              // One text for both lines, whichever of them is nearer.
              getTooltipItems: (spots) => [
                for (final (index, spot) in spots.indexed)
                  if (index > 0)
                    null
                  else
                    LineTooltipItem(
                      points[spot.x.round()].title,
                      _tooltipText,
                      textAlign: TextAlign.start,
                      children: [
                        for (final (value, name) in tooltip(
                          points[spot.x.round()],
                        )) ...[
                          TextSpan(text: '\n$value ', style: _tooltipValue),
                          TextSpan(text: name),
                        ],
                      ],
                    ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Named amounts as bars of one length scale, the number at the end.
class BarList extends StatelessWidget {
  const BarList({super.key, required this.items});

  final List<({String label, int value, Tone? tone, IconData? icon})> items;

  @override
  Widget build(BuildContext context) {
    final most = items.fold(1, (most, item) => math.max(most, item.value));
    final fill = chartColors(context).all;
    return Column(
      // Uses the height of a card that stands beside a higher one.
      mainAxisAlignment: items.length < 4
          ? MainAxisAlignment.start
          : MainAxisAlignment.spaceEvenly,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: MergeSemantics(
              child: Column(
                children: [
                  Row(
                    children: [
                      if (item.icon != null) ...[
                        Icon(
                          item.icon,
                          size: 15,
                          color: item.tone?.of(context),
                        ),
                        const SizedBox(width: 7),
                      ],
                      Expanded(
                        child: Text(
                          item.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodySmall,
                        ),
                      ),
                      const SizedBox(width: GuardianSpace.sm),
                      AnimatedCount(
                        item.value,
                        style: context.text.labelMedium?.copyWith(
                          color: context.palette.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ExcludeSemantics(
                    child: AnimatedBar(
                      value: item.value / most,
                      color: item.tone?.of(context) ?? fill,
                      height: 5,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
