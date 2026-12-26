import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'design_system.dart';
import 'mail.dart';
import 'protection.dart';
import 'providers.dart';

/// Something that happened without the person: a check they started themselves
/// has already shown its result and is not announced again.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.tone,
    required this.icon,
    required this.title,
    required this.text,
    required this.path,
    this.time,
  });

  final String id;
  final Tone tone;
  final IconData icon;
  final String title;
  final String text;

  /// The page that helps.
  final String path;
  final DateTime? time;
}

/// Dangerous messages and broken sources, as they are right now.
final notificationsProvider = Provider.autoDispose<List<AppNotification>>((
  ref,
) {
  final strings = ref.watch(stringsProvider);
  return [
    for (final MapEntry(key: source, value: status)
        in ref.watch(protectionProvider).entries)
      if (_isBroken(status))
        AppNotification(
          id: 'source:${source.name}:${status.code}',
          tone: status.state == SourceState.error ? Tone.danger : Tone.warning,
          icon: AppIcons.unplug,
          title:
              '${strings.sourceName(source)}: '
              '${strings.sourceState(status.state).toLowerCase()}',
          text: strings.sourceReason(source, status.code) ?? '',
          path: source == ProtectionSource.gmail ? '/email' : '/settings',
          time: status.checkedAt,
        ),
    for (final finding
        in ref.watch(mailProvider).findings.where((item) => item.isThreat))
      AppNotification(
        id: 'mail:${finding.id}',
        tone: Tone.danger,
        icon: AppIcons.mailWarning,
        title: strings.mailThreatTitle(1),
        text: finding.subject.isEmpty ? finding.sender : finding.subject,
        path: '/email',
        time: finding.found ?? finding.received,
      ),
  ];
});

/// A source that was never set up is a choice, not a problem. When the server
/// itself is gone, only the server is reported.
bool _isBroken(SourceStatus status) =>
    switch (status.state) {
      SourceState.stale ||
      SourceState.authRequired ||
      SourceState.unavailable ||
      SourceState.error => true,
      _ => false,
    } &&
    !const {'server', 'old_server', 'mail_not_connected'}.contains(status.code);

/// The notifications that the person has already looked at.
class SeenNotifications extends Notifier<Set<String>> {
  static const _key = 'notifications_seen';

  @override
  Set<String> build() =>
      ref.watch(sharedPreferencesProvider).getStringList(_key)?.toSet() ??
      const {};

  /// Only what is still there is kept, so a problem that returns is new again.
  void mark(Iterable<AppNotification> items) {
    state = {for (final item in items) item.id};
    savePreference(
      ref.read(sharedPreferencesProvider).setStringList(_key, state.toList()),
      _key,
    );
  }
}

final seenNotificationsProvider =
    NotifierProvider<SeenNotifications, Set<String>>(SeenNotifications.new);

/// The bell with the number of new notifications. Opens the list.
class NotificationButton extends ConsumerWidget {
  const NotificationButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final palette = context.palette;
    final items = ref.watch(notificationsProvider);
    final seen = ref.watch(seenNotificationsProvider);
    final unseen = items.where((item) => !seen.contains(item.id)).length;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        AppIconButton(
          icon: AppIcons.bell,
          tooltip: unseen == 0
              ? strings.notifications
              : strings.unseenNotifications(unseen),
          onPressed: () async {
            ref.read(seenNotificationsProvider.notifier).mark(items);
            final path = await showGuardianPanel<String>(
              context,
              title: strings.notifications,
              closeLabel: strings.close,
              width: 420,
              corner: true,
              builder: (_) => const _NotificationList(),
            );
            if (path != null && context.mounted) context.go(path);
          },
        ),
        if (unseen > 0)
          Positioned(
            right: 5,
            top: 5,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Container(
                  constraints: const BoxConstraints(minWidth: 16),
                  height: 16,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: palette.danger,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: palette.background, width: 1.5),
                  ),
                  child: Text(
                    unseen > 9 ? '9+' : '$unseen',
                    textScaler: TextScaler.noScaling,
                    style: context.text.labelSmall?.copyWith(
                      color: palette.background,
                      fontSize: 9.5,
                      height: 1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _NotificationList extends ConsumerWidget {
  const _NotificationList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final items = ref.watch(notificationsProvider);
    if (items.isEmpty) {
      return EmptyState(
        compact: true,
        icon: AppIcons.bell,
        title: strings.noNotifications,
        message: strings.noNotificationsText,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, item) in items.indexed) ...[
          if (index > 0) const SizedBox(height: GuardianSpace.sm),
          SecurityCard(
            color: context.palette.surface,
            padding: const EdgeInsets.all(GuardianSpace.md),
            onTap: () => Navigator.of(context).pop(item.path),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconTile(item.icon, tone: item.tone, size: 32),
                const SizedBox(width: GuardianSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title, style: context.text.titleSmall),
                      if (item.text.isNotEmpty)
                        Text(
                          item.text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodySmall,
                        ),
                      if (item.time case final time?)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            strings.dateTime(time),
                            style: context.text.labelSmall,
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Icon(
                    AppIcons.chevronRight,
                    size: 16,
                    color: context.palette.faint,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
