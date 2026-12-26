import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_guardian/app/mail.dart';
import 'package:ai_guardian/app/providers.dart';
import 'package:ai_guardian/main.dart';
import 'package:ai_guardian/services/api_client.dart';
import 'package:ai_guardian/services/assistant_guide.dart';
import 'package:ai_guardian/services/breach_check.dart';
import 'package:ai_guardian/services/device_history.dart';
import 'package:ai_guardian/services/lessons.dart';
import 'package:ai_guardian/services/mail_protection.dart';
import 'package:ai_guardian/services/scan_report.dart';
import 'package:ai_guardian/services/secret_store.dart';
import 'package:ai_guardian/services/security_engine.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

final engine = SecurityEngine(
  rules: readJson('assets/data/security_rules.json'),
  model: readJson('assets/data/url_model.json'),
);
final guide = AssistantGuide(readJson('assets/data/assistant_topics.json'));
final lessons = [
  for (final item in readJson('assets/data/lessons.json')['lessons'] as List)
    Lesson(item as Map<String, dynamic>),
];

class MemorySecretStore implements SecretStore {
  String token = '';
  bool broken = false;

  @override
  Future<String> read() async => token;

  @override
  Future<void> write(String value) async {
    if (broken) throw PlatformException(code: 'locked');
    token = value;
  }

  String deviceKey = 'k' * 43;

  @override
  Future<String> readDeviceKey() async => deviceKey;

  @override
  Future<void> writeDeviceKey(String key) async {
    if (broken) throw PlatformException(code: 'locked');
    deviceKey = key;
  }
}

DioException apiFailure(String path, [int? status, Object? data]) {
  final request = RequestOptions(path: path);
  return DioException(
    requestOptions: request,
    type: status == null
        ? DioExceptionType.connectionError
        : DioExceptionType.badResponse,
    response: status == null
        ? null
        : Response(requestOptions: request, statusCode: status, data: data),
  );
}

/// Answers like Have I Been Pwned without a network.
class FakeBreachCheck extends BreachCheck {
  int leaks = 0;
  bool offline = false;
  final checked = <String>[];

  @override
  Future<int> count(String password) async {
    checked.add(password);
    if (offline) throw apiFailure('/range');
    return leaks;
  }
}

class FakeMailNotifier implements MailNotifier {
  bool allowed = true;
  final shown = <int>[];
  final schedules = <(bool, int)>[];

  @override
  Future<bool> requestPermission() async => allowed;

  @override
  Future<void> show({
    required List<MailFinding> threats,
    required bool uk,
  }) async => shown.add(threats.length);

  @override
  Future<void> schedule({required bool enabled, required int minutes}) async =>
      schedules.add((enabled, minutes));
}

/// Answers like the backend without a network.
class FakeApi extends ApiClient {
  FakeApi({bool configured = true})
    : super(
        onConnectivityChanged: (_) {},
        settings: ServerSettings(url: configured ? 'http://localhost' : ''),
      );

  /// When set, every request fails with this error.
  DioException? Function(String path)? failure;
  final reads = <String>[];
  final posts = <(String, Map<String, dynamic>)>[];
  final deleted = <String>[];
  Map<String, dynamic> scanResult = {
    'risk_score': 12,
    'risk_category': 'Safe',
    'indicators': <dynamic>[],
    'explanations': <dynamic>[],
    'recommended_actions': <dynamic>[],
    'action_codes': ['NO_SECRETS'],
    'target': 'example.com',
    'engine': 'server',
    'checks': {'rules': 'completed', 'dns': 'resolved'},
  };

  String aiProvider = 'gemini';

  /// What the server says about its sources; a test changes single ones.
  final sources = <String, Map<String, dynamic>>{
    for (final (name, state) in [
      ('database', 'ready'),
      ('dns', 'ready'),
      ('safe_browsing', 'not_configured'),
      ('ml_model', 'ready'),
      ('mail', 'ready'),
    ])
      name: {'state': state, 'code': '', 'checked_at': '2025-11-20T10:00:00Z'},
    'gemini': {
      'state': 'connected',
      'code': 'not_asked',
      'model': 'gemini-helium',
      'active': true,
      'checked_at': '2025-11-20T10:00:00Z',
    },
    'blocklist': {
      'state': 'ready',
      'code': '',
      'domains': 147678,
      'own_domains': 0,
      'updated_at': '2025-11-20T10:00:00Z',
      'sources': [
        {
          'name': 'CERT Polska',
          'domains': 129882,
          'updated_at': '2025-11-20T10:00:00Z',
          'current': true,
          'error': '',
        },
        {
          'name': 'Phishing Army',
          'domains': 147481,
          'updated_at': '2025-11-10T10:00:00Z',
          'current': false,
          'error': 'unreachable',
        },
      ],
    },
  };

  /// The number that the browser shows after the sign-in.
  static const mailCode = '042137';

  /// The mailbox: empty until a test connects it.
  Map<String, dynamic> mail = {
    'configured': true,
    'missing': <String>[],
    'connected': false,
    'ai_available': true,
    'intervals': [15, 30, 60, 180],
  };
  final mailFindings = <Map<String, dynamic>>[];
  String signInPage = 'https://accounts.google.com/o/oauth2/v2/auth?x=1';
  static const connectedMail = {
    'connected': true,
    'access': 'active',
    'email': 'olena@gmail.com',
    'auto_check': true,
    'interval_minutes': 15,
    'ai_consent': false,
    'last_error': '',
    'checked': 25,
    'threats': 1,
    'suspicious': 0,
  };

  /// Changes parts of the assistant answer.
  Map<String, dynamic> chat = {};
  Map<String, dynamic> geminiReport = {
    'ok': true,
    'model': 'gemini-helium',
    'active_provider': 'gemini',
    'input_tokens': 40,
    'output_tokens': 200,
    'checks': [
      for (final id in ['key', 'authorization', 'model', 'generation'])
        {'id': id, 'ok': true, 'latency_ms': 120},
    ],
    'answers': [
      {
        'question': 'Що таке фішинг?',
        'answer': 'Це шахрайство.',
        'latency_ms': 1500,
      },
    ],
    'error': null,
  };

  void _check(String path) {
    final failure = this.failure?.call(path);
    if (failure != null) throw failure;
  }

  @override
  Future<Map<String, dynamic>> getMap(String path) async {
    reads.add(path);
    _check(path);
    if (path.contains('/dashboard/statistics')) {
      return {
        'security_score': 71,
        'total_scans': 7,
        'threats_detected': 2,
        'elevated_scans': 1,
        'safe_scans': 3,
        'unknown_scans': 1,
        'links_checked': 5,
        'messages_checked': 2,
        'activity': [
          for (var day = 1; day <= 7; day++)
            {'date': '2026-12-0$day', 'total': day, 'threats': day ~/ 3},
        ],
      };
    }
    if (path.startsWith('/api/v1/history')) {
      return {
        'items': path.contains('level=high')
            ? <dynamic>[]
            : [
                {
                  'id': 'scan-1',
                  'scan_type': 'url',
                  'risk_score': 12,
                  'risk_category': 'Safe',
                  'target': 'server-entry.example',
                  'created_at': '2026-11-25T10:00:00Z',
                  'indicators': <dynamic>[],
                },
              ],
        'total': path.contains('level=high')
            ? 0
            : path.contains('level=')
            ? 1
            : 4,
      };
    }
    if (path.endsWith('/session')) return {'status': 'ok'};
    if (path.endsWith('/protection')) {
      return {'assistant': aiProvider, 'components': sources};
    }
    if (path.endsWith('/mail/status')) return {...mail};
    if (path.contains('/mail/findings')) return {'items': mailFindings};
    if (path.endsWith('/learning/progress')) {
      return {
        'completed_lessons': ['phishing'],
        'quiz_results': <dynamic>[],
      };
    }
    throw StateError('Unexpected request: $path');
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async {
    posts.add((path, Map<String, dynamic>.from(body)));
    _check(path);
    if (path.endsWith('/assistant/chat')) {
      return {
        'answer': 'Example response from the test API.',
        'provider': 'gemini',
        'ai_generated': true,
        'steps': [
          {'type': 'thought', 'signature': 'c2ln'},
        ],
        ...chat,
      };
    }
    if (path.contains('/assistant/diagnostics')) {
      if (geminiReport['ok'] == true) {
        sources['gemini'] = {
          ...sources['gemini']!,
          'state': 'verified',
          'code': '',
          'verified_at': '2025-11-20T10:05:00Z',
        };
      }
      return geminiReport;
    }
    if (path.contains('/protection/')) return sources[path.split('/')[4]]!;
    if (path.endsWith('/mail/confirm')) {
      if (body['code'] != mailCode) {
        throw apiFailure(path, 400, {'detail': 'x', 'code': 'wrong_code'});
      }
      return mail = {...mail, ...connectedMail, 'confirm': false};
    }
    if (path.endsWith('/learning/progress')) return body;
    if (path.endsWith('/mail/connect')) {
      return {'auth_url': signInPage};
    }
    if (path.endsWith('/mail/check')) {
      return mail = {
        ...mail,
        'last_check_at': DateTime.now().toUtc().toIso8601String(),
      };
    }
    if (path.endsWith('/mail/settings')) return mail = {...mail, ...body};
    if (path.endsWith('/mail/disconnect')) {
      mail = {...mail, 'connected': false};
      return {'revoked': true};
    }
    if (path.endsWith('/explain')) {
      return {
        ...mailFindings.first,
        'ai_report': {
          'summary': 'Це шахрайський лист.',
          'risk_level': 'high',
          'signs': ['Чужий домен'],
          'recommendations': ['Видаліть лист'],
          'model': 'gemini-helium',
        },
      };
    }
    return scanResult;
  }

  @override
  Future<void> delete(String path) async {
    _check(path);
    deleted.add(path);
  }
}

HistoryEntry entry(
  String id, {
  int score = 0,
  String category = 'UNKNOWN',
  ScanKind kind = ScanKind.url,
  String target = 'example.com',
  Duration age = Duration.zero,
}) => HistoryEntry(
  id: id,
  kind: kind,
  score: score,
  category: category,
  findings: const [],
  target: target,
  createdAt: DateTime.now().subtract(age),
);

/// The application with real rules, texts and history but without plugins.
class TestApp {
  TestApp._(this.preferences, this.api, this.history);

  static Future<TestApp> create({
    FakeApi? api,
    List<HistoryEntry> entries = const [],
    Map<String, Object> preferences = const {},
  }) async {
    SharedPreferences.setMockInitialValues(preferences);
    return TestApp._(
      await SharedPreferences.getInstance(),
      api,
      DeviceHistory.inMemory(entries),
    );
  }

  final SharedPreferences preferences;
  final FakeApi? api;
  final DeviceHistory history;
  final secrets = MemorySecretStore();
  final breaches = FakeBreachCheck();
  final notifier = FakeMailNotifier();
  final opened = <Uri>[];

  List<Override> get overrides => [
    sharedPreferencesProvider.overrideWithValue(preferences),
    secretStoreProvider.overrideWithValue(secrets),
    startupDeviceKeyProvider.overrideWithValue(secrets.deviceKey),
    securityEngineProvider.overrideWithValue(engine),
    assistantGuideProvider.overrideWithValue(guide),
    lessonsProvider.overrideWithValue(lessons),
    breachCheckProvider.overrideWithValue(breaches),
    mailNotifierProvider.overrideWithValue(notifier),
    pageOpenerProvider.overrideWithValue((page) async {
      opened.add(page);
      return true;
    }),
    deviceHistoryProvider.overrideWithValue(history),
    if (api != null) ...[
      apiProvider.overrideWithValue(api!),
      serverProvider.overrideWith(_ConfiguredServer.new),
    ],
  ];

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      _lastError = details.toString();
      report?.call(details);
    };
    addTearDown(() => FlutterError.onError = report);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: overrides,
        child: const AiGuardianApp(),
      ),
    );
    await tester.pumpAndSettle();
  }
}

class _ConfiguredServer extends ServerController {
  @override
  ServerSettings build() => const ServerSettings(url: 'http://localhost');
}

void desktopTest(String description, WidgetTesterCallback body) => testWidgets(
  description,
  body,
  variant: TargetPlatformVariant.only(TargetPlatform.windows),
);

/// Opens a screen from the sidebar.
Future<void> open(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).first);
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

String _lastError = '';

/// Fails with the widget that caused a layout or build error.
void expectNoErrors(WidgetTester tester, String place) {
  if (tester.takeException() != null) fail('$place: $_lastError');
}

/// A camera without hardware: a test decides what it sees.
class FakeCamera extends MobileScannerPlatform {
  final codes = StreamController<BarcodeCapture?>.broadcast();
  bool running = false;

  @override
  Stream<BarcodeCapture?> get barcodesStream => codes.stream;
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Widget buildCameraView() => const SizedBox.expand();
  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    running = true;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.unavailable,
      size: Size(1280, 960),
      numberOfCameras: 1,
    );
  }

  @override
  Future<void> stop() async => running = false;
  @override
  Future<void> dispose() async => running = false;

  void see(String? text) =>
      codes.add(BarcodeCapture(barcodes: [Barcode(rawValue: text)]));
}

/// Runs frames for [duration]. For screens with an endless animation, where
/// `pumpAndSettle` would never return.
Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  for (var passed = 0; passed < duration.inMilliseconds; passed += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
