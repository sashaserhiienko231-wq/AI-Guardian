import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../app/strings.dart';
import 'api_client.dart';
import 'mail_protection.dart';
import 'secret_store.dart';

const _task = 'mail-check';

/// Android starts this without the interface, at most every 15 minutes. An
/// iPhone chooses the time itself.
@pragma('vm:entry-point')
void mailBackgroundCheck() => Workmanager().executeTask((_, _) async {
  WidgetsFlutterBinding.ensureInitialized();
  const secrets = SystemSecretStore();
  final preferences = await SharedPreferences.getInstance();
  final key = await secrets.readDeviceKey();
  final settings = ServerSettings(
    url:
        ServerSettings.normalize(
          preferences.getString(serverUrlKey) ?? builtInServer,
        ) ??
        '',
    token: await secrets.read(),
  );
  if (key.isEmpty || !settings.isConfigured) return true;
  final api = ApiClient(
    settings: settings,
    deviceKey: key,
    onConnectivityChanged: (_) {},
  );
  try {
    await syncMail(
      api: api,
      preferences: preferences,
      notifier: SystemMailNotifier(),
      uk: preferences.getBool(languageKey) ?? true,
    );
  } on Exception {
    // Without a connection the next run looks again; nothing is lost.
  } finally {
    api.close();
  }
  return true;
});

/// Notifications of the system, and the check in the background of a phone.
class SystemMailNotifier implements MailNotifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static const _threat = 1;

  static Future<void> _prepare() async {
    if (_ready) return;
    // The question comes only when the person switches the notifications on.
    const apple = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    final started = await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_notification'),
        iOS: apple,
        macOS: apple,
        linux: LinuxInitializationSettings(
          defaultActionName: 'AI Guardian',
          defaultIcon: ThemeLinuxIcon('com.aiguardian.desktop'),
        ),
        windows: const WindowsInitializationSettings(
          appName: 'AI Guardian',
          appUserModelId: 'AIGuardian.Desktop',
          guid: '6d1f0f0e-6a55-4b0c-9d1c-2f6f3b7a5c41',
        ),
      ),
    );
    // For the other systems this answer means something else.
    if (kIsWeb && started != true) {
      throw UnsupportedError('This browser shows no notifications');
    }
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    try {
      // A browser asks only straight after a click, so nothing may come before.
      if (!kIsWeb) await _prepare();
      if (!await _ask()) return false;
      await _prepare();
      return true;
    } on Object catch (error) {
      // A private window, or a Linux desktop without a notification service.
      debugPrint('Notifications: $error');
      return false;
    }
  }

  static Future<bool> _ask() async {
    final answer = kIsWeb
        ? _plugin
              .resolvePlatformSpecificImplementation<
                WebFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission()
        : switch (defaultTargetPlatform) {
            TargetPlatform.android =>
              _plugin
                  .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin
                  >()
                  ?.requestNotificationsPermission(),
            TargetPlatform.iOS =>
              _plugin
                  .resolvePlatformSpecificImplementation<
                    IOSFlutterLocalNotificationsPlugin
                  >()
                  ?.requestPermissions(alert: true, sound: true),
            TargetPlatform.macOS =>
              _plugin
                  .resolvePlatformSpecificImplementation<
                    MacOSFlutterLocalNotificationsPlugin
                  >()
                  ?.requestPermissions(alert: true, sound: true),
            _ => Future.value(true),
          };
    return await answer ?? false;
  }

  @override
  Future<void> show({
    required List<MailFinding> threats,
    required bool uk,
  }) async {
    final strings = AppStrings(uk);
    try {
      await _prepare();
      await _plugin.show(
        id: _threat,
        title: strings.mailThreatTitle(threats.length),
        // The subject may be private and a locked screen shows this text.
        body: strings.mailThreatText,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'mail_threats',
            strings.mailChannel,
            importance: Importance.high,
            priority: Priority.high,
          ),
          windows: const WindowsNotificationDetails(),
        ),
      );
    } on Object catch (error, stack) {
      // The person may have taken the permission back. The findings must appear
      // in the application all the same.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'AI Guardian',
          context: ErrorDescription('while showing a notification'),
        ),
      );
    }
  }

  @override
  Future<void> schedule({required bool enabled, required int minutes}) async {
    // A computer and a browser check only while the application is open.
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    final manager = Workmanager();
    if (!enabled) return manager.cancelByUniqueName(_task);
    await manager.initialize(mailBackgroundCheck);
    final pause = Duration(minutes: minutes < 15 ? 15 : minutes);
    await manager.registerPeriodicTask(
      _task,
      _task,
      frequency: pause,
      // An iPhone knows no frequency, only the earliest time of the next run.
      initialDelay: Platform.isIOS ? pause : null,
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  }
}
