import 'dart:math';

import 'package:flutter/material.dart';

import 'icons.dart';
import 'motion.dart';
import 'theme.dart';
import 'tokens.dart';

/// The one card of the application. With [onTap] it reacts to the pointer and
/// the keyboard; with [tone] its edge carries a meaning.
class SecurityCard extends StatefulWidget {
  const SecurityCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(GuardianSpace.xl),
    this.tone,
    this.onTap,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Tone? tone;
  final VoidCallback? onTap;

  /// Replaces the surface, for example inside of another card.
  final Color? color;

  @override
  State<SecurityCard> createState() => _SecurityCardState();
}

class _SecurityCardState extends State<SecurityCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = widget.tone?.of(context);
    final radius = BorderRadius.circular(GuardianRadius.large);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = widget.color ?? palette.surface;
    final active = _hovered || _focused;
    final card = AnimatedContainer(
      duration: Motion.of(context, Motion.fast),
      curve: Motion.curve,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: switch (tint) {
          final tint? => Color.alphaBlend(
            tint.withValues(alpha: active ? 0.1 : 0.06),
            surface,
          ),
          _ when active && dark => palette.overlay,
          _ => surface,
        },
        borderRadius: radius,
        border: Border.all(
          color: _focused
              ? palette.accent
              : tint?.withValues(alpha: active ? 0.55 : 0.34) ??
                    (active ? palette.outlineStrong : palette.outline),
          width: _focused ? 1.6 : 1,
        ),
        boxShadow: dark || widget.color != null
            ? null
            : [
                BoxShadow(
                  color: palette.shadow.withValues(alpha: active ? 0.1 : 0.05),
                  blurRadius: active ? 18 : 10,
                  offset: Offset(0, active ? 6 : 2),
                ),
              ],
      ),
      // Ink effects of list tiles and buttons need a Material above the colour.
      child: Material(
        type: MaterialType.transparency,
        child: widget.onTap == null
            ? Padding(padding: widget.padding, child: widget.child)
            : InkWell(
                onTap: widget.onTap,
                onHover: (hovered) => setState(() => _hovered = hovered),
                onFocusChange: (focused) => setState(
                  () => _focused =
                      focused &&
                      FocusManager.instance.highlightMode ==
                          FocusHighlightMode.traditional,
                ),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                borderRadius: radius,
                child: Padding(padding: widget.padding, child: widget.child),
              ),
      ),
    );
    return widget.onTap == null ? card : PressScale(child: card);
  }
}

/// A quiet box inside of a card.
class InsetPanel extends StatelessWidget {
  const InsetPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(GuardianSpace.md),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(GuardianRadius.medium),
        border: Border.all(color: palette.outline),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// An icon on a square of its own colour.
class IconTile extends StatelessWidget {
  const IconTile(
    this.icon, {
    super.key,
    this.tone = Tone.accent,
    this.size = 34,
  });

  final IconData icon;
  final Tone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = tone.of(context);
    return AnimatedContainer(
      duration: Motion.of(context, Motion.normal),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(
          size < 30 ? GuardianRadius.small : GuardianRadius.medium,
        ),
      ),
      child: Icon(icon, size: size * 0.52, color: color),
    );
  }
}

/// The title of a card or of a part of a page.
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.icon,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: trailing == null
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.center,
    children: [
      if (icon != null) ...[
        // As high as the first line of the title.
        Padding(
          padding: EdgeInsets.only(top: trailing == null ? 2 : 0),
          child: Icon(icon, size: 18, color: context.palette.faint),
        ),
        const SizedBox(width: 10),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: context.text.titleMedium),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(subtitle!, style: context.text.bodySmall),
              ),
          ],
        ),
      ),
      // With large text a long action wraps instead of leaving the screen.
      if (trailing case final trailing?) ...[
        const SizedBox(width: GuardianSpace.sm),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width < 480 ? 190 : 460,
          ),
          child: trailing,
        ),
      ],
    ],
  );
}

/// One figure with its name. Several of them share a [CellGrid].
class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.text,
    this.tone = Tone.accent,
    this.onTap,
    this.format,
  }) : assert((value == null) != (text == null), 'A number or a text');

  final IconData icon;
  final String label;
  final int? value;

  /// Instead of a number, for example a time.
  final String? text;
  final Tone tone;
  final VoidCallback? onTap;
  final String Function(int value)? format;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: GuardianSpace.xl,
        vertical: GuardianSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 16, color: tone.of(context)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: GuardianSpace.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: switch (value) {
              final value? => AnimatedCount(
                value,
                format: format,
                style: context.text.headlineLarge,
              ),
              // As high as a number, so that both stand on one line.
              null => SizedBox(
                height: MediaQuery.textScalerOf(context).scale(34),
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  child: Text(text!, style: context.text.titleMedium?.digits),
                ),
              ),
            },
          ),
        ],
      ),
    );
    return onTap == null
        ? content
        : Semantics(
            button: true,
            child: InkWell(onTap: onTap, child: content),
          );
  }
}

/// Cells of one card with hairlines between them instead of more cards.
class CellGrid extends StatelessWidget {
  const CellGrid({
    super.key,
    required this.children,
    required this.minimumWidth,
    this.maximumColumns = 5,
    this.minimumColumns = 1,
  });

  final List<Widget> children;
  final double minimumWidth;
  final int maximumColumns;
  final int minimumColumns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      var columns = min(
        children.length,
        (constraints.maxWidth / minimumWidth).floor().clamp(
          minimumColumns,
          maximumColumns,
        ),
      );
      // A single cell in the last row looks forgotten.
      if (columns > 2 && children.length % columns == 1) columns--;
      final line = BorderSide(color: context.palette.outline);
      return Column(
        children: [
          for (var start = 0; start < children.length; start += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var column = 0; column < columns; column++)
                    // The last cell takes the room of the missing ones.
                    if (start + column < children.length)
                      Expanded(
                        flex: start + column == children.length - 1
                            ? columns - column
                            : 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              left: column > 0 ? line : BorderSide.none,
                              top: start > 0 ? line : BorderSide.none,
                            ),
                          ),
                          child: children[start + column],
                        ),
                      ),
                ],
              ),
            ),
        ],
      );
    },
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
    this.gap = GuardianSpace.md,
  });

  final List<Widget> children;
  final double minimumWidth;
  final int maximumColumns;
  final int minimumColumns;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = ((constraints.maxWidth + gap) / (minimumWidth + gap))
          .floor()
          .clamp(minimumColumns, maximumColumns);
      final rows = <Widget>[];
      for (var start = 0; start < children.length; start += columns) {
        if (start > 0) rows.add(SizedBox(height: gap));
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < columns; column++) ...[
                  if (column > 0) SizedBox(width: gap),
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

/// Two columns on a wide page, one below the other on a narrow one.
class SplitLayout extends StatelessWidget {
  const SplitLayout({
    super.key,
    required this.primary,
    required this.secondary,
    this.breakpoint = 900,
    this.primaryFlex = 3,
    this.secondaryFlex = 2,
  });

  final Widget primary;
  final Widget secondary;
  final double breakpoint;
  final int primaryFlex;
  final int secondaryFlex;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth >= breakpoint
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: primaryFlex, child: primary),
              const SizedBox(width: GuardianSpace.lg),
              Expanded(flex: secondaryFlex, child: secondary),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              primary,
              const SizedBox(height: GuardianSpace.lg),
              secondary,
            ],
          ),
  );
}

/// A part that opens on demand, such as details of a result.
class Disclosure extends StatefulWidget {
  const Disclosure({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.initiallyOpen = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// Instead of [icon].
  final Widget? leading;

  /// Stays visible while the part is closed.
  final Widget? trailing;
  final Widget child;
  final bool initiallyOpen;

  @override
  State<Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<Disclosure> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            borderRadius: BorderRadius.circular(GuardianRadius.small),
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: GuardianTheme.controlHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: GuardianSpace.sm),
                child: Row(
                  children: [
                    if (widget.leading case final leading?) ...[
                      leading,
                      const SizedBox(width: GuardianSpace.md),
                    ] else if (widget.icon != null) ...[
                      Icon(widget.icon, size: 17, color: palette.muted),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            maxLines: _open ? null : 2,
                            overflow: _open ? null : TextOverflow.ellipsis,
                            style: context.text.titleSmall,
                          ),
                          if (widget.subtitle != null)
                            Text(
                              widget.subtitle!,
                              style: context.text.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    if (widget.trailing case final trailing?) ...[
                      const SizedBox(width: GuardianSpace.md),
                      trailing,
                    ],
                    const SizedBox(width: GuardianSpace.sm),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: Motion.of(context, Motion.normal),
                      child: Icon(
                        AppIcons.chevronDown,
                        size: 17,
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: Motion.of(context, Motion.normal),
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: _open
              ? Padding(
                  padding: const EdgeInsets.only(top: GuardianSpace.sm),
                  child: widget.child,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// A name and its value on one line, for facts and technical data.
class FactRow extends StatelessWidget {
  const FactRow({
    super.key,
    required this.label,
    required this.value,
    this.mono = false,
    this.tone,
  });

  final String label;
  final String value;
  final bool mono;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodySmall!.copyWith(
      color: tone?.of(context) ?? context.palette.text,
      fontWeight: FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            flex: 2,
            fit: FlexFit.tight,
            child: Text(label, style: context.text.bodySmall),
          ),
          const SizedBox(width: GuardianSpace.md),
          Flexible(
            flex: 3,
            fit: FlexFit.tight,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: mono ? style.mono : style.digits,
            ),
          ),
        ],
      ),
    );
  }
}
