import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion.dart';

/// Colours with a fixed meaning: green is confirmed, blue-grey is unknown,
/// amber is a warning and red is a threat.
@immutable
class GuardianPalette extends ThemeExtension<GuardianPalette> {
  const GuardianPalette({
    required this.background,
    required this.backgroundGlow,
    required this.surface,
    required this.surfaceHigh,
    required this.outline,
    required this.text,
    required this.muted,
    required this.primary,
    required this.blue,
    required this.cyan,
    required this.purple,
    required this.success,
    required this.info,
    required this.warning,
    required this.danger,
  });

  static const dark = GuardianPalette(
    background: Color(0xFF070B17),
    backgroundGlow: Color(0xFF14264F),
    surface: Color(0xFF0F172B),
    surfaceHigh: Color(0xFF17213C),
    outline: Color(0xFF243150),
    text: Color(0xFFEEF3FF),
    muted: Color(0xFF9AA9C9),
    primary: Color(0xFF2F6BFF),
    blue: Color(0xFF6BA2FF),
    cyan: Color(0xFF35D6F2),
    purple: Color(0xFFA78BFA),
    success: Color(0xFF3BDB92),
    info: Color(0xFF9DB4E3),
    warning: Color(0xFFFFB84D),
    danger: Color(0xFFFF6B7E),
  );

  static const light = GuardianPalette(
    background: Color(0xFFF3F6FC),
    backgroundGlow: Color(0xFFDCE8FF),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFEBF1FB),
    outline: Color(0xFFD5DFEF),
    text: Color(0xFF101A2F),
    muted: Color(0xFF536280),
    primary: Color(0xFF2458E6),
    blue: Color(0xFF1F5AE0),
    cyan: Color(0xFF0B7285),
    purple: Color(0xFF6A46DC),
    success: Color(0xFF0B7548),
    info: Color(0xFF46598A),
    warning: Color(0xFF935400),
    danger: Color(0xFFC2213A),
  );

  final Color background;
  final Color backgroundGlow;
  final Color surface;
  final Color surfaceHigh;
  final Color outline;
  final Color text;
  final Color muted;

  /// Fill of the main buttons; readable with white text.
  final Color primary;
  final Color blue;
  final Color cyan;
  final Color purple;
  final Color success;
  final Color info;
  final Color warning;
  final Color danger;

  @override
  GuardianPalette copyWith() => this;

  @override
  GuardianPalette lerp(GuardianPalette? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return GuardianPalette(
      background: mix(background, other.background),
      backgroundGlow: mix(backgroundGlow, other.backgroundGlow),
      surface: mix(surface, other.surface),
      surfaceHigh: mix(surfaceHigh, other.surfaceHigh),
      outline: mix(outline, other.outline),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      primary: mix(primary, other.primary),
      blue: mix(blue, other.blue),
      cyan: mix(cyan, other.cyan),
      purple: mix(purple, other.purple),
      success: mix(success, other.success),
      info: mix(info, other.info),
      warning: mix(warning, other.warning),
      danger: mix(danger, other.danger),
    );
  }
}

extension GuardianContext on BuildContext {
  GuardianPalette get palette =>
      Theme.of(this).extension<GuardianPalette>() ?? GuardianPalette.dark;
  TextTheme get text => Theme.of(this).textTheme;
}

abstract final class GuardianSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
}

abstract final class GuardianRadius {
  static const small = 12.0;
  static const medium = 18.0;
  static const large = 24.0;
}

abstract final class GuardianTheme {
  static final dark = _build(Brightness.dark, GuardianPalette.dark);
  static final light = _build(Brightness.light, GuardianPalette.light);

  static ThemeData _build(Brightness brightness, GuardianPalette palette) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette.primary,
          brightness: brightness,
        ).copyWith(
          primary: palette.primary,
          onPrimary: Colors.white,
          secondary: palette.cyan,
          tertiary: palette.purple,
          surface: palette.surface,
          onSurface: palette.text,
          onSurfaceVariant: palette.muted,
          surfaceContainerHighest: palette.surfaceHigh,
          surfaceContainerHigh: palette.surface,
          surfaceContainer: palette.surface,
          outline: palette.outline,
          outlineVariant: palette.outline,
          error: palette.danger,
        );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Segoe UI',
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(GuardianRadius.small),
    );
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(GuardianRadius.small),
          borderSide: BorderSide(color: color, width: width),
        );
    const label = TextStyle(
      fontFamily: 'Segoe UI',
      fontWeight: FontWeight.w600,
      fontSize: 14,
    );
    // The system bars of the phone. Flutter would take the transparent app bar
    // for a black one, and gives a light theme white navigation buttons.
    final dark = brightness == Brightness.dark;
    final systemBars =
        (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: palette.surface,
              systemNavigationBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
              // Android 15 and later would cover the application with grey.
              systemNavigationBarContrastEnforced: false,
            );

    return base.copyWith(
      extensions: [palette],
      scaffoldBackgroundColor: palette.background,
      dividerColor: palette.outline,
      dividerTheme: DividerThemeData(color: palette.outline, space: 1),
      textTheme: base.textTheme.apply(
        bodyColor: palette.text,
        displayColor: palette.text,
      ),
      iconTheme: IconThemeData(color: palette.muted, size: 21),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.background.withValues(alpha: 0.55),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        hintStyle: TextStyle(color: palette.muted.withValues(alpha: 0.85)),
        labelStyle: TextStyle(color: palette.muted),
        prefixIconColor: palette.muted,
        suffixIconColor: palette.muted,
        errorMaxLines: 3,
        helperMaxLines: 3,
        border: border(palette.outline),
        enabledBorder: border(palette.outline),
        focusedBorder: border(palette.blue, 1.6),
        errorBorder: border(palette.danger),
        focusedErrorBorder: border(palette.danger, 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: shape,
          textStyle: label,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          foregroundColor: palette.text,
          side: BorderSide(color: palette.outline),
          shape: shape,
          textStyle: label,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          foregroundColor: palette.blue,
          shape: shape,
          textStyle: label,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(shape),
          side: WidgetStatePropertyAll(BorderSide(color: palette.outline)),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Colors.white
                : palette.text,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? palette.primary : null,
          ),
          textStyle: const WidgetStatePropertyAll(label),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: palette.surfaceHigh,
        side: BorderSide(color: palette.outline),
        shape: shape,
        labelStyle: label.copyWith(color: palette.text),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? Colors.white : null,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.cyan,
        linearTrackColor: palette.cyan.withValues(alpha: 0.14),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GuardianRadius.large),
          side: BorderSide(color: palette.outline),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: palette.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(GuardianRadius.large),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GuardianRadius.small),
          side: BorderSide(color: palette.outline),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.primary.withValues(alpha: 0.24),
        height: 68,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 23,
            color: states.contains(WidgetState.selected)
                ? palette.blue
                : palette.muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? palette.text
                : palette.muted,
          ),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: palette.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: systemBars,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: palette.muted,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: GuardianSpace.lg,
          vertical: GuardianSpace.xs,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: const Color(0xFF1B2643),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12.5),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1B2643),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: shape,
        elevation: 6,
      ),
    );
  }
}

/// Static background with two soft light sources.
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        // A gradient replaces the colour below it, so both ends are opaque.
        gradient: RadialGradient(
          center: const Alignment(0.85, -1.15),
          radius: 1.25,
          colors: [
            Color.lerp(palette.background, palette.backgroundGlow, 0.75)!,
            palette.background,
          ],
        ),
      ),
      child: child,
    );
  }
}

/// Common frame of every screen: heading, width limit and scrolling.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.maxWidth = 1240,
    this.fill = false,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final Widget child;
  final double maxWidth;

  /// Gives the child the remaining height instead of scrolling the page.
  final bool fill;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 600;
      final padding = EdgeInsets.fromLTRB(
        compact ? GuardianSpace.md : GuardianSpace.xl,
        compact ? GuardianSpace.sm : GuardianSpace.lg,
        compact ? GuardianSpace.md : GuardianSpace.xl,
        compact ? GuardianSpace.md : GuardianSpace.xl,
      );
      // A phone on its side, or with an open keyboard, has little height.
      final low = fill && constraints.maxHeight < 360;
      final heading = PageHeading(
        title: title,
        subtitle: low ? '' : subtitle,
        actions: actions,
      );
      final gap = SizedBox(
        height: compact ? GuardianSpace.md : GuardianSpace.lg,
      );
      Widget frame(Widget content) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: content,
        ),
      );
      if (fill) {
        return Padding(
          padding: padding,
          child: frame(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (constraints.maxHeight >= 200) ...[heading, gap],
                Expanded(child: child),
              ],
            ),
          ),
        );
      }
      return SingleChildScrollView(
        padding: padding,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: frame(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [heading, gap, child],
          ),
        ),
      );
    },
  );
}

class PageHeading extends StatelessWidget {
  const PageHeading({
    super.key,
    required this.title,
    required this.subtitle,
    this.actions = const [],
  });

  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: context.text.headlineSmall?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: GuardianSpace.xs),
              Text(
                subtitle,
                style: context.text.bodyMedium?.copyWith(
                  color: context.palette.muted,
                ),
              ),
            ],
          ],
        ),
      ),
      for (final action in actions) ...[
        const SizedBox(width: GuardianSpace.sm),
        action,
      ],
    ],
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: context.text.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      // With large text a long action wraps instead of leaving the screen.
      if (trailing case final trailing?)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: trailing,
        ),
    ],
  );
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(GuardianSpace.lg),
    this.accent,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Tints the card when its colour carries a meaning, such as a risk level.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = accent;
    return AnimatedContainer(
      duration: Motion.of(context, Motion.normal),
      curve: Motion.curve,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tint == null
                ? palette.surface
                : Color.alphaBlend(
                    tint.withValues(alpha: 0.1),
                    palette.surface,
                  ),
            palette.surface,
          ],
        ),
        borderRadius: BorderRadius.circular(GuardianRadius.medium),
        border: Border.all(
          color: tint?.withValues(alpha: 0.38) ?? palette.outline,
        ),
      ),
      // Ink effects of list tiles and buttons need a Material above the colour.
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class InteractiveSurfaceCard extends StatefulWidget {
  const InteractiveSurfaceCard({
    super.key,
    required this.child,
    required this.onTap,
    this.padding = const EdgeInsets.all(GuardianSpace.md),
    this.accent,
  });

  final Widget child;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final Color? accent;

  @override
  State<InteractiveSurfaceCard> createState() => _InteractiveSurfaceCardState();
}

class _InteractiveSurfaceCardState extends State<InteractiveSurfaceCard> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = widget.accent ?? palette.blue;
    final radius = BorderRadius.circular(GuardianRadius.medium);
    return PressScale(
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        curve: Motion.curve,
        decoration: BoxDecoration(
          color: _active
              ? Color.alphaBlend(
                  accent.withValues(alpha: 0.09),
                  palette.surface,
                )
              : palette.surface,
          borderRadius: radius,
          border: Border.all(
            color: _active ? accent.withValues(alpha: 0.6) : palette.outline,
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: _active ? 0.16 : 0),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            onHover: (hovered) => setState(() => _active = hovered),
            onFocusChange: (focused) => setState(() => _active = focused),
            borderRadius: radius,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}

class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, required this.color, this.size = 42});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(size * 0.3),
    ),
    child: Icon(icon, size: size * 0.5, color: color),
  );
}

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.tint,
  });

  final IconData icon;
  final String label;
  final int value;
  final Color tint;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: const EdgeInsets.all(GuardianSpace.md),
    child: Row(
      children: [
        IconTile(icon, color: tint),
        const SizedBox(width: GuardianSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedCount(
                value,
                style: context.text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodySmall?.copyWith(
                  color: context.palette.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: Motion.of(context, Motion.normal),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null)
          Icon(icon, color: color, size: 15)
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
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

/// Main action of a screen, with a built-in busy state.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => PressScale(
    enabled: onPressed != null && !busy,
    child: FilledButton.icon(
      onPressed: busy ? null : onPressed,
      icon: busy ? const BusyIndicator() : Icon(icon, size: 20),
      label: Text(label),
    ),
  );
}

class BusyIndicator extends StatelessWidget {
  const BusyIndicator({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CircularProgressIndicator(strokeWidth: 2.2),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      vertical: GuardianSpace.lg,
      horizontal: GuardianSpace.md,
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Reveal(
          scale: 0.96,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconTile(icon, color: context.palette.blue, size: 58),
              const SizedBox(height: GuardianSpace.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: context.text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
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
                const SizedBox(height: GuardianSpace.md),
                action!,
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// An explanation with a colour that matches its importance.
class NoticePanel extends StatelessWidget {
  const NoticePanel({
    super.key,
    required this.icon,
    required this.color,
    required this.message,
    this.title,
    this.action,
  });

  final IconData icon;
  final Color color;
  final String? title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    accent: color,
    padding: const EdgeInsets.all(GuardianSpace.md),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final content = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(width: GuardianSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null)
                    Text(
                      title!,
                      style: context.text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  Text(message, style: context.text.bodyMedium),
                ],
              ),
            ),
          ],
        );
        if (action == null) return content;
        if (constraints.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              content,
              const SizedBox(height: GuardianSpace.xs),
              Padding(padding: const EdgeInsets.only(left: 25), child: action),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: content),
            const SizedBox(width: GuardianSpace.md),
            action!,
          ],
        );
      },
    ),
  );
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({
    super.key,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: NoticePanel(
      icon: Icons.error_outline_rounded,
      color: context.palette.danger,
      message: message,
      action: onRetry == null
          ? null
          : TextButton(onPressed: onRetry, child: Text(retryLabel)),
    ),
  );
}

/// Placeholder rows shown while data is loading.
class LoadingBlocks extends StatefulWidget {
  const LoadingBlocks({
    super.key,
    required this.label,
    this.count = 3,
    this.height = 64,
  });

  final String label;
  final int count;
  final double height;

  @override
  State<LoadingBlocks> createState() => _LoadingBlocksState();
}

class _LoadingBlocksState extends State<LoadingBlocks>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    lowerBound: 0.35,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _controller.value = 0.7;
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
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: FadeTransition(
      opacity: _controller,
      child: Column(
        children: [
          for (var index = 0; index < widget.count; index++)
            Container(
              height: widget.height,
              margin: const EdgeInsets.only(bottom: GuardianSpace.sm),
              decoration: BoxDecoration(
                color: context.palette.surfaceHigh,
                borderRadius: BorderRadius.circular(GuardianRadius.small),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Lays out equal cards in as many columns as fit.
class CardGrid extends StatelessWidget {
  const CardGrid({
    super.key,
    required this.children,
    this.minimumWidth = 230,
    this.maximumColumns = 4,
    this.minimumColumns = 1,
  });

  final List<Widget> children;
  final double minimumWidth;
  final int maximumColumns;
  final int minimumColumns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      final columns = ((constraints.maxWidth + gap) / (minimumWidth + gap))
          .floor()
          .clamp(minimumColumns, maximumColumns);
      final rows = <Widget>[];
      for (var start = 0; start < children.length; start += columns) {
        if (start > 0) rows.add(const SizedBox(height: gap));
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < columns; column++) ...[
                  if (column > 0) const SizedBox(width: gap),
                  Expanded(
                    child: start + column < children.length
                        ? Reveal(
                            order: start + column,
                            child: children[start + column],
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return Column(children: rows);
    },
  );
}

/// Opens a bottom sheet on a phone and a dialog on a wide screen.
Future<T?> showGuardianPanel<T>(
  BuildContext context, {
  required String title,
  required String closeLabel,
  required WidgetBuilder builder,
  double width = 620,
}) {
  Widget panel(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          GuardianSpace.lg,
          GuardianSpace.md,
          GuardianSpace.md,
          GuardianSpace.sm,
        ),
        child: SectionHeading(
          title,
          trailing: IconButton(
            tooltip: closeLabel,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ),
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            GuardianSpace.lg,
            0,
            GuardianSpace.lg,
            GuardianSpace.lg,
          ),
          child: builder(context),
        ),
      ),
    ],
  );

  if (MediaQuery.sizeOf(context).width < 700) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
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
    builder: (context) => Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width,
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: panel(context),
      ),
    ),
  );
}

/// Asks before an action that cannot be undone or may be dangerous.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required Widget content,
  required String confirmLabel,
  required String cancelLabel,
  IconData icon = Icons.warning_amber_rounded,
  bool destructive = true,
}) async {
  final color = destructive ? context.palette.danger : context.palette.warning;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(icon, color: color, size: 34),
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: content,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: TextButton.styleFrom(foregroundColor: color),
          child: Text(confirmLabel),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

void showNotice(
  BuildContext context,
  String message, {
  IconData icon = Icons.info_outline_rounded,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        width: MediaQuery.sizeOf(context).width >= 700 ? 480 : null,
        content: Row(
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 12),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}
