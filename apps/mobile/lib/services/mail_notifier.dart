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

/// Android starts this without the interface, at most every 15 minutes.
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

/// Notifications of the system, and WorkManager on Android.
class SystemMailNotifier implements MailNotifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static const _threat = 1;

  static bool get _android => !kIsWeb && Platform.isAndroid;
  static bool get _supported => _android || (!kIsWeb && Platform.isWindows);

  static Future<void> _prepare() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        windows: WindowsInitializationSettings(
          appName: 'AI Guardian',
          appUserModelId: 'AIGuardian.Desktop',
          guid: '6d1f0f0e-6a55-4b0c-9d1c-2f6f3b7a5c41',
        ),
      ),
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_supported) return false;
    await _prepare();
    if (!_android) return true;
    return await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission() ??
        false;
  }

  @override
  Future<void> show({
    required List<MailFinding> threats,
    required bool uk,
  }) async {
    if (!_supported) return;
    await _prepare();
    final strings = AppStrings(uk);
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
  }

  @override
  Future<void> schedule({required bool enabled, required int minutes}) async {
    if (!_android) return;
    final manager = Workmanager();
    if (!enabled) return manager.cancelByUniqueName(_task);
    await manager.initialize(mailBackgroundCheck);
    await manager.registerPeriodicTask(
      _task,
      _task,
      frequency: Duration(minutes: minutes < 15 ? 15 : minutes),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  }
}
