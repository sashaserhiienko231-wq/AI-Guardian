import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';
import 'tokens.dart';

enum ShieldState { idle, scanning, safe, unknown, warning, danger }

/// The brand shield. It draws itself once, and moves only while [state] is
/// [ShieldState.scanning], so an idle screen does not repaint.
class ShieldEmblem extends StatefulWidget {
  const ShieldEmblem({super.key, required this.state, this.size = 72});

  final ShieldState state;
  final double size;

  @override
  State<ShieldEmblem> createState() => _ShieldEmblemState();
}

class _ShieldEmblemState extends State<ShieldEmblem>
    with TickerProviderStateMixin {
  late final _entry = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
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
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _ShieldPainter(
            state: widget.state,
            color: switch (widget.state) {
              ShieldState.idle || ShieldState.scanning => palette.accent,
              ShieldState.safe => palette.success,
              ShieldState.unknown => palette.neutral,
              ShieldState.warning => palette.warning,
              ShieldState.danger => palette.danger,
            },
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
    required this.entry,
    required this.scan,
  }) : super(repaint: Listenable.merge([entry, scan]));

  final ShieldState state;
  final Color color;
  final Animation<double> entry;
  final Animation<double> scan;

  static Path _shield(Rect box) {
    final (l, t, w, h) = (box.left, box.top, box.width, box.height);
    Offset at(double x, double y) => Offset(l + w * x, t + h * y);
    final path = Path()..moveTo(l + w * 0.5, t);
    void curve(Offset a, Offset b, Offset end) =>
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, end.dx, end.dy);
    curve(at(0.64, 0.1), at(0.82, 0.15), at(1, 0.15));
    path.lineTo(l + w, t + h * 0.5);
    curve(at(1, 0.76), at(0.78, 0.92), at(0.5, 1));
    curve(at(0.22, 0.92), at(0, 0.76), at(0, 0.5));
    path.lineTo(l, t + h * 0.15);
    curve(at(0.18, 0.15), at(0.36, 0.1), at(0.5, 0));
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final drawn = Curves.easeInOutCubic.transform(
      (entry.value / 0.7).clamp(0, 1),
    );
    final glyph = Curves.easeOutBack.transform(
      ((entry.value - 0.55) / 0.45).clamp(0, 1),
    );
    final side = size.shortestSide;
    final center = size.center(Offset.zero);
    final box = Rect.fromCenter(
      center: center,
      width: side * 0.78,
      height: side * 0.92,
    );
    final outline = _shield(box);
    canvas.drawPath(
      outline,
      Paint()..color = color.withValues(alpha: 0.12 * drawn),
    );
    // One lighter half gives the flat shape an edge.
    canvas
      ..save()
      ..clipPath(outline)
      ..drawRect(
        Rect.fromLTRB(box.left, box.top, box.center.dx, box.bottom),
        Paint()
          ..color = color.withValues(
            alpha: (state == ShieldState.idle ? 0.5 : 0.1) * drawn,
          ),
      )
      ..restore();
    final metric = outline.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * drawn),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = side * 0.04
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    if (state == ShieldState.scanning) {
      _paintScan(canvas, outline, box, side);
    } else if (state != ShieldState.idle && glyph > 0) {
      _paintGlyph(canvas, center, side * 1.3, glyph);
    }
  }

  void _paintScan(Canvas canvas, Path outline, Rect box, double side) {
    final wave = 0.5 - 0.5 * math.cos(scan.value * 2 * math.pi);
    final y = box.top + box.height * (0.06 + 0.88 * wave);
    canvas
      ..save()
      ..clipPath(outline)
      ..drawRect(
        Rect.fromLTRB(box.left, box.top, box.right, y),
        Paint()..color = color.withValues(alpha: 0.16),
      )
      ..drawLine(
        Offset(box.left, y),
        Offset(box.right, y),
        Paint()
          ..color = color
          ..strokeWidth = side * 0.03,
      )
      ..restore();
  }

  void _paintGlyph(Canvas canvas, Offset center, double side, double scale) {
    final fill = Paint()..color = color;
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
          ..drawCircle(Offset(0, unit), side * 0.03, fill);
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
          ..drawCircle(Offset(0, unit * 1.08), side * 0.03, fill);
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

/// The mark of the application in the navigation and in dialogs.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: const _BrandPainter()),
  );
}

class _BrandPainter extends CustomPainter {
  const _BrandPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(side * 0.26)),
      Paint()..color = const Color(0xFF2E6BEA),
    );
    final box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side * 0.5,
      height: side * 0.6,
    );
    final shield = _ShieldPainter._shield(box);
    canvas
      ..drawPath(shield, Paint()..color = Colors.white)
      ..save()
      ..clipPath(shield)
      ..drawRect(
        Rect.fromLTRB(box.center.dx, box.top, box.right, box.bottom),
        Paint()..color = const Color(0xFFB9D0FF),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_BrandPainter oldDelegate) => false;
}
