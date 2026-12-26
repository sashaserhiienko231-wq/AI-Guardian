import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';
import 'tokens.dart';

/// One page in the sidebar.
class NavigationItem extends StatefulWidget {
  const NavigationItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.wide = true,
    this.badge = 0,
    this.badgeLabel,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Without room for the text the label becomes a tooltip.
  final bool wide;

  /// How many things on this page wait for the person.
  final int badge;
  final String? badgeLabel;

  @override
  State<NavigationItem> createState() => _NavigationItemState();
}

class _NavigationItemState extends State<NavigationItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final selected = widget.selected;
    final duration = Motion.of(context, Motion.fast);
    final radius = BorderRadius.circular(GuardianRadius.medium);
    final color = selected || _hovered ? palette.text : palette.muted;
    final badge = widget.badge == 0 ? null : widget.badge;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Tooltip(
        message: widget.wide ? '' : widget.label,
        waitDuration: const Duration(milliseconds: 200),
        child: Semantics(
          button: true,
          selected: selected,
          label: widget.label,
          value: badge == null ? null : widget.badgeLabel,
          excludeSemantics: true,
          onTap: widget.onTap,
          child: InkWell(
            onTap: widget.onTap,
            onHover: (hovered) => setState(() => _hovered = hovered),
            borderRadius: radius,
            child: AnimatedContainer(
              duration: duration,
              height: GuardianTheme.controlHeight,
              decoration: BoxDecoration(
                // Lighter than the panel in both themes.
                color:
                    (Theme.of(context).brightness == Brightness.dark
                            ? palette.raised
                            : palette.surface)
                        .withValues(
                          alpha: selected
                              ? 1
                              : _hovered
                              ? 0.55
                              : 0,
                        ),
                borderRadius: radius,
              ),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  AnimatedContainer(
                    duration: Motion.of(context, Motion.normal),
                    curve: Motion.curve,
                    width: 3,
                    height: selected ? 18 : 0,
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(3),
                      ),
                    ),
                  ),
                  Padding(
                    // Without the text the icon is in the middle of the panel.
                    padding: widget.wide
                        ? const EdgeInsets.symmetric(horizontal: 13)
                        : const EdgeInsets.only(left: 12.5),
                    child: Row(
                      children: [
                        Icon(
                          widget.icon,
                          size: 18,
                          color: selected ? palette.accent : color,
                        ),
                        if (widget.wide) ...[
                          const SizedBox(width: 12),
                          Expanded(
                            child: AnimatedDefaultTextStyle(
                              duration: duration,
                              style: context.text.labelLarge!.copyWith(
                                color: color,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                              child: Text(
                                widget.label,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          if (badge != null) CountBadge(badge),
                        ],
                      ],
                    ),
                  ),
                  if (badge != null && !widget.wide)
                    Positioned(
                      left: 26,
                      top: 7,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: palette.danger,
                          shape: BoxShape.circle,
                          border: Border.all(color: palette.canvas, width: 1.5),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small number on the colour of a warning.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key, this.tone = Tone.danger});

  final int count;
  final Tone tone;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 18),
    height: 18,
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 5),
    decoration: BoxDecoration(
      color: tone.of(context).withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Text(
      count > 99 ? '99+' : '$count',
      style: context.text.labelSmall?.digits.copyWith(
        color: tone.of(context),
        fontSize: 11,
        height: 1,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
