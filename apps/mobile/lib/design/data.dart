import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'icons.dart';
import 'motion.dart';
import 'surfaces.dart';
import 'tokens.dart';

/// A column of an [AppDataTable].
class AppColumn<T> {
  const AppColumn({
    required this.label,
    required this.cell,
    this.flex = 1,
    this.width,
    this.minimumWidth = 0,
    this.numeric = false,
    this.sort,
    this.sorted,
    this.onSort,
  });

  final String label;
  final Widget Function(BuildContext context, T row) cell;
  final int flex;

  /// A fixed width instead of a share of the free room.
  final double? width;

  /// Below this width of the table the column is left out.
  final double minimumWidth;
  final bool numeric;

  /// Orders the rows when the heading is pressed.
  final Comparable<Object> Function(T row)? sort;

  /// The current direction when the owner of the rows orders them.
  final AppSort? sorted;
  final VoidCallback? onSort;
}

enum AppSort { ascending, descending }

/// Rows with equal columns. On a narrow place the owner shows cards instead.
class AppDataTable<T> extends StatefulWidget {
  const AppDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.rowKey,
    this.onOpen,
    this.openLabel,
    this.initialSort,
    this.initialDirection = AppSort.descending,
    this.maximumHeight,
  });

  final List<AppColumn<T>> columns;
  final List<T> rows;
  final Key Function(T row)? rowKey;
  final ValueChanged<T>? onOpen;
  final String Function(T row)? openLabel;

  /// Index of the column that orders the rows at first.
  final int? initialSort;
  final AppSort initialDirection;

  /// Scrolls the rows inside of the table; only the visible ones are built.
  final double? maximumHeight;

  @override
  State<AppDataTable<T>> createState() => _AppDataTableState<T>();
}

class _AppDataTableState<T> extends State<AppDataTable<T>> {
  static const _rowHeight = 48.0;

  final _scroll = ScrollController();
  late int? _sort = widget.initialSort;
  late AppSort _direction = widget.initialDirection;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _order(int column) => setState(() {
    _direction = _sort == column && _direction == AppSort.ascending
        ? AppSort.descending
        : AppSort.ascending;
    _sort = column;
  });

  List<T> get _rows {
    final sort = _sort == null ? null : widget.columns[_sort!].sort;
    if (sort == null) return widget.rows;
    final sign = _direction == AppSort.ascending ? 1 : -1;
    // Equal rows keep their order, which `List.sort` does not promise.
    final indexed = widget.rows.indexed.toList()
      ..sort((a, b) {
        final order = sort(a.$2).compareTo(sort(b.$2)) * sign;
        return order != 0 ? order : a.$1.compareTo(b.$1);
      });
    return [for (final (_, row) in indexed) row];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = [
        for (final (index, column) in widget.columns.indexed)
          if (constraints.maxWidth >= column.minimumWidth) (index, column),
      ];
      final rows = _rows;
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final height = _rowHeight * scale.clamp(1, 2);
      Widget line(List<Widget> cells) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: GuardianSpace.lg),
        child: Row(
          children: [
            for (final (position, (_, column)) in columns.indexed) ...[
              if (position > 0) const SizedBox(width: GuardianSpace.lg),
              if (column.width case final width?)
                SizedBox(
                  width: width * scale.clamp(1, 1.5),
                  child: cells[position],
                )
              else
                Expanded(flex: column.flex, child: cells[position]),
            ],
          ],
        ),
      );
      Widget row(T value) => _TableRow(
        key: widget.rowKey?.call(value),
        height: height,
        label: widget.openLabel?.call(value),
        onTap: widget.onOpen == null ? null : () => widget.onOpen!(value),
        child: line([
          for (final (_, column) in columns)
            Align(
              alignment: column.numeric
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: DefaultTextStyle.merge(
                style: context.text.bodyMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                child: column.cell(context, value),
              ),
            ),
        ]),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            constraints: BoxConstraints(minHeight: 38 * scale),
            color: context.palette.raised.withValues(alpha: 0.55),
            child: line([
              for (final (index, column) in columns)
                _HeaderCell(
                  label: column.label,
                  numeric: column.numeric,
                  sorted:
                      column.sorted ??
                      (index == _sort && column.sort != null
                          ? _direction
                          : null),
                  onTap:
                      column.onSort ??
                      (column.sort == null ? null : () => _order(index)),
                ),
            ]),
          ),
          const Divider(),
          if (widget.maximumHeight case final maximum?)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maximum),
              child: Scrollbar(
                controller: _scroll,
                child: ListView.builder(
                  controller: _scroll,
                  shrinkWrap: true,
                  itemExtent: height,
                  itemCount: rows.length,
                  itemBuilder: (_, index) => row(rows[index]),
                ),
              ),
            )
          else
            for (final value in rows) row(value),
        ],
      );
    },
  );
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell({
    required this.label,
    required this.numeric,
    required this.sorted,
    required this.onTap,
  });

  final String label;
  final bool numeric;
  final AppSort? sorted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final active = sorted != null;
    final content = Row(
      mainAxisAlignment: numeric
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.labelMedium?.copyWith(
              color: active ? palette.text : palette.muted,
            ),
          ),
        ),
        if (onTap != null)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(
              switch (sorted) {
                AppSort.ascending => AppIcons.arrowUp,
                AppSort.descending => AppIcons.arrowDown,
                null => AppIcons.chevronsUpDown,
              },
              size: 13,
              color: active ? palette.accent : palette.faint,
            ),
          ),
      ],
    );
    if (onTap == null) return content;
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        borderRadius: BorderRadius.circular(GuardianRadius.small),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: content,
        ),
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({
    super.key,
    required this.child,
    required this.height,
    this.onTap,
    this.label,
  });

  final Widget child;
  final double height;
  final VoidCallback? onTap;
  final String? label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.outline)),
    ),
    child: SizedBox(
      height: height,
      child: onTap == null
          ? child
          : Semantics(
              button: true,
              label: label,
              child: InkWell(onTap: onTap, child: child),
            ),
    ),
  );
}

/// How high a risk is, as four steps with a fixed colour.
class ThreatIndicator extends StatelessWidget {
  const ThreatIndicator({
    super.key,
    required this.level,
    required this.tone,
    this.width = 52,
  });

  /// Filled steps, 0 to 4.
  final int level;
  final Tone tone;
  final double width;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: width,
      child: Row(
        children: [
          for (var step = 0; step < 4; step++) ...[
            if (step > 0) const SizedBox(width: 3),
            Expanded(
              child: AnimatedContainer(
                duration: Motion.of(context, Motion.normal),
                height: 5,
                decoration: BoxDecoration(
                  color: step < level
                      ? tone.of(context)
                      : context.palette.outlineStrong.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// The result of a check on a scale from 0 to 100, with the limits at which
/// the level changes.
class RiskScoreIndicator extends StatelessWidget {
  const RiskScoreIndicator({
    super.key,
    required this.value,
    required this.tone,
    required this.label,
    this.limits = const [20, 40],
    this.start,
    this.end,
    this.unit = '/100',
  });

  /// Null means that there is nothing to rate yet.
  final int? value;
  final Tone tone;
  final String label;

  /// Where the scale changes its meaning.
  final List<int> limits;

  /// The words below both ends of the scale.
  final String? start;
  final String? end;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = tone.of(context);
    final number = value;
    return Semantics(
      label: '$label: ${number == null ? '—' : '$number$unit'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: context.text.labelMedium,
                  maxLines: 2,
                ),
              ),
              Text.rich(
                TextSpan(
                  text: number == null ? '—' : '$number',
                  style: context.text.headlineMedium?.digits.copyWith(
                    color: color,
                  ),
                  children: [
                    if (number != null)
                      TextSpan(
                        text: unit,
                        style: context.text.labelMedium?.digits,
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: (number ?? 0) / 100),
            duration: Motion.of(context, Motion.slow),
            curve: Motion.curve,
            builder: (context, progress, _) => CustomPaint(
              size: const Size(double.infinity, 14),
              painter: _ScalePainter(
                progress: number == null ? null : progress,
                color: color,
                track: palette.raised,
                mark: palette.outlineStrong,
                ring: palette.surface,
                limits: limits,
              ),
            ),
          ),
          if (start != null || end != null)
            Row(
              children: [
                Expanded(
                  child: Text(start ?? '', style: context.text.labelSmall),
                ),
                Text(end ?? '', style: context.text.labelSmall),
              ],
            ),
        ],
      ),
    );
  }
}

class _ScalePainter extends CustomPainter {
  const _ScalePainter({
    required this.progress,
    required this.color,
    required this.track,
    required this.mark,
    required this.ring,
    required this.limits,
  });

  final double? progress;
  final Color color;
  final Color track;
  final Color mark;
  final Color ring;
  final List<int> limits;

  @override
  void paint(Canvas canvas, Size size) {
    const height = 6.0;
    final middle = size.height / 2;
    RRect bar(double from, double to) => RRect.fromLTRBR(
      from,
      middle - height / 2,
      to,
      middle + height / 2,
      const Radius.circular(height / 2),
    );
    canvas.drawRRect(bar(0, size.width), Paint()..color = track);
    final progress = this.progress;
    if (progress != null && progress > 0) {
      canvas.drawRRect(
        bar(0, (size.width * progress).clamp(height, size.width)),
        Paint()..color = color,
      );
    }
    final line = Paint()
      ..color = mark
      ..strokeWidth = 1.5;
    for (final limit in limits) {
      final x = size.width * limit / 100;
      canvas.drawLine(Offset(x, 1), Offset(x, size.height - 1), line);
    }
    if (progress != null) {
      final x = (size.width * progress).clamp(6.0, size.width - 6);
      canvas
        ..drawCircle(Offset(x, middle), 7, Paint()..color = ring)
        ..drawCircle(Offset(x, middle), 5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_ScalePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.track != track;
}

/// A ring that shows a value out of 100 and moves to every new value.
class ScoreRing extends StatelessWidget {
  const ScoreRing({
    super.key,
    required this.value,
    required this.tone,
    this.size = 116,
    this.caption,
    this.unit = '/100',
    this.emblem,
  });

  /// Null means that there is nothing to rate yet.
  final int? value;
  final Tone tone;
  final double size;
  final String? caption;
  final String unit;

  /// Above the number; only a large ring has room for it.
  final Widget? emblem;

  @override
  Widget build(BuildContext context) {
    final number = context.text.displaySmall?.digits.copyWith(
      fontSize: size * (emblem == null ? 0.25 : 0.2),
      height: 1.2,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: (value ?? 0) / 100),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.curve,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?emblem,
            SizedBox(
              width: size * 0.66,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    text: value == null ? '—' : '$value',
                    children: [
                      if (value != null)
                        TextSpan(
                          text: unit,
                          style: TextStyle(
                            fontSize: number?.fontSize == null
                                ? null
                                : number!.fontSize! * 0.5,
                            color: context.palette.muted,
                          ),
                        ),
                    ],
                  ),
                  style: number,
                ),
              ),
            ),
            if (caption != null)
              SizedBox(
                width: size * 0.6,
                child: Text(
                  caption!,
                  textAlign: TextAlign.center,
                  // The ring does not grow with the text around it.
                  textScaler: TextScaler.noScaling,
                  style: context.text.labelSmall?.copyWith(height: 1.2),
                ),
              ),
          ],
        ),
      ),
      builder: (context, progress, child) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(
            progress: progress,
            color: tone.of(context),
            track: context.palette.outlineStrong,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A scale of short lines, like on an instrument.
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = size.shortestSide / 2 - 1.5;
    final inner = outer - size.shortestSide * 0.07;
    // About as far apart on a small ring as on a large one.
    final count = (outer * 0.8).round().clamp(36, 72);
    final lit = progress * count;
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4;
    for (var index = 0; index < count; index++) {
      final direction = Offset.fromDirection(
        (index / count - 0.25) * 2 * math.pi,
      );
      canvas.drawLine(
        center + direction * inner,
        center + direction * outer,
        paint..color = Color.lerp(track, color, (lit - index).clamp(0, 1))!,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.track != track;
}

/// Rows of one group with lines between them, inside of one card.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.icon,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SecurityCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title,
          subtitle: subtitle,
          icon: icon,
          trailing: trailing,
        ),
        const SizedBox(height: GuardianSpace.md),
        for (final (index, child) in children.indexed) ...[
          if (index > 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: GuardianSpace.sm),
              child: Divider(),
            ),
          child,
        ],
      ],
    ),
  );
}

/// The name of a setting on the left and its control on the right.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.text.titleSmall),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(subtitle!, style: context.text.bodySmall),
            ),
        ],
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: GuardianSpace.xs),
        child: constraints.maxWidth < 440
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text,
                  const SizedBox(height: GuardianSpace.sm),
                  child,
                ],
              )
            : Row(
                children: [
                  Expanded(child: text),
                  const SizedBox(width: GuardianSpace.lg),
                  child,
                ],
              ),
      );
    },
  );
}
