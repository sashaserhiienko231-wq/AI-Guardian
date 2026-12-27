import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'design_system.dart';
import 'destinations.dart';
import 'mail.dart';
import 'notifications.dart';
import 'providers.dart';
import 'strings.dart';
import 'top_bar.dart';

/// Navigation around every screen: a bottom bar on a phone, a sidebar on a
/// wide window.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});

  static const home = '/dashboard';
  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
    LogicalKeyboardKey.digit0,
  ];

  /// Ctrl, or Command on a Mac, with a digit opens a page.
  static SingleActivator? shortcut(int index) => index < _digits.length
      ? SingleActivator(
          _digits[index],
          control: defaultTargetPlatform != TargetPlatform.macOS,
          meta: defaultTargetPlatform == TargetPlatform.macOS,
        )
      : null;

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = MediaQuery.sizeOf(context).width < GuardianBreak.phone;
    return PopScope(
      canPop: location == home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(home);
      },
      child: NotificationListener<NavigationNotification>(
        onNotification: (notification) => _claimBack(context, notification),
        child: CallbackShortcuts(
          bindings: {
            for (final (index, item) in destinations.indexed)
              ?shortcut(index): () => context.go(item.path),
          },
          child: Focus(
            autofocus: true,
            skipTraversal: true,
            child: phone
                ? _PhoneFrame(location: location, child: child)
                : _WideFrame(location: location, child: child),
          ),
        ),
      ),
    );
  }

  /// The pages live in a navigator of their own, which has nothing to go back
  /// to and tells Android so. Android would then close the application instead
  /// of asking the [PopScope] above.
  bool _claimBack(BuildContext context, NavigationNotification notification) {
    if (notification.canHandlePop || location == home) return false;
    const NavigationNotification(canHandlePop: true).dispatch(context);
    return true;
  }
}

class _WideFrame extends StatelessWidget {
  const _WideFrame({required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final canCollapse = size.width >= GuardianBreak.sidebar;
    return Scaffold(
      body: Row(
        children: [
          _Sidebar(location: location, canExpand: canCollapse),
          Expanded(
            child: SafeArea(
              left: false,
              child: Column(
                children: [
                  // A phone on its side has no height to spare.
                  if (size.height >= 480) TopBar(canCollapse: canCollapse),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhoneFrame extends ConsumerWidget {
  const _PhoneFrame({required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final palette = context.palette;
    final primary = [
      for (final item in destinations)
        if (item.shortLabel != null) item,
    ];
    final selected = primary.indexWhere((item) => item.path == location);
    final dangerous = ref.watch(mailProvider).status?.threats ?? 0;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 56,
        titleSpacing: 0,
        automaticallyImplyLeading: false,
        leading: selected < 0
            ? AppIconButton(
                icon: AppIcons.arrowLeft,
                tooltip: strings.back,
                onPressed: () => context.go(AppShell.home),
              )
            : const Center(child: BrandMark(size: 28)),
        title: Text(strings.appName),
        actions: const [
          ServerStatusChip(iconOnly: true),
          NotificationButton(),
          SizedBox(width: GuardianSpace.xs),
        ],
        shape: Border(bottom: BorderSide(color: palette.outline)),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: _SwipeBack(
          onBack:
              selected < 0 &&
                  !kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.iOS
              ? () => context.go(AppShell.home)
              : null,
          child: child,
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: palette.outline)),
        ),
        child: MediaQuery.withClampedTextScaling(
          // Large text grows as long as every label fits into one line.
          maxScaleFactor: MediaQuery.widthOf(context) / 340,
          child: NavigationBar(
            selectedIndex: selected < 0 ? primary.length : selected,
            animationDuration: Motion.of(context, Motion.normal),
            onDestinationSelected: (index) => index < primary.length
                ? context.go(primary[index].path)
                : _openMore(context, strings),
            destinations: [
              for (final item in primary)
                NavigationDestination(
                  icon: Icon(item.icon),
                  label: item.shortLabel!(strings),
                ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: dangerous > 0,
                  backgroundColor: palette.danger,
                  smallSize: 8,
                  child: const Icon(AppIcons.layoutGrid),
                ),
                label: strings.more,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMore(BuildContext context, AppStrings strings) async {
    final path = await showGuardianPanel<String>(
      context,
      title: strings.more,
      closeLabel: strings.close,
      builder: (context) => Column(
        children: [
          for (final item in destinations)
            if (item.shortLabel == null)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: GuardianSpace.xs,
                ),
                leading: IconTile(
                  item.icon,
                  tone: item.path == location ? Tone.accent : Tone.neutral,
                  size: 38,
                ),
                title: Text(item.label(strings)),
                trailing: Icon(
                  AppIcons.chevronRight,
                  size: 17,
                  color: context.palette.faint,
                ),
                selected: item.path == location,
                selectedColor: context.palette.text,
                onTap: () => Navigator.of(context).pop(item.path),
              ),
        ],
      ),
    );
    if (path != null && context.mounted) context.go(path);
  }
}

/// An iPhone has no button for going back; people swipe from the left edge instead.
class _SwipeBack extends StatelessWidget {
  const _SwipeBack({required this.onBack, required this.child});

  /// Null on a page with nothing to go back to.
  final VoidCallback? onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (onBack case final back?)
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 20,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            excludeFromSemantics: true,
            onHorizontalDragEnd: (drag) {
              if (drag.localPosition.dx > 100 || drag.primaryVelocity! > 400) {
                back();
              }
            },
          ),
        ),
    ],
  );
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.location, required this.canExpand});

  static const _expandedWidth = 236.0;
  static const _collapsedWidth = 64.0;

  final String location;
  final bool canExpand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final palette = context.palette;
    final expanded = canExpand && ref.watch(sidebarExpandedProvider);
    final dangerous = ref.watch(mailProvider).status?.threats ?? 0;
    return AnimatedContainer(
      duration: Motion.of(context, Motion.normal),
      curve: Motion.curve,
      width: expanded ? _expandedWidth : _collapsedWidth,
      decoration: BoxDecoration(
        color: palette.canvas,
        border: Border(right: BorderSide(color: palette.outline)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          right: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Texts appear only when the moving panel has room for them.
              final wide = constraints.maxWidth > 200;
              final low = constraints.maxHeight < 480;
              return Column(
                children: [
                  if (!low)
                    SizedBox(
                      height: TopBar.height,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: wide ? GuardianSpace.lg : 0,
                        ),
                        child: Row(
                          mainAxisAlignment: wide
                              ? MainAxisAlignment.start
                              : MainAxisAlignment.center,
                          children: [
                            const BrandMark(size: 28),
                            if (wide) ...[
                              const SizedBox(width: 11),
                              Expanded(
                                child: Text(
                                  strings.appName,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.clip,
                                  style: context.text.titleMedium,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                        GuardianSpace.sm + 2,
                        GuardianSpace.xs,
                        GuardianSpace.sm + 2,
                        GuardianSpace.md,
                      ),
                      children: [
                        for (final group in DestinationGroup.values) ...[
                          if (wide)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(13, 14, 8, 7),
                              child: Text(
                                group.title(strings).toUpperCase(),
                                maxLines: 1,
                                softWrap: false,
                                style: context.text.labelSmall?.copyWith(
                                  fontSize: 11,
                                  letterSpacing: 0.7,
                                ),
                              ),
                            )
                          else if (group != DestinationGroup.protection)
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: low ? 3 : 9,
                              ),
                              child: const Divider(),
                            ),
                          for (final item in destinations)
                            if (item.group == group)
                              NavigationItem(
                                icon: item.icon,
                                label: item.label(strings),
                                selected: item.path == location,
                                wide: wide,
                                badge: item.path == '/email' ? dangerous : 0,
                                badgeLabel: strings.dangerousMail(dangerous),
                                onTap: () => context.go(item.path),
                              ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
