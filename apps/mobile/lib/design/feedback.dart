import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'controls.dart';
import 'icons.dart';
import 'motion.dart';
import 'surfaces.dart';
import 'tokens.dart';

/// A state in one or two words. The icon keeps it readable without colours.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final Tone tone;

  /// Without it the badge starts with a dot.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = tone.of(context);
    return AnimatedContainer(
      duration: Motion.of(context, Motion.normal),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(GuardianRadius.small),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, color: color, size: 14)
          else
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: context.text.labelMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What is shown where there is nothing to show yet, and what to do about it.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.tone = Tone.accent,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final Tone tone;
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      vertical: compact ? GuardianSpace.lg : GuardianSpace.xxl,
      horizontal: GuardianSpace.lg,
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Reveal(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconTile(icon, tone: tone, size: compact ? 40 : 48),
              const SizedBox(height: GuardianSpace.lg),
              Text(
                title,
                textAlign: TextAlign.center,
                style: context.text.titleMedium,
              ),
              const SizedBox(height: GuardianSpace.xs),
              Text(
                message,
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(
                  color: context.palette.muted,
                ),
              ),
              if (action != null) ...[
                const SizedBox(height: GuardianSpace.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// A message inside of a page, with the colour of its importance.
class NotificationCard extends StatelessWidget {
  const NotificationCard({
    super.key,
    required this.message,
    this.tone = Tone.accent,
    this.icon,
    this.title,
    this.action,
    this.onClose,
    this.closeLabel,
  });

  final String message;
  final Tone tone;

  /// Follows from [tone] when it is left out.
  final IconData? icon;
  final String? title;
  final Widget? action;
  final VoidCallback? onClose;
  final String? closeLabel;

  @override
  Widget build(BuildContext context) {
    final color = tone.of(context);
    final mark =
        icon ??
        switch (tone) {
          Tone.success => AppIcons.circleCheck,
          Tone.warning => AppIcons.triangleAlert,
          Tone.danger => AppIcons.octagonAlert,
          _ => AppIcons.info,
        };
    return SecurityCard(
      tone: tone,
      padding: const EdgeInsets.fromLTRB(
        GuardianSpace.lg,
        GuardianSpace.md,
        GuardianSpace.md,
        GuardianSpace.md,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final content = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(mark, color: color, size: 18),
              ),
              const SizedBox(width: GuardianSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(title!, style: context.text.titleSmall),
                      ),
                    Text(message, style: context.text.bodyMedium),
                  ],
                ),
              ),
            ],
          );
          final close = onClose == null
              ? null
              : AppIconButton(
                  icon: AppIcons.x,
                  tooltip: closeLabel ?? '',
                  onPressed: onClose,
                );
          if (action == null) {
            return Row(
              children: [
                Expanded(child: content),
                ?close,
              ],
            );
          }
          if (constraints.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: content),
                    ?close,
                  ],
                ),
                const SizedBox(height: GuardianSpace.sm),
                Padding(
                  padding: const EdgeInsets.only(left: 30),
                  child: action,
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: content),
              const SizedBox(width: GuardianSpace.lg),
              action!,
              ?close,
            ],
          );
        },
      ),
    );
  }
}

/// Something failed; [onRetry] tries it again.
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
    this.title,
  });

  final String message;
  final String? title;
  final String retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: NotificationCard(
      icon: AppIcons.circleAlert,
      tone: Tone.danger,
      title: title,
      message: message,
      action: onRetry == null
          ? null
          : SecondaryButton(
              icon: AppIcons.refreshCw,
              onPressed: onRetry,
              label: retryLabel,
            ),
    ),
  );
}

/// Placeholders in the shape of the content that is loading.
class LoadingState extends StatefulWidget {
  const LoadingState({
    super.key,
    required this.label,
    this.count = 3,
    this.height = 56,
    this.columns = 1,
  });

  final String label;
  final int count;
  final double height;
  final int columns;

  @override
  State<LoadingState> createState() => _LoadingStateState();
}

class _LoadingStateState extends State<LoadingState>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
    lowerBound: 0.4,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _controller.value = 0.75;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final block = Container(
      height: widget.height,
      margin: const EdgeInsets.only(bottom: GuardianSpace.sm),
      decoration: BoxDecoration(
        color: context.palette.raised,
        borderRadius: BorderRadius.circular(GuardianRadius.medium),
      ),
    );
    return Semantics(
      label: widget.label,
      child: RepaintBoundary(
        child: FadeTransition(
          opacity: _controller,
          child: Column(
            children: [
              for (var row = 0; row < widget.count; row++)
                Row(
                  children: [
                    for (var column = 0; column < widget.columns; column++) ...[
                      if (column > 0) const SizedBox(width: GuardianSpace.md),
                      Expanded(child: block),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a bottom sheet on a phone and a dialog on a wide screen.
///
/// A [tall] panel keeps its height while its content changes, and the content
/// scrolls by itself. On a wide screen one in the [corner] opens below the
/// buttons of the top bar.
Future<T?> showGuardianPanel<T>(
  BuildContext context, {
  required String title,
  required String closeLabel,
  required WidgetBuilder builder,
  String? subtitle,
  double width = 600,
  bool tall = false,
  bool corner = false,
}) {
  final window = MediaQuery.sizeOf(context);
  final sheet = window.width < 700;
  Widget panel(BuildContext context) => Column(
    mainAxisSize: tall ? MainAxisSize.max : MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        // The handle of a sheet brings its own space.
        padding: EdgeInsets.fromLTRB(
          GuardianSpace.xl,
          sheet ? 0 : GuardianSpace.lg,
          GuardianSpace.md,
          GuardianSpace.md,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(title, style: context.text.titleLarge),
                  ),
                  if (subtitle != null)
                    Text(subtitle, style: context.text.bodySmall),
                ],
              ),
            ),
            AppIconButton(
              icon: AppIcons.x,
              tooltip: closeLabel,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
      const Divider(),
      if (tall)
        Expanded(child: builder(context))
      else
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(GuardianSpace.xl),
            child: builder(context),
          ),
        ),
    ],
  );

  if (sheet) {
    return showModalBottomSheet<T>(
      context: context,
      // Above the navigation bar, which would otherwise lead away from here.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      sheetAnimationStyle: _panelMotion(context),
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        // `useSafeArea` leaves the bottom out, where Android has its buttons.
        child: SafeArea(top: false, child: panel(context)),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    animationStyle: _panelMotion(context),
    barrierColor: corner ? Colors.transparent : null,
    builder: (context) => Dialog(
      alignment: corner ? Alignment.topRight : null,
      insetPadding: corner ? const EdgeInsets.fromLTRB(12, 60, 12, 12) : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width,
          maxHeight: math.min(window.height * 0.86, tall ? 760 : 1200),
        ),
        child: panel(context),
      ),
    ),
  );
}

AnimationStyle? _panelMotion(BuildContext context) =>
    Motion.reduced(context) ? AnimationStyle.noAnimation : null;

/// Asks before an action that cannot be undone or may be dangerous.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required Widget content,
  required String confirmLabel,
  required String cancelLabel,
  IconData icon = AppIcons.triangleAlert,
  bool destructive = true,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    animationStyle: _panelMotion(context),
    builder: (context) => ConfirmDialog(
      title: title,
      content: content,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      icon: icon,
      tone: destructive ? Tone.danger : Tone.warning,
    ),
  );
  return confirmed ?? false;
}

/// The question behind [confirmAction]. Enter chooses the harmless answer.
class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog({
    super.key,
    required this.title,
    required this.content,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.icon,
    required this.tone,
  });

  final String title;
  final Widget content;
  final String confirmLabel;
  final String cancelLabel;
  final IconData icon;
  final Tone tone;

  @override
  Widget build(BuildContext context) => AlertDialog(
    titlePadding: const EdgeInsets.fromLTRB(
      GuardianSpace.xl,
      GuardianSpace.xl,
      GuardianSpace.xl,
      GuardianSpace.sm,
    ),
    contentPadding: const EdgeInsets.fromLTRB(
      GuardianSpace.xl,
      0,
      GuardianSpace.xl,
      GuardianSpace.lg,
    ),
    title: Row(
      children: [
        IconTile(icon, tone: tone),
        const SizedBox(width: GuardianSpace.md),
        Expanded(child: Text(title)),
      ],
    ),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: content,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(true),
        style: TextButton.styleFrom(foregroundColor: tone.of(context)),
        child: Text(confirmLabel),
      ),
      FilledButton(
        autofocus: true,
        onPressed: () => Navigator.of(context).pop(false),
        child: Text(cancelLabel),
      ),
    ],
  );
}

/// A short message at the bottom of the window that goes away by itself.
void showNotice(
  BuildContext context,
  String message, {
  IconData icon = AppIcons.info,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        width: MediaQuery.sizeOf(context).width >= 700 ? 440 : null,
        content: Row(
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: GuardianSpace.md),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}

/// The state of a check while it is running, step by step.
class ProgressSteps extends StatelessWidget {
  const ProgressSteps({super.key, required this.steps, required this.current});

  final List<String> steps;
  final int current;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (index, step) in steps.indexed)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 16,
                child: index < current
                    ? Icon(
                        AppIcons.circleCheck,
                        size: 16,
                        color: context.palette.success,
                      )
                    : index == current
                    ? const BusyIndicator(size: 14)
                    : Icon(
                        AppIcons.circle,
                        size: 16,
                        color: context.palette.outlineStrong,
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  step,
                  style: context.text.bodySmall?.copyWith(
                    color: index <= current
                        ? context.palette.text
                        : context.palette.faint,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
