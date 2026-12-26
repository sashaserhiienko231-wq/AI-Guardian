import 'package:flutter/material.dart';

import 'tokens.dart';

/// Common frame of every screen: heading, width limit and scrolling.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.maxWidth = 1360,
    this.fill = false,
    this.toTheEdge = false,
    this.actions = const [],
    this.scope,
    this.controller,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final double maxWidth;

  /// Gives the child the remaining height instead of scrolling the page.
  final bool fill;

  /// With [fill]: the child scrolls by itself, down to the edge of the window.
  final bool toTheEdge;
  final List<Widget> actions;

  /// Chooses which data the page shows. A phone gives it a line of its own.
  final Widget? scope;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 600;
      final side = compact ? GuardianSpace.lg : GuardianSpace.xxl;
      final padding = EdgeInsets.fromLTRB(
        side,
        compact ? GuardianSpace.md : 22,
        side,
        fill && toTheEdge
            ? 0
            : compact
            ? GuardianSpace.lg
            : GuardianSpace.xxl,
      );
      // A phone on its side, or with an open keyboard, has little height.
      final low = fill && constraints.maxHeight < 360;
      final heading = PageHeading(
        title: title,
        subtitle: low ? '' : subtitle,
        actions: actions,
        scope: scope,
      );
      final gap = SizedBox(
        height: compact || fill ? GuardianSpace.lg : GuardianSpace.xl,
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
                if (constraints.maxHeight >= 200) ...[
                  heading,
                  gap,
                  const Divider(),
                ],
                Expanded(child: child),
              ],
            ),
          ),
        );
      }
      return SingleChildScrollView(
        controller: controller,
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
    this.scope,
  });

  final String title;
  final String subtitle;
  final List<Widget> actions;
  final Widget? scope;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < 600;
      final name = Semantics(
        header: true,
        child: Text(
          title,
          style: narrow
              ? context.text.headlineSmall
              : context.text.headlineMedium,
        ),
      );
      final about = Text(
        subtitle,
        style: context.text.bodyMedium?.copyWith(color: context.palette.muted),
      );
      const gap = SizedBox(height: 3);
      Widget beside(Widget text, List<Widget> buttons) => buttons.isEmpty
          ? SizedBox(width: double.infinity, child: text)
          : Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: GuardianSpace.lg),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.6,
                  ),
                  child: Wrap(
                    spacing: GuardianSpace.sm,
                    runSpacing: GuardianSpace.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.end,
                    children: buttons,
                  ),
                ),
              ],
            );
      if (!narrow) {
        return beside(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              name,
              if (subtitle.isNotEmpty) ...[gap, about],
            ],
          ),
          [?scope, ...actions],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          beside(name, actions),
          if (subtitle.isNotEmpty) ...[gap, about],
          if (scope case final scope?) ...[
            const SizedBox(height: GuardianSpace.md),
            scope,
          ],
        ],
      );
    },
  );
}
