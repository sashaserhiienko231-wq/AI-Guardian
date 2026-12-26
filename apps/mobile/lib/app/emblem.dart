import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'design_system.dart';
import 'motion.dart';

enum ShieldState { idle, scanning, safe, unknown, warning, danger }

/// The brand shield. It draws itself once, and moves only while [state] is
/// [ShieldState.scanning], so an idle screen does not repaint.
class ShieldEmblem extends StatefulWidget {
  const ShieldEmblem({super.key, required this.state, this.size = 96});

  final ShieldState state;
  final double size;

  @override
  State<ShieldEmblem> createState() => _ShieldEmblemState();
}

class _ShieldEmblemState extends State<ShieldEmblem>
    with TickerProviderStateMixin {
  late final _entry = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final _scan = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update(restart: _entry.isDismissed);
  }

  @override
  void didUpdateWidget(ShieldEmblem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) _update(restart: true);
  }

  void _update({required bool restart}) {
    final reduced = Motion.reduced(context);
    if (reduced) {
      _entry.value = 1;
    } else if (restart) {
      _entry.forward(from: 0);
    }
    if (widget.state == ShieldState.scanning && !reduced) {
      if (!_scan.isAnimating) _scan.repeat();
    } else {
      _scan
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    _scan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = switch (widget.state) {
      ShieldState.idle || ShieldState.scanning => palette.cyan,
      ShieldState.safe => palette.success,
      ShieldState.unknown => palette.info,
      ShieldState.warning => palette.warning,
      ShieldState.danger => palette.danger,
    };
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _ShieldPainter(
            state: widget.state,
            color: color,
            accent:
                widget.state == ShieldState.idle ||
                    widget.state == ShieldState.scanning
                ? palette.blue
                : color,
            entry: _entry,
            scan: _scan,
          ),
        ),
      ),
    );
  }
}

class _ShieldPainter extends CustomPainter {
  _ShieldPainter({
    required this.state,
    required this.color,
    required this.accent,
    required this.entry,
    required this.scan,
  }) : super(repaint: Listenable.merge([entry, scan]));

  final ShieldState state;
  final Color color;
  final Color accent;
  final Animation<double> entry;
  final Animation<double> scan;

  static Path _shield(Rect box) {
    final (l, t, w, h) = (box.left, box.top, box.width, box.height);
    return Path()
      ..moveTo(l + w * 0.5, t)
      ..cubicTo(
        l + w * 0.64,
        t + h * 0.1,
        l + w * 0.82,
        t + h * 0.15,
        l + w,
        t + h * 0.15,
      )
      ..lineTo(l + w, t + h * 0.5)
      ..cubicTo(
        l + w,
        t + h * 0.76,
        l + w * 0.78,
        t + h * 0.92,
        l + w * 0.5,
        t + h,
      )
      ..cubicTo(l + w * 0.22, t + h * 0.92, l, t + h * 0.76, l, t + h * 0.5)
      ..lineTo(l, t + h * 0.15)
      ..cubicTo(
        l + w * 0.18,
        t + h * 0.15,
        l + w * 0.36,
        t + h * 0.1,
        l + w * 0.5,
        t,
      )
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final drawn = Curves.easeInOutCubic.transform(
      (entry.value / 0.7).clamp(0, 1),
    );
    final glyph = Curves.easeOutBack.transform(
      ((entry.value - 0.55) / 0.45).clamp(0, 1),
    );
    final center = size.center(Offset.zero);
    final side = size.shortestSide;
    canvas.drawCircle(
      center,
      side * 0.5,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.26 * entry.value),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: side * 0.5)),
    );

    final box = Rect.fromCenter(
      center: center,
      width: side * 0.58,
      height: side * 0.68,
    );
    final outline = _shield(box);
    canvas.drawPath(
      outline,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.3 * drawn),
            color.withValues(alpha: 0.1 * drawn),
          ],
        ).createShader(box),
    );
    final metric = outline.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * drawn),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = side * 0.032
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [accent, color],
        ).createShader(box),
    );

    if (state == ShieldState.scanning) {
      _paintScan(canvas, outline, box, side);
    } else if (state == ShieldState.idle) {
      _paintHalf(canvas, outline, box, drawn);
    } else if (glyph > 0) {
      _paintGlyph(canvas, center, side, glyph);
    }
  }

  /// Nothing was checked, so the shield shows no mark that could be read as
  /// a result.
  void _paintHalf(Canvas canvas, Path outline, Rect box, double progress) {
    final half = Rect.fromLTRB(
      box.left,
      box.top,
      box.center.dx,
      box.top + box.height * progress,
    );
    canvas
      ..save()
      ..clipPath(outline)
      ..drawRect(
        half,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accent.withValues(alpha: 0.75),
              color.withValues(alpha: 0.55),
            ],
          ).createShader(box),
      )
      ..restore();
  }

  void _paintScan(Canvas canvas, Path outline, Rect box, double side) {
    final wave = 0.5 - 0.5 * math.cos(scan.value * 2 * math.pi);
    final y = box.top + box.height * (0.06 + 0.88 * wave);
    canvas
      ..save()
      ..clipPath(outline);
    final band = Rect.fromLTRB(box.left, y - side * 0.13, box.right, y);
    canvas
      ..drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.34)],
          ).createShader(band),
      )
      ..drawLine(
        Offset(box.left, y),
        Offset(box.right, y),
        Paint()
          ..color = color
          ..strokeWidth = side * 0.018,
      )
      ..restore();
  }

  void _paintGlyph(Canvas canvas, Offset center, double side, double scale) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * 0.05
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final unit = side * 0.12;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(math.max(scale, 0.01));
    switch (state) {
      case ShieldState.warning || ShieldState.danger:
        canvas
          ..drawLine(Offset(0, -unit), Offset(0, unit * 0.25), paint)
          ..drawCircle(Offset(0, unit), side * 0.03, Paint()..color = color);
      case ShieldState.unknown:
        canvas
          ..drawPath(
            Path()
              ..moveTo(-unit * 0.62, -unit * 0.5)
              ..cubicTo(
                -unit * 0.62,
                -unit * 1.35,
                unit * 0.68,
                -unit * 1.35,
                unit * 0.68,
                -unit * 0.5,
              )
              ..cubicTo(unit * 0.68, 0, 0, -unit * 0.02, 0, unit * 0.4),
            paint,
          )
          ..drawCircle(
            Offset(0, unit * 1.08),
            side * 0.03,
            Paint()..color = color,
          );
      case _:
        canvas.drawPath(
          Path()
            ..moveTo(-unit, 0)
            ..lineTo(-unit * 0.25, unit * 0.75)
            ..lineTo(unit * 1.05, -unit * 0.7),
          paint,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShieldPainter oldDelegate) =>
      oldDelegate.state != state || oldDelegate.color != color;
}

/// A ring that shows a value out of 100 and moves to every new value.
class ScoreRing extends StatelessWidget {
  const ScoreRing({
    super.key,
    required this.value,
    required this.color,
    this.size = 132,
    this.caption,
  });

  /// Null means that there is nothing to rate yet.
  final int? value;
  final Color color;
  final double size;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: (value ?? 0) / 100),
      duration: Motion.of(context, const Duration(milliseconds: 1000)),
      curve: Motion.curve,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value == null ? '—' : '$value/100',
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: size * 0.18,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (caption != null)
              SizedBox(
                width: size * 0.62,
                child: Text(
                  caption!,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: context.palette.muted,
                    height: 1.2,
                  ),
                ),
              ),
          ],
        ),
      ),
      builder: (context, progress, child) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(progress: progress, color: color),
          child: child,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.progress, required this.color});

  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.075;
    final box = Offset.zero & size;
    final ring = box.deflate(stroke);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: 0.13);
    canvas.drawArc(ring, _start, _sweep, false, paint);
    if (progress <= 0) return;
    paint
      ..color = color
      ..shader = SweepGradient(
        colors: [color.withValues(alpha: 0.45), color],
        endAngle: _sweep,
        transform: const GradientRotation(_start),
      ).createShader(box);
    canvas.drawArc(ring, _start, _sweep * progress, false, paint);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
