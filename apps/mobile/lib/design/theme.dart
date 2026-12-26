import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// The Material theme of the application, built from [GuardianPalette].
abstract final class GuardianTheme {
  static ThemeData get dark => _of(Brightness.dark, GuardianPalette.dark);
  static ThemeData get light => _of(Brightness.light, GuardianPalette.light);

  /// An equal but new theme would rebuild every widget of the application.
  static final _built = <(Brightness, TargetPlatform), ThemeData>{};
  static ThemeData _of(Brightness brightness, GuardianPalette palette) =>
      _built[(brightness, defaultTargetPlatform)] ??= _build(
        brightness,
        palette,
      );

  /// A finger needs larger controls than a mouse pointer.
  static bool get touch => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };

  /// Height of buttons and fields in one row.
  static double get controlHeight => touch ? 48 : 38;

  /// The same for the one field a page is about, and its button.
  static double get largeControlHeight => touch ? 55 : 49;

  static TextTheme _text(GuardianPalette palette) {
    TextStyle style(
      double size,
      double line,
      FontWeight weight, {
      double spacing = 0,
      Color? color,
      String family = GuardianFonts.text,
    }) => TextStyle(
      fontFamily: family,
      fontSize: size,
      height: line / size,
      fontWeight: weight,
      letterSpacing: spacing,
      color: color ?? palette.text,
      leadingDistribution: TextLeadingDistribution.even,
    );
    TextStyle display(double size, double line, double spacing) => style(
      size,
      line,
      FontWeight.w600,
      spacing: spacing,
      family: GuardianFonts.display,
    );
    return TextTheme(
      displayLarge: display(44, 50, -1),
      displayMedium: display(36, 42, -0.8),
      displaySmall: display(30, 36, -0.6),
      headlineLarge: display(27, 34, -0.5),
      headlineMedium: display(24, 30, -0.4),
      headlineSmall: display(21, 28, -0.3),
      titleLarge: display(18, 25, -0.2),
      titleMedium: style(15, 22, FontWeight.w600, spacing: -0.1),
      titleSmall: style(14, 20, FontWeight.w600),
      bodyLarge: style(15.5, 25, FontWeight.w400),
      bodyMedium: style(14, 21, FontWeight.w400),
      bodySmall: style(13, 19, FontWeight.w400, color: palette.muted),
      labelLarge: style(14, 20, FontWeight.w600),
      labelMedium: style(12.5, 17, FontWeight.w500, color: palette.muted),
      labelSmall: style(12, 16, FontWeight.w500, color: palette.faint),
    );
  }

  static ThemeData _build(Brightness brightness, GuardianPalette palette) {
    final dark = brightness == Brightness.dark;
    final text = _text(palette);
    final scheme =
        ColorScheme.fromSeed(
          seedColor: palette.primary,
          brightness: brightness,
        ).copyWith(
          primary: palette.primary,
          onPrimary: Colors.white,
          primaryContainer: palette.raised,
          onPrimaryContainer: palette.text,
          secondary: palette.accent,
          tertiary: palette.success,
          surface: palette.surface,
          onSurface: palette.text,
          onSurfaceVariant: palette.muted,
          surfaceContainerLowest: palette.surface,
          surfaceContainerLow: palette.surface,
          surfaceContainer: palette.surface,
          surfaceContainerHigh: palette.overlay,
          surfaceContainerHighest: palette.raised,
          outline: palette.outlineStrong,
          outlineVariant: palette.outline,
          error: palette.danger,
          shadow: palette.shadow,
        );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: GuardianFonts.text,
      splashFactory: NoSplash.splashFactory,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(GuardianRadius.medium),
    );
    final height = controlHeight;
    final tapTarget = touch
        ? MaterialTapTargetSize.padded
        : MaterialTapTargetSize.shrinkWrap;
    WidgetStateProperty<Color?> overlay(Color color) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed)
              ? color.withValues(alpha: 0.14)
              : states.contains(WidgetState.hovered)
              ? color.withValues(alpha: 0.07)
              : Colors.transparent,
        );
    // The place of the keyboard is always visible.
    WidgetStateProperty<BorderSide?> side([Color? resting]) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? BorderSide(
                  color: palette.accent,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignOutside,
                )
              : resting == null
              ? BorderSide.none
              : BorderSide(
                  color: states.contains(WidgetState.disabled)
                      ? palette.outline
                      : resting,
                ),
        );
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(GuardianRadius.medium),
          borderSide: BorderSide(color: color, width: width),
        );
    // The system bars of the phone. Flutter would take the transparent app bar
    // for a black one, and gives a light theme white navigation buttons.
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
    final floating = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(GuardianRadius.large),
      side: BorderSide(color: palette.outline),
    );
    final note = dark ? const Color(0xFF24314D) : palette.text;

    return base.copyWith(
      extensions: [palette],
      textTheme: text,
      primaryTextTheme: text,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.overlay,
      dividerColor: palette.outline,
      dividerTheme: DividerThemeData(
        color: palette.outline,
        space: 1,
        thickness: 1,
      ),
      iconTheme: IconThemeData(color: palette.muted, size: 18),
      hoverColor: palette.text.withValues(alpha: 0.05),
      focusColor: palette.accent.withValues(alpha: 0.16),
      highlightColor: palette.text.withValues(alpha: 0.06),
      splashColor: Colors.transparent,
      materialTapTargetSize: tapTarget,
      visualDensity: VisualDensity.standard,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: palette.accent,
        selectionColor: palette.accent.withValues(alpha: 0.3),
        selectionHandleColor: palette.accent,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(3),
        crossAxisMargin: 3,
        mainAxisMargin: 3,
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => palette.outlineStrong.withValues(
            alpha: states.contains(WidgetState.hovered) ? 1 : 0.6,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        isDense: true,
        fillColor: dark ? palette.background : palette.surface,
        hoverColor: Colors.transparent,
        // One line of text makes a field as high as the buttons beside it.
        contentPadding: EdgeInsets.symmetric(
          horizontal: GuardianSpace.md,
          vertical: (height - 21) / 2,
        ),
        hintStyle: text.bodyMedium!.copyWith(color: palette.faint),
        labelStyle: text.bodyMedium!.copyWith(color: palette.muted),
        helperStyle: text.bodySmall,
        errorStyle: text.bodySmall!.copyWith(color: palette.danger),
        prefixIconColor: palette.faint,
        suffixIconColor: palette.muted,
        prefixIconConstraints: BoxConstraints(minWidth: 40, minHeight: height),
        suffixIconConstraints: BoxConstraints(minWidth: 40, minHeight: height),
        errorMaxLines: 6,
        helperMaxLines: 6,
        border: border(palette.outlineStrong),
        enabledBorder: border(palette.outlineStrong),
        disabledBorder: border(palette.outline),
        focusedBorder: border(palette.accent, 1.6),
        errorBorder: border(palette.danger),
        focusedErrorBorder: border(palette.danger, 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(height, height)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: GuardianSpace.lg, vertical: 6),
          ),
          shape: WidgetStatePropertyAll(shape),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          iconSize: const WidgetStatePropertyAll(17),
          elevation: const WidgetStatePropertyAll(0),
          tapTargetSize: tapTarget,
          visualDensity: VisualDensity.standard,
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? palette.raised
                : palette.primary,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? palette.faint
                : Colors.white,
          ),
          overlayColor: overlay(Colors.white),
          side: side(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(height, height)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          ),
          shape: WidgetStatePropertyAll(shape),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          iconSize: const WidgetStatePropertyAll(17),
          tapTargetSize: tapTarget,
          visualDensity: VisualDensity.standard,
          backgroundColor: WidgetStatePropertyAll(
            dark ? palette.raised : palette.surface,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? palette.faint
                : palette.text,
          ),
          iconColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? palette.faint
                : palette.muted,
          ),
          overlayColor: overlay(palette.text),
          side: side(palette.outlineStrong),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(height, height)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: GuardianSpace.md, vertical: 6),
          ),
          shape: WidgetStatePropertyAll(shape),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          iconSize: const WidgetStatePropertyAll(17),
          tapTargetSize: tapTarget,
          visualDensity: VisualDensity.standard,
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? palette.faint
                : palette.accent,
          ),
          overlayColor: overlay(palette.accent),
          side: side(),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size.square(touch ? 48 : 36)),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
          iconSize: WidgetStatePropertyAll(touch ? 20 : 18),
          shape: WidgetStatePropertyAll(shape),
          tapTargetSize: tapTarget,
          visualDensity: VisualDensity.standard,
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? palette.faint.withValues(alpha: 0.6)
                : states.contains(WidgetState.selected)
                ? palette.accent
                : palette.muted,
          ),
          overlayColor: overlay(palette.text),
          side: side(),
        ),
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? palette.faint
              : states.contains(WidgetState.selected)
              ? Colors.white
              : palette.muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? palette.primary
              : palette.raised,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? palette.accent
              : states.contains(WidgetState.selected)
              ? palette.primary
              : palette.outlineStrong,
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: palette.primary,
        inactiveTrackColor: palette.raised,
        thumbColor: dark ? Colors.white : palette.primary,
        overlayColor: palette.accent.withValues(alpha: 0.16),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        showValueIndicator: ShowValueIndicator.never,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.accent,
        linearTrackColor: palette.raised,
        circularTrackColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.overlay,
        surfaceTintColor: Colors.transparent,
        shadowColor: palette.shadow,
        barrierColor: Color(dark ? 0xB3040710 : 0x660F1828),
        elevation: 24,
        shape: floating,
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium!.copyWith(color: palette.muted),
        actionsPadding: const EdgeInsets.fromLTRB(
          GuardianSpace.xl,
          GuardianSpace.sm,
          GuardianSpace.xl,
          GuardianSpace.xl,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.overlay,
        modalBarrierColor: Color(dark ? 0xB3040710 : 0x660F1828),
        surfaceTintColor: Colors.transparent,
        dragHandleColor: palette.outlineStrong,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.overlay,
        surfaceTintColor: Colors.transparent,
        shadowColor: palette.shadow,
        elevation: 12,
        shape: floating,
        textStyle: text.bodyMedium,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(palette.overlay),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: WidgetStatePropertyAll(palette.shadow),
          elevation: const WidgetStatePropertyAll(16),
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          shape: WidgetStatePropertyAll(floating),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 64,
        indicatorColor: palette.accent.withValues(alpha: 0.16),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GuardianRadius.medium),
        ),
        overlayColor: overlay(palette.text),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 21,
            color: states.contains(WidgetState.selected)
                ? palette.accent
                : palette.muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => text.labelSmall!.copyWith(
            color: states.contains(WidgetState.selected)
                ? palette.text
                : palette.muted,
          ),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.background,
        foregroundColor: palette.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleMedium,
        iconTheme: IconThemeData(color: palette.muted, size: 21),
        systemOverlayStyle: systemBars,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: palette.muted,
        titleTextStyle: text.titleSmall,
        subtitleTextStyle: text.bodySmall,
        shape: shape,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: GuardianSpace.md,
          vertical: GuardianSpace.xs,
        ),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: palette.muted,
        collapsedIconColor: palette.muted,
        textColor: palette.text,
        collapsedTextColor: palette.text,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        preferBelow: true,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: note,
          borderRadius: BorderRadius.circular(GuardianRadius.small),
        ),
        textStyle: text.labelMedium!.copyWith(color: Colors.white),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: note,
        contentTextStyle: text.bodyMedium!.copyWith(color: Colors.white),
        shape: shape,
        elevation: 8,
      ),
    );
  }
}
