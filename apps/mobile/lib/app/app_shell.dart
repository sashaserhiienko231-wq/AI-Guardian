import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../services/process_scanner.dart';
import 'design_system.dart';
import 'motion.dart';
import 'providers.dart';
import 'strings.dart';

enum _Group { protection, knowledge, system }

class _Destination {
  const _Destination(
    this.path,
    this.icon,
    this.selectedIcon,
    this.group,
    this.label, {
    this.shortLabel,
  });

  final String path;
  final IconData icon;
  final IconData selectedIcon;
  final _Group group;
  final String Function(AppStrings strings) label;

  /// Used in the bottom bar of a phone; null for items behind "More".
  final String Function(AppStrings strings)? shortLabel;
}

List<_Destination> get _destinations => [
  _Destination(
    '/dashboard',
    Icons.shield_outlined,
    Icons.shield_rounded,
    _Group.protection,
    (strings) => strings.overview,
    shortLabel: (strings) => strings.overview,
  ),
  _Destination(
    '/link',
    Icons.link_rounded,
    Icons.link_rounded,
    _Group.protection,
    (strings) => strings.linkScanner,
    shortLabel: (strings) => strings.linkShort,
  ),
  _Destination(
    '/qr',
    Icons.qr_code_scanner_rounded,
    Icons.qr_code_scanner_rounded,
    _Group.protection,
    (strings) => strings.qrScanner,
    shortLabel: (strings) => strings.qrScanner,
  ),
  _Destination(
    '/email',
    Icons.mark_email_unread_outlined,
    Icons.mark_email_unread_rounded,
    _Group.protection,
    (strings) => strings.emailProtection,
  ),
  _Destination(
    '/password',
    Icons.key_outlined,
    Icons.key_rounded,
    _Group.protection,
    (strings) => strings.passwordCenter,
  ),
  if (ProcessScanner.isSupported)
    _Destination(
      '/processes',
      Icons.memory_outlined,
      Icons.memory_rounded,
      _Group.protection,
      (strings) => strings.processSafety,
    ),
  _Destination(
    '/assistant',
    Icons.forum_outlined,
    Icons.forum_rounded,
    _Group.knowledge,
    (strings) => strings.assistant,
  ),
  _Destination(
    '/learning',
    Icons.school_outlined,
    Icons.school_rounded,
    _Group.knowledge,
    (strings) => strings.learningCenter,
  ),
  _Destination(
    '/history',
    Icons.history_rounded,
    Icons.history_rounded,
    _Group.knowledge,
    (strings) => strings.threatHistory,
    shortLabel: (strings) => strings.historyShort,
  ),
  _Destination(
    '/settings',
    Icons.settings_outlined,
    Icons.settings_rounded,
    _Group.system,
    (strings) => strings.settings,
  ),
];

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

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = MediaQuery.sizeOf(context).width < 820;
    return PopScope(
      canPop: location == home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(home);
      },
      child: NotificationListener<NavigationNotification>(
        onNotification: (notification) => _claimBack(context, notification),
        child: CallbackShortcuts(
          bindings: {
            for (final (index, item) in _destinations.indexed)
              if (index < _digits.length)
                SingleActivator(_digits[index], control: true): () =>
                    context.go(item.path),
          },
          child: Focus(
            autofocus: true,
            skipTraversal: true,
            child: AppBackdrop(
              child: compact
                  ? _MobileFrame(location: location, child: child)
                  : Scaffold(
                      backgroundColor: Colors.transparent,
                      body: Row(
                        children: [
                          _Sidebar(location: location),
                          Expanded(child: SafeArea(left: false, child: child)),
                        ],
                      ),
                    ),
            ),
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

class _MobileFrame extends ConsumerWidget {
  const _MobileFrame({required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final primary = [
      for (final item in _destinations)
        if (item.shortLabel != null) item,
    ];
    final selected = primary.indexWhere((item) => item.path == location);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        toolbarHeight: 60,
        titleSpacing: 0,
        automaticallyImplyLeading: false,
        leading: selected < 0
            ? IconButton(
                tooltip: strings.back,
                onPressed: () => context.go(AppShell.home),
                icon: const Icon(Icons.arrow_back_rounded),
              )
            : const Center(child: BrandMark(size: 32)),
        title: Text(
          strings.appName,
          style: context.text.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: GuardianSpace.md),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.5,
              ),
              child: const ServerStatusChip(),
            ),
          ),
        ],
      ),
      body: SafeArea(top: false, bottom: false, child: child),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: context.palette.outline)),
        ),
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
                selectedIcon: Icon(item.selectedIcon),
                label: item.shortLabel!(strings),
              ),
            NavigationDestination(
              icon: const Icon(Icons.grid_view_outlined),
              selectedIcon: const Icon(Icons.grid_view_rounded),
              label: strings.more,
            ),
          ],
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
          for (final item in _destinations)
            if (item.shortLabel == null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: IconTile(
                  item.icon,
                  color: item.path == location
                      ? context.palette.cyan
                      : context.palette.blue,
                ),
                title: Text(item.label(strings)),
                trailing: const Icon(Icons.chevron_right_rounded),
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

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.location});

  static const _expandedWidth = 256.0;
  static const _collapsedWidth = 80.0;

  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final palette = context.palette;
    final canExpand = MediaQuery.sizeOf(context).width >= 1100;
    final expanded = canExpand && ref.watch(sidebarExpandedProvider);

    return AnimatedContainer(
      duration: Motion.of(context, Motion.normal),
      curve: Motion.curve,
      width: expanded ? _expandedWidth : _collapsedWidth,
      decoration: BoxDecoration(
        color: palette.surface.withValues(alpha: 0.82),
        border: Border(right: BorderSide(color: palette.outline)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Labels appear only when the moving panel has room for them.
            final wide = constraints.maxWidth > 210;
            // A phone on its side: the room belongs to the destinations.
            final low = !wide && constraints.maxHeight < 560;
            final toggle = canExpand
                ? IconButton(
                    tooltip: expanded
                        ? strings.collapseSidebar
                        : strings.expandSidebar,
                    onPressed: ref
                        .read(sidebarExpandedProvider.notifier)
                        .toggle,
                    icon: AnimatedRotation(
                      turns: expanded ? 0 : 0.5,
                      duration: Motion.of(context, Motion.normal),
                      child: const Icon(
                        Icons.keyboard_double_arrow_left_rounded,
                        size: 20,
                      ),
                    ),
                  )
                : null;
            return SafeArea(
              right: false,
              child: Column(
                children: [
                  if (!low)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 20, 10, 12),
                      child: Row(
                        children: [
                          const BrandMark(size: 40),
                          if (wide) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                strings.appName,
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                softWrap: false,
                                style: context.text.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            ?toggle,
                          ],
                        ],
                      ),
                    ),
                  if (!wide) ?toggle,
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (final group in _Group.values) ...[
                          if (wide)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 14, 8, 6),
                              child: Text(
                                switch (group) {
                                  _Group.protection => strings.protection,
                                  _Group.knowledge => strings.knowledge,
                                  _Group.system => strings.system,
                                },
                                maxLines: 1,
                                softWrap: false,
                                style: context.text.labelMedium?.copyWith(
                                  color: palette.muted,
                                ),
                              ),
                            )
                          else
                            const SizedBox(height: 14),
                          for (final item in _destinations)
                            if (item.group == group)
                              _SidebarItem(
                                item: item,
                                selected: item.path == location,
                                wide: wide,
                                strings: strings,
                              ),
                        ],
                      ],
                    ),
                  ),
                  _SidebarFooter(wide: wide, low: low, strings: strings),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.item,
    required this.selected,
    required this.wide,
    required this.strings,
  });

  final _Destination item;
  final bool selected;
  final bool wide;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final label = item.label(strings);
    final radius = BorderRadius.circular(GuardianRadius.small);
    final duration = Motion.of(context, Motion.fast);
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Tooltip(
        message: wide ? '' : label,
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            onTap: () => context.go(item.path),
            borderRadius: radius,
            child: AnimatedContainer(
              duration: duration,
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 17),
              decoration: BoxDecoration(
                color: palette.primary.withValues(alpha: selected ? 0.2 : 0),
                borderRadius: radius,
              ),
              child: Row(
                children: [
                  Icon(
                    selected ? item.selectedIcon : item.icon,
                    size: 21,
                    color: selected ? palette.blue : palette.muted,
                  ),
                  if (wide) ...[
                    const SizedBox(width: 14),
                    Expanded(
                      child: AnimatedDefaultTextStyle(
                        duration: duration,
                        style: context.text.labelLarge!.copyWith(
                          color: selected ? palette.text : palette.muted,
                          fontWeight: FontWeight.w600,
                        ),
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarFooter extends ConsumerWidget {
  const _SidebarFooter({
    required this.wide,
    required this.low,
    required this.strings,
  });

  final bool wide;
  final bool low;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = ref.watch(darkThemeProvider);
    final language = Tooltip(
      message: strings.language,
      child: TextButton(
        onPressed: ref.read(localeProvider.notifier).toggle,
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
        ),
        child: Text(strings.uk ? 'УКР' : 'ENG'),
      ),
    );
    final theme = IconButton(
      tooltip: strings.darkTheme,
      isSelected: dark,
      onPressed: ref.read(darkThemeProvider.notifier).toggle,
      icon: const Icon(Icons.light_mode_outlined),
      selectedIcon: const Icon(Icons.dark_mode_outlined),
    );
    final menu = PopupMenuButton<VoidCallback>(
      tooltip: strings.applicationMenu,
      onSelected: (action) => action(),
      icon: const Icon(Icons.more_horiz_rounded),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => context.go('/settings'),
          child: Text(strings.settings),
        ),
        PopupMenuItem(
          value: () => showAboutGuardian(context, strings),
          child: Text(strings.aboutApplication),
        ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.palette.outline)),
      ),
      child: Padding(
        padding: EdgeInsets.all(low ? 4 : 12),
        child: wide
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ServerStatusChip(),
                  const SizedBox(height: GuardianSpace.sm),
                  Row(children: [language, theme, const Spacer(), menu]),
                ],
              )
            : Column(
                children: [
                  const ServerStatusChip(iconOnly: true),
                  // The settings hold the same choices.
                  if (!low) ...[language, theme, menu],
                ],
              ),
      ),
    );
  }
}

void showAboutGuardian(BuildContext context, AppStrings strings) =>
    showAboutDialog(
      context: context,
      applicationName: strings.appName,
      applicationVersion: '${strings.appVersion} $appVersion',
      applicationIcon: const BrandMark(size: 44),
      children: [Text(strings.aboutDescription)],
    );

/// Shows where checks run. Opens the settings.
class ServerStatusChip extends ConsumerWidget {
  const ServerStatusChip({super.key, this.iconOnly = false});

  final bool iconOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final palette = context.palette;
    final (label, color, icon) = switch (ref.watch(apiConnectivityProvider)) {
      ApiConnectivity.notConfigured => (
        strings.onDeviceMode,
        palette.cyan,
        Icons.devices_rounded,
      ),
      ApiConnectivity.unknown => (
        strings.serverChecking,
        palette.info,
        Icons.cloud_queue_rounded,
      ),
      ApiConnectivity.connected => (
        strings.serverConnected,
        palette.success,
        Icons.cloud_done_outlined,
      ),
      ApiConnectivity.unauthorized => (
        strings.serverUnauthorized,
        palette.warning,
        Icons.lock_outline_rounded,
      ),
      ApiConnectivity.unavailable => (
        strings.serverUnavailable,
        palette.danger,
        Icons.cloud_off_rounded,
      ),
    };
    return Tooltip(
      message: iconOnly ? label : '',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => context.go('/settings'),
        child: iconOnly
            ? Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(icon, size: 20, color: color, semanticLabel: label),
              )
            : StatusBadge(label: label, color: color, icon: icon),
      ),
    );
  }
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2F6BFF), Color(0xFF17B6D6)],
      ),
      borderRadius: BorderRadius.circular(size * 0.3),
    ),
    child: Icon(Icons.shield_rounded, size: size * 0.6, color: Colors.white),
  );
}
