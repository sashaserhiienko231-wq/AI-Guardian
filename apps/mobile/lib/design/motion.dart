import 'package:flutter/material.dart';

/// Durations and helpers that respect the "reduce motion" preference.
abstract final class Motion {
  static const fast = Duration(milliseconds: 130);
  static const normal = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 650);
  static const curve = Curves.easeOutCubic;

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration of(BuildContext context, Duration duration) =>
      reduced(context) ? Duration.zero : duration;

  /// For [AnimatedSize], which breaks the layout when it gets no time at all.
  static Duration ofSize(BuildContext context) =>
      reduced(context) ? const Duration(microseconds: 1) : normal;
}

/// Fades and lifts its child into place once, optionally after a delay.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.order = 0});

  final Widget child;

  /// Position in a group; later items start a little later.
  final int order;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  static const _step = Duration(milliseconds: 35);
  static const _distance = 8.0;

  late final Duration _delay = _step * widget.order.clamp(0, 8);
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _delay + const Duration(milliseconds: 260),
  );
  late final Animation<double> _animation = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      _delay.inMilliseconds / _controller.duration!.inMilliseconds,
      1,
      curve: Motion.curve,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _animation,
    child: AnimatedBuilder(
      animation: _animation,
      child: widget.child,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, _distance * (1 - _animation.value)),
        child: child,
      ),
    ),
  );
}

/// Shrinks its child slightly while it is pressed.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  void _set(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.enabled ? (_) => _set(true) : null,
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _pressed ? 0.98 : 1,
      duration: Motion.of(context, const Duration(milliseconds: 90)),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// A whole number that counts to its new value.
class AnimatedCount extends StatelessWidget {
  const AnimatedCount(this.value, {super.key, this.style, this.format});

  final int value;
  final TextStyle? style;

  /// How the number is written, for example with spaces between thousands.
  final String Function(int value)? format;

  @override
  Widget build(BuildContext context) {
    final write = format ?? (value) => '$value';
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.curve,
      builder: (context, current, _) => Text(
        write(current.round()),
        maxLines: 1,
        semanticsLabel: write(value),
        style: (style ?? const TextStyle()).copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// A bar that moves to its new value between 0 and 1.
class AnimatedBar extends StatelessWidget {
  const AnimatedBar({
    super.key,
    required this.value,
    required this.color,
    this.height = 6,
  });

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.clamp(0, 1)),
    duration: Motion.of(context, Motion.slow),
    curve: Motion.curve,
    builder: (context, current, _) => LinearProgressIndicator(
      value: current,
      minHeight: height,
      color: color,
      backgroundColor: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(height),
    ),
  );
}

/// Smoothly changes size and cross-fades when its keyed child changes.
class SwitchReveal extends StatelessWidget {
  const SwitchReveal({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: Motion.ofSize(context),
    curve: Motion.curve,
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: Motion.of(context, Motion.normal),
      switchInCurve: Motion.curve,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        // The child is as wide as it would be without the animation.
        fit: StackFit.passthrough,
        children: [
          for (final child in previous)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(child: ExcludeSemantics(child: child)),
            ),
          ?current,
        ],
      ),
      child: child,
    ),
  );
}
