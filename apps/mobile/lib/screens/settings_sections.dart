import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/mail.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../app/top_bar.dart';
import 'gmail_mailbox.dart';
import 'shared_widgets.dart';

class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsSection(
    title: strings.appearance,
    icon: AppIcons.palette,
    children: [
      AppSwitchRow(
        title: strings.darkTheme,
        subtitle: strings.darkThemeText,
        value: ref.watch(darkThemeProvider),
        onChanged: ref.read(darkThemeProvider.notifier).set,
      ),
      AppSwitchRow(
        title: strings.systemTheme,
        subtitle: strings.systemThemeText,
        value: ref.watch(systemThemeProvider),
        onChanged: ref.read(systemThemeProvider.notifier).set,
      ),
      AppSwitchRow(
        title: strings.reduceMotion,
        subtitle: strings.reduceMotionText,
        value: ref.watch(reduceMotionProvider),
        onChanged: ref.read(reduceMotionProvider.notifier).set,
      ),
    ],
  );
}

class LanguageSection extends ConsumerWidget {
  const LanguageSection({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsSection(
    title: strings.language,
    icon: AppIcons.languages,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: AppSegments<bool>(
          value: strings.uk,
          items: {
            true: (strings.ukrainian, null),
            false: (strings.english, null),
          },
          onChanged: ref.read(localeProvider.notifier).set,
        ),
      ),
    ],
  );
}

/// The state of the mailbox in short; everything else is on its own page.
class GmailSection extends ConsumerWidget {
  const GmailSection({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final server = ref.watch(serverProvider).isConfigured;
    final status = ref.watch(mailProvider).status;
    final connected = status?.connected ?? false;
    return SettingsSection(
      title: 'Gmail',
      icon: AppIcons.mail,
      trailing: connected
          ? StatusBadge(
              label: status!.active ? strings.mailActive : strings.mailExpired,
              tone: status.active ? Tone.success : Tone.danger,
              icon: status.active ? AppIcons.circleCheck : AppIcons.circleAlert,
            )
          : null,
      children: [
        if (connected) ...[
          FactRow(label: strings.mailAccount, value: status!.email),
          FactRow(
            label: strings.mailLastCheck,
            value: switch (status.lastCheck) {
              final time? => strings.dateTime(time),
              _ => strings.mailNeverChecked,
            },
          ),
          FactRow(
            label: strings.mailAuto,
            value: status.autoCheck
                ? strings.everyMinutes(status.interval)
                : strings.off,
          ),
        ] else
          Text(
            server ? strings.gmailNotConnected : strings.mailNeedsServer,
            style: context.text.bodyMedium?.copyWith(
              color: context.palette.muted,
            ),
          ),
        if (server)
          Align(
            alignment: Alignment.centerLeft,
            child: SecondaryButton(
              icon: connected ? AppIcons.settings2 : AppIcons.logIn,
              label: connected ? strings.mailSettings : strings.connectGmail,
              onPressed: () => context.go('/email'),
            ),
          ),
      ],
    );
  }
}

class NotificationsSection extends ConsumerWidget {
  const NotificationsSection({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(mailProvider).status;
    // Nothing would ever notify without a regular check of the mail.
    final possible = (status?.connected ?? false) && status!.autoCheck;
    return SettingsSection(
      title: strings.notifications,
      icon: AppIcons.bell,
      children: [
        MailNotificationsSwitch(strings: strings, enabled: possible),
        if (!possible)
          Text(strings.notificationsNeedMail, style: context.text.bodySmall),
      ],
    );
  }
}

class StorageSection extends ConsumerWidget {
  const StorageSection({super.key, required this.strings});

  final AppStrings strings;

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final history = ref.read(deviceHistoryProvider);
    final confirmed = await confirmAction(
      context,
      title: strings.clearHistory,
      content: Text(
        strings.clearHistoryConfirm(history.length, onServer: false),
      ),
      confirmLabel: strings.clearHistory,
      cancelLabel: strings.cancel,
      icon: AppIcons.trash2,
    );
    if (confirmed) await history.clear();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(deviceHistoryProvider);
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) => SettingsSection(
        title: strings.localStorage,
        icon: AppIcons.hardDrive,
        subtitle: strings.storedChecks(history.length),
        children: [
          SettingsRow(
            title: strings.keepHistory,
            child: AppDropdown<int>(
              value: ref.watch(retentionProvider),
              label: strings.keepHistory,
              items: {
                for (final days in RetentionController.options)
                  days: strings.keepPeriod(days),
              },
              onChanged: ref.read(retentionProvider.notifier).set,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: SecondaryButton(
              icon: AppIcons.trash2,
              label: strings.clearHistory,
              tone: history.length == 0 ? null : Tone.danger,
              onPressed: history.length == 0
                  ? null
                  : () => _clear(context, ref),
            ),
          ),
        ],
      ),
    );
  }
}

class PrivacySection extends StatelessWidget {
  const PrivacySection({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: strings.privacy,
    icon: AppIcons.lock,
    children: [
      Column(
        children: [
          for (final fact in strings.privacyFacts)
            ExplainedLine(
              icon: AppIcons.shieldCheck,
              tone: Tone.success,
              title: fact,
            ),
        ],
      ),
    ],
  );
}

class AboutSection extends StatelessWidget {
  const AboutSection({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: strings.aboutTitle,
    icon: AppIcons.info,
    children: [
      Row(
        children: [
          const BrandMark(size: 40),
          const SizedBox(width: GuardianSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.appName, style: context.text.titleMedium),
                Text(
                  '${strings.appVersion} $appVersion',
                  style: context.text.bodySmall?.digits,
                ),
              ],
            ),
          ),
        ],
      ),
      Wrap(
        spacing: GuardianSpace.sm,
        runSpacing: GuardianSpace.sm,
        children: [
          SecondaryButton(
            icon: AppIcons.info,
            label: strings.aboutApplication,
            onPressed: () => showAboutGuardian(context, strings),
          ),
          SecondaryButton(
            icon: AppIcons.scrollText,
            label: strings.licenses,
            onPressed: () => showLicensePage(
              context: context,
              applicationName: strings.appName,
              applicationVersion: appVersion,
              applicationIcon: const Padding(
                padding: EdgeInsets.all(GuardianSpace.md),
                child: BrandMark(size: 44),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}
