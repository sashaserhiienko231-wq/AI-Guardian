import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_client.dart';
import '../services/assistant_guide.dart';
import '../services/breach_check.dart';
import '../services/device_history.dart';
import '../services/lessons.dart';
import '../services/password_clipboard.dart';
import '../services/scan_service.dart';
import '../services/secret_store.dart';
import '../services/security_engine.dart';
import 'strings.dart';

export '../services/api_client.dart' show ApiClient, ApiConnectivity;

const appVersion = '4.0.0';

T _missing<T>(String name) =>
    throw StateError('$name must be initialized at startup.');

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => _missing('SharedPreferences'),
);
final secretStoreProvider = Provider<SecretStore>(
  (ref) => _missing('SecretStore'),
);
final startupTokenProvider = Provider<String>((ref) => '');
final startupDeviceKeyProvider = Provider<String>(
  (ref) => _missing('Device key'),
);
final securityEngineProvider = Provider<SecurityEngine>(
  (ref) => _missing('SecurityEngine'),
);
final assistantGuideProvider = Provider<AssistantGuide>(
  (ref) => _missing('AssistantGuide'),
);
final lessonsProvider = Provider<List<Lesson>>((ref) => _missing('Lessons'));
final deviceHistoryProvider = Provider<DeviceHistory>(
  (ref) => _missing('DeviceHistory'),
);

final passwordClipboardProvider = Provider<PasswordClipboard>((ref) {
  final clipboard = PasswordClipboard();
  ref.onDispose(clipboard.dispose);
  return clipboard;
});

final breachCheckProvider = Provider<BreachCheck>((ref) {
  final check = BreachCheck();
  ref.onDispose(check.close);
  return check;
});

/// Runs a background save and reports a failure instead of hiding it.
/// Writes a setting in the background; a failure is only reported.
void savePreference(Future<Object?> operation, String description) {
  unawaited(
    operation.catchError((Object error, StackTrace stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'AI Guardian',
          context: ErrorDescription('while saving $description'),
        ),
      );
      return null;
    }),
  );
}

// --- Preferences --------------------------------------------------------------

abstract class _BoolPreference extends Notifier<bool> {
  _BoolPreference(this._key, {required this.fallback});

  final String _key;
  final bool fallback;

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(_key) ?? fallback;

  void set(bool value) {
    state = value;
    savePreference(
      ref.read(sharedPreferencesProvider).setBool(_key, value),
      _key,
    );
  }

  void toggle() => set(!state);
}

/// True for Ukrainian, false for English.
class LocaleController extends _BoolPreference {
  LocaleController() : super(languageKey, fallback: true);
}

class SystemThemeController extends _BoolPreference {
  SystemThemeController() : super('system_theme', fallback: false);
}

/// The theme on the screen: the chosen one, or the one of the system.
class DarkThemeController extends _BoolPreference with WidgetsBindingObserver {
  DarkThemeController() : super('dark_theme', fallback: true);

  bool get _systemIsDark =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
      Brightness.dark;

  @override
  bool build() {
    if (!ref.watch(systemThemeProvider)) return super.build();
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(this));
    return _systemIsDark;
  }

  @override
  void didChangePlatformBrightness() => state = _systemIsDark;

  /// Who chooses a theme does not want the one of the system any more.
  @override
  void set(bool value) {
    super.set(value);
    ref.read(systemThemeProvider.notifier).set(false);
  }
}

class ReduceMotionController extends _BoolPreference {
  ReduceMotionController() : super('reduce_motion', fallback: false);
}

class SidebarController extends _BoolPreference {
  SidebarController() : super('sidebar_expanded', fallback: true);
}

final localeProvider = NotifierProvider<LocaleController, bool>(
  LocaleController.new,
);
final systemThemeProvider = NotifierProvider<SystemThemeController, bool>(
  SystemThemeController.new,
);
final darkThemeProvider = NotifierProvider<DarkThemeController, bool>(
  DarkThemeController.new,
);
final reduceMotionProvider = NotifierProvider<ReduceMotionController, bool>(
  ReduceMotionController.new,
);
final sidebarExpandedProvider = NotifierProvider<SidebarController, bool>(
  SidebarController.new,
);
final stringsProvider = Provider<AppStrings>(
  (ref) => AppStrings(ref.watch(localeProvider)),
);

/// Days to keep the device history; `0` keeps it until it is deleted.
class RetentionController extends Notifier<int> {
  static const key = 'history_days';
  static const options = [0, 30, 90, 365];

  @override
  int build() {
    final days = ref.watch(sharedPreferencesProvider).getInt(key) ?? 0;
    return options.contains(days) ? days : 0;
  }

  void set(int days) {
    state = days;
    savePreference(ref.read(sharedPreferencesProvider).setInt(key, days), key);
    savePreference(
      ref.read(deviceHistoryProvider).deleteOlderThan(days),
      'history',
    );
  }
}

/// Only the number of checks is kept, never anything about the passwords.
class PasswordChecksController extends Notifier<int> {
  static const _key = 'password_checks';

  @override
  int build() => ref.watch(sharedPreferencesProvider).getInt(_key) ?? 0;

  void increase() {
    state++;
    savePreference(
      ref.read(sharedPreferencesProvider).setInt(_key, state),
      _key,
    );
  }
}

final passwordChecksProvider = NotifierProvider<PasswordChecksController, int>(
  PasswordChecksController.new,
);

final retentionProvider = NotifierProvider<RetentionController, int>(
  RetentionController.new,
);

// --- Server -------------------------------------------------------------------

class ServerController extends Notifier<ServerSettings> {
  @override
  ServerSettings build() {
    final saved = ref.watch(sharedPreferencesProvider).getString(serverUrlKey);
    return ServerSettings(
      url: ServerSettings.normalize(saved ?? builtInServer) ?? '',
      token: ref.watch(startupTokenProvider),
    );
  }

  /// Returns false when the token could not be written to protected storage.
  Future<bool> save(ServerSettings settings) async {
    final preferences = ref.read(sharedPreferencesProvider);
    if (settings.url != state.url) await preferences.remove(serverSeenKey);
    state = settings;
    await preferences.setString(serverUrlKey, settings.url);
    try {
      await ref.read(secretStoreProvider).write(settings.token);
      return true;
    } on Exception catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'AI Guardian',
          context: ErrorDescription('while saving the access token'),
        ),
      );
      return settings.token.isEmpty;
    }
  }
}

/// The key that keeps the data of this person apart from the others.
class DeviceKeyController extends Notifier<String> {
  static final _usable = RegExp(r'^[A-Za-z0-9_=-]{32,128}$');

  @override
  String build() => ref.watch(startupDeviceKeyProvider);

  static bool isUsable(String key) => _usable.hasMatch(key);

  /// Writes the key to protected storage and throws when that is impossible.
  Future<void> save(String key) async {
    await ref.read(secretStoreProvider).writeDeviceKey(key);
    state = key;
  }
}

final deviceKeyProvider = NotifierProvider<DeviceKeyController, String>(
  DeviceKeyController.new,
);

final serverProvider = NotifierProvider<ServerController, ServerSettings>(
  ServerController.new,
);

class ApiConnectivityController extends Notifier<ApiConnectivity> {
  @override
  ApiConnectivity build() => ref.watch(serverProvider).isConfigured
      ? ApiConnectivity.unknown
      : ApiConnectivity.notConfigured;

  void update(ApiConnectivity value) => state = value;
}

final apiConnectivityProvider =
    NotifierProvider<ApiConnectivityController, ApiConnectivity>(
      ApiConnectivityController.new,
    );

final apiProvider = Provider<ApiClient>((ref) {
  final client = ApiClient(
    settings: ref.watch(serverProvider),
    deviceKey: ref.watch(deviceKeyProvider),
    onConnectivityChanged: (state) {
      // A late answer of a replaced client must not change the new state.
      if (ref.mounted) {
        ref.read(apiConnectivityProvider.notifier).update(state);
      }
    },
  );
  ref.onDispose(client.close);
  return client;
});

/// When the server last accepted the address and the token.
const serverSeenKey = 'server_last_connection';

/// How far a source of protection has really been confirmed.
enum SourceState {
  /// Works by itself.
  ready,

  /// Accepts the server, but has not yet shown that it does its work.
  connected,

  /// Has just done its work correctly.
  verified,
  checking,
  stale,
  notConfigured,
  authRequired,
  unavailable,
  error,
}

/// The result of one real test.
class SourceStatus {
  const SourceStatus(
    this.state, {
    this.code = '',
    this.checkedAt,
    this.latency,
    this.details = const {},
  });

  SourceStatus.fromJson(Map<dynamic, dynamic> json)
    : state = switch (json['state']) {
        'ready' => SourceState.ready,
        'connected' => SourceState.connected,
        'verified' => SourceState.verified,
        'checking' => SourceState.checking,
        'stale' => SourceState.stale,
        'not_configured' => SourceState.notConfigured,
        'unavailable' => SourceState.unavailable,
        // A word this version does not know is no reason to call it working.
        _ => SourceState.error,
      },
      code = json['code']?.toString() ?? '',
      checkedAt = time(json['checked_at']),
      latency = switch (json['latency_ms']) {
        final num value => Duration(milliseconds: value.round()),
        _ => null,
      },
      details = json;

  final SourceState state;

  /// Why, for the explanation; empty when there is nothing to explain.
  final String code;
  final DateTime? checkedAt;
  final Duration? latency;

  /// What only this source tells, for example the lists it has downloaded.
  final Map<dynamic, dynamic> details;

  bool get isWorking =>
      state == SourceState.ready ||
      state == SourceState.connected ||
      state == SourceState.verified;

  static DateTime? time(Object? value) =>
      DateTime.tryParse(value?.toString() ?? '')?.toLocal();
}

class ServerStatus {
  const ServerStatus({
    this.assistant = '',
    this.components = const {},
    this.latency,
    this.checkedAt,
  });

  /// Who answers in the assistant: `gemini`, `local` and so on.
  final String assistant;
  final Map<String, SourceStatus> components;
  final Duration? latency;
  final DateTime? checkedAt;
}

/// Confirms the address and the token, then asks the server to test its
/// sources. While somebody is looking, this is repeated by itself.
final serverStatusProvider = FutureProvider.autoDispose<ServerStatus>((
  ref,
) async {
  final api = ref.watch(apiProvider);
  if (!api.isConfigured) return const ServerStatus();
  Timer? repetition;
  ref.onDispose(() => repetition?.cancel());
  var pause = const Duration(seconds: 30);
  try {
    final watch = Stopwatch()..start();
    await checkServer(api);
    final latency = watch.elapsed;
    final answer = await _protection(api);
    final now = DateTime.now();
    await ref
        .read(sharedPreferencesProvider)
        .setInt(serverSeenKey, now.millisecondsSinceEpoch);
    // Each test wakes a server that sleeps, and its database.
    pause = Duration(minutes: api.isNear ? 5 : 30);
    return ServerStatus(
      assistant: answer['assistant']?.toString() ?? '',
      components: {
        if (answer['components'] case final Map components)
          for (final MapEntry(:key, :value) in components.entries)
            if (value is Map) key.toString(): SourceStatus.fromJson(value),
      },
      latency: latency,
      checkedAt: now,
    );
  } finally {
    if (ref.mounted) {
      repetition = Timer(pause, ref.invalidateSelf);
      // Any later request may be the first one to notice that the server is
      // gone or back, and then this result proves nothing any more.
      ref.listen(
        apiConnectivityProvider,
        (_, _) => ref.invalidateSelf(asReload: true),
      );
    }
  }
}, retry: (count, error) => null);

Future<Map<String, dynamic>> _protection(ApiClient api) async {
  try {
    return await api.getMap('/api/v1/protection');
  } on DioException catch (error) {
    // An older server works, but cannot test its sources.
    if (error.response?.statusCode == 404) return const {};
    rethrow;
  }
}

/// Throws when [api] does not lead to a usable AI Guardian server.
Future<void> checkServer(ApiClient api) async {
  final session = await api.getMap('/api/v1/session');
  if (session['status'] != 'ok') {
    throw const FormatException('Not an AI Guardian server');
  }
}

final scanServiceProvider = Provider<ScanService>(
  (ref) => ScanService(
    engine: ref.watch(securityEngineProvider),
    api: ref.watch(apiProvider),
    history: ref.watch(deviceHistoryProvider),
  ),
);

/// Whether the dashboard and the history show the server or this device.
class HistorySourceController extends Notifier<bool> {
  @override
  bool build() => ref.watch(serverProvider).isConfigured;

  void useServer(bool value) => state = value;
}

final serverHistoryProvider = NotifierProvider<HistorySourceController, bool>(
  HistorySourceController.new,
);

// --- Errors -------------------------------------------------------------------

/// Why the assistant did not answer, as exactly as the server knows it.
String assistantError(Object error, AppStrings strings) {
  if (error case DioException(response: Response(data: final Map data))) {
    final reason = strings.aiError(data['code']?.toString() ?? '');
    if (reason != null) {
      final details = data['provider_message']?.toString() ?? '';
      return details.isEmpty ? reason : '$reason\n${strings.aiSaid(details)}';
    }
  }
  return friendlyApiError(error, strings);
}

String friendlyApiError(Object error, AppStrings strings) => switch (error) {
  DioException(:final response?) => switch (response.statusCode) {
    401 || 403 => strings.unauthorizedError,
    400 || 413 || 422 => strings.invalidInput,
    429 => strings.serviceBusy,
    503 => switch (response.data) {
      {'code': 'database_unavailable'} => strings.databaseUnavailable,
      _ => strings.serviceMisconfigured,
    },
    504 => strings.timeoutError,
    404 || 405 => strings.notGuardianServer,
    int code when code < 400 => strings.notGuardianServer,
    _ => strings.serverError,
  },
  DioException(
    type: DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout,
  ) =>
    strings.timeoutError,
  // A page may ask only its own server, but the browser does not say so.
  DioException(:final requestOptions)
      when kIsWeb && requestOptions.uri.origin != Uri.base.origin =>
    strings.otherServerInBrowser,
  DioException() => strings.networkError,
  FormatException() => strings.notGuardianServer,
  _ => strings.unexpectedError,
};
