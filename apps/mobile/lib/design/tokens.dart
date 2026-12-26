import 'package:flutter/material.dart';

/// Colours with a fixed meaning. Blue leads and marks what can be used, teal
/// is confirmed, blue-grey is unknown, amber is a warning and red is a threat.
///
/// The two themes are chosen separately: the dark one builds depth from
/// lighter surfaces, the light one from white surfaces with soft shadows.
@immutable
class GuardianPalette extends ThemeExtension<GuardianPalette> {
  const GuardianPalette({
    required this.canvas,
    required this.background,
    required this.surface,
    required this.raised,
    required this.overlay,
    required this.outline,
    required this.outlineStrong,
    required this.text,
    required this.muted,
    required this.faint,
    required this.primary,
    required this.accent,
    required this.success,
    required this.neutral,
    required this.warning,
    required this.danger,
    required this.shadow,
  });

  static const dark = GuardianPalette(
    canvas: Color(0xFF070B15),
    background: Color(0xFF0A0F1B),
    surface: Color(0xFF101727),
    raised: Color(0xFF182136),
    overlay: Color(0xFF141C2F),
    outline: Color(0xFF1F2A42),
    outlineStrong: Color(0xFF3A4A69),
    text: Color(0xFFEAF0FA),
    muted: Color(0xFFA6B3CB),
    faint: Color(0xFF8493B0),
    primary: Color(0xFF2E6BEA),
    accent: Color(0xFF82AEFF),
    success: Color(0xFF36D1BD),
    neutral: Color(0xFF97A8C8),
    warning: Color(0xFFF0B550),
    danger: Color(0xFFF47C86),
    shadow: Color(0x66000000),
  );

  static const light = GuardianPalette(
    canvas: Color(0xFFECF0F7),
    background: Color(0xFFF6F8FC),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFEFF3F9),
    overlay: Color(0xFFFFFFFF),
    outline: Color(0xFFDFE6F0),
    outlineStrong: Color(0xFFA9B7CC),
    text: Color(0xFF0F1828),
    muted: Color(0xFF465369),
    faint: Color(0xFF5F6D85),
    primary: Color(0xFF1F5EDC),
    accent: Color(0xFF1B56CB),
    success: Color(0xFF066B61),
    neutral: Color(0xFF51607B),
    warning: Color(0xFF8A5000),
    danger: Color(0xFFB3253A),
    shadow: Color(0x1F1B2B49),
  );

  /// Behind the navigation.
  final Color canvas;
  final Color background;

  /// Cards.
  final Color surface;

  /// Fields, selected and hovered items.
  final Color raised;

  /// Menus and dialogs.
  final Color overlay;
  final Color outline;

  /// The edge of a control.
  final Color outlineStrong;
  final Color text;
  final Color muted;

  /// Captions; still readable on every surface.
  final Color faint;

  /// Fill of the main buttons; readable with white text.
  final Color primary;

  /// The same blue for texts, icons and lines.
  final Color accent;
  final Color success;
  final Color neutral;
  final Color warning;
  final Color danger;
  final Color shadow;

  List<Color> get _all => [
    canvas, background, surface, raised, overlay, outline, outlineStrong, //
    text, muted, faint, primary, accent, success, neutral, warning, danger,
    shadow,
  ];

  @override
  GuardianPalette copyWith() => this;

  @override
  GuardianPalette lerp(GuardianPalette? other, double t) {
    if (other == null) return this;
    final (from, to) = (_all, other._all);
    Color mix(int index) => Color.lerp(from[index], to[index], t)!;
    return GuardianPalette(
      canvas: mix(0),
      background: mix(1),
      surface: mix(2),
      raised: mix(3),
      overlay: mix(4),
      outline: mix(5),
      outlineStrong: mix(6),
      text: mix(7),
      muted: mix(8),
      faint: mix(9),
      primary: mix(10),
      accent: mix(11),
      success: mix(12),
      neutral: mix(13),
      warning: mix(14),
      danger: mix(15),
      shadow: mix(16),
    );
  }
}

/// What a colour says. A component never gets a bare colour for its state.
enum Tone {
  accent,
  success,
  neutral,
  warning,
  danger;

  Color of(BuildContext context) {
    final palette = context.palette;
    return switch (this) {
      accent => palette.accent,
      success => palette.success,
      neutral => palette.neutral,
      warning => palette.warning,
      danger => palette.danger,
    };
  }
}

extension GuardianContext on BuildContext {
  GuardianPalette get palette =>
      Theme.of(this).extension<GuardianPalette>() ?? GuardianPalette.dark;
  TextTheme get text => Theme.of(this).textTheme;
}

/// Distances, all multiples of four.
abstract final class GuardianSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 28.0;
}

abstract final class GuardianRadius {
  static const small = 6.0;
  static const medium = 9.0;
  static const large = 14.0;
}

/// The width of the window at which a layout changes.
abstract final class GuardianBreak {
  /// Below it the navigation is a bar at the bottom.
  static const phone = 820.0;

  /// From here on the sidebar has room for its texts.
  static const sidebar = 1100.0;
}

abstract final class GuardianFonts {
  static const text = 'Inter';

  /// The same letters drawn for large sizes.
  static const display = 'Inter Display';

  /// Addresses, paths, codes and everything else that is compared by eye.
  static const mono = 'JetBrains Mono';
}

extension GuardianText on TextStyle {
  /// Equal width for every character, without joined letters.
  TextStyle get mono => copyWith(fontFamily: GuardianFonts.mono);

  /// Digits that do not move while a number changes.
  TextStyle get digits =>
      copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}
