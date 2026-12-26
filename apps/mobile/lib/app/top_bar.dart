import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'design_system.dart';
import 'mail.dart';
import 'notifications.dart';
import 'providers.dart';
import 'strings.dart';

/// The line above every page of a wide window: where checks run, when the
/// server was asked last, and everything that belongs to the person.
class TopBar extends ConsumerWidget {
  const TopBar({super.key, required this.canCollapse});

  static const height = 52.0;

  /// Whether the sidebar has two widths to choose from.
  final bool canCollapse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final expanded = ref.watch(sidebarExpandedProvider);
    final dark = ref.watch(darkThemeProvider);
    final asked = ref.watch(serverStatusProvider).value?.checkedAt;
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: GuardianSpace.md),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.palette.outline)),
      ),
      child: Row(
        children: [
          if (canCollapse) ...[
            AppIconButton(
              icon: expanded ? AppIcons.panelLeftClose : AppIcons.panelLeftOpen,
              tooltip: expanded
                  ? strings.collapseSidebar
                  : strings.expandSidebar,
              onPressed: ref.read(sidebarExpandedProvider.notifier).toggle,
            ),
            const SizedBox(width: GuardianSpace.sm),
          ],
          Expanded(
            child: Row(
              children: [
                const Flexible(child: ServerStatusChip()),
                if (asked != null) ...[
                  const SizedBox(width: GuardianSpace.md),
                  Flexible(
                    child: Text(
                      strings.updatedAt(asked),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelSmall,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Tooltip(
            message: strings.language,
            child: TextButton(
              onPressed: ref.read(localeProvider.notifier).toggle,
              style: TextButton.styleFrom(
                foregroundColor: context.palette.muted,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: context.text.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(strings.uk ? 'УКР' : 'ENG'),
            ),
          ),
          AppIconButton(
            icon: dark ? AppIcons.sun : AppIcons.moon,
            tooltip: dark ? strings.lightTheme : strings.darkTheme,
            onPressed: ref.read(darkThemeProvider.notifier).toggle,
          ),
          const NotificationButton(),
          const SizedBox(width: GuardianSpace.xs),
          const ProfileButton(),
        ],
      ),
    );
  }
}

/// The mailbox of this person, the settings and the facts about the program.
class ProfileButton extends ConsumerWidget {
  const ProfileButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final palette = context.palette;
    final mail = ref.watch(mailProvider).status;
    final address = mail != null && mail.connected ? mail.email : '';
    PopupMenuItem<VoidCallback> item(
      IconData icon,
      String label,
      VoidCallback action,
    ) => PopupMenuItem(
      value: action,
      height: 42,
      child: Row(
        children: [
          Icon(icon, size: 17, color: palette.muted),
          const SizedBox(width: GuardianSpace.md),
          Flexible(child: Text(label)),
        ],
      ),
    );
    return PopupMenuButton<VoidCallback>(
      tooltip: strings.applicationMenu,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      constraints: const BoxConstraints(minWidth: 260, maxWidth: 320),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: Row(
            children: [
              const IconTile(AppIcons.userRound, size: 34),
              const SizedBox(width: GuardianSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(strings.profile, style: context.text.titleSmall),
                    Text(
                      address.isEmpty ? strings.gmailNotConnected : address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        item(AppIcons.mail, strings.mailTitle, () => context.go('/email')),
        item(
          AppIcons.settings,
          strings.settings,
          () => context.go('/settings'),
        ),
        item(
          AppIcons.info,
          strings.aboutApplication,
          () => showAboutGuardian(context, strings),
        ),
      ],
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.raised,
          shape: BoxShape.circle,
          border: Border.all(color: palette.outlineStrong),
        ),
        child: address.isEmpty
            ? Icon(AppIcons.userRound, size: 16, color: palette.muted)
            : Text(
                address.characters.first.toUpperCase(),
                style: context.text.labelMedium?.copyWith(
                  color: palette.text,
                  fontWeight: FontWeight.w700,
                ),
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
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Text(strings.aboutDescription),
        ),
      ],
    );

/// Shows where checks run. Opens the settings.
class ServerStatusChip extends ConsumerWidget {
  const ServerStatusChip({super.key, this.iconOnly = false});

  final bool iconOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final (label, tone, icon) = switch (ref.watch(apiConnectivityProvider)) {
      ApiConnectivity.notConfigured => (
        strings.onDeviceMode,
        Tone.accent,
        AppIcons.monitorSmartphone,
      ),
      ApiConnectivity.unknown => (
        strings.serverChecking,
        Tone.neutral,
        AppIcons.server,
      ),
      ApiConnectivity.connected => (
        strings.serverConnected,
        Tone.success,
        AppIcons.server,
      ),
      ApiConnectivity.unauthorized => (
        strings.serverUnauthorized,
        Tone.warning,
        AppIcons.lockKeyhole,
      ),
      ApiConnectivity.unavailable => (
        strings.serverUnavailable,
        Tone.danger,
        AppIcons.serverOff,
      ),
    };
    if (iconOnly) {
      return AppIconButton(
        icon: icon,
        tooltip: label,
        tone: tone,
        onPressed: () => context.go('/settings?part=server'),
      );
    }
    return Tooltip(
      message: strings.serverSettings,
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(GuardianRadius.small),
          onTap: () => context.go('/settings?part=server'),
          child: StatusBadge(label: label, tone: tone, icon: icon),
        ),
      ),
    );
  }
}
