import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:ai_guardian/app/conversation.dart';
import 'package:ai_guardian/app/learning_progress.dart';
import 'package:ai_guardian/app/providers.dart';
import 'package:ai_guardian/app/strings.dart';
import 'package:ai_guardian/screens/link_scanner_page.dart';
import 'package:ai_guardian/services/api_client.dart';
import 'package:ai_guardian/services/breach_check.dart';
import 'package:ai_guardian/services/device_history.dart';
import 'package:ai_guardian/services/history_analytics.dart';
import 'package:ai_guardian/services/lessons.dart';
import 'package:ai_guardian/services/password_tools.dart';
import 'package:ai_guardian/services/qr_image.dart';
import 'package:ai_guardian/services/scan_report.dart';
import 'package:ai_guardian/services/scan_service.dart';
import 'package:ai_guardian/services/secret_store.dart';
import 'package:ai_guardian/services/security_engine.dart';
import 'package:ai_guardian/services/settings_file.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a secret that a Mac refuses to delete counts only if it stays',
    () async {
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var exists = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'containsKey') return exists;
        throw PlatformException(code: 'Unexpected security result code');
      });

      await const SystemSecretStore().write('');
      exists = true;
      await expectLater(
        const SystemSecretStore().write(''),
        throwsA(isA<PlatformException>()),
      );
    },
  );

  group('device history', () {
    late Directory folder;
    setUp(
      () async => folder = await Directory.systemTemp.createTemp('guardian'),
    );
    tearDown(() => folder.delete(recursive: true));

    ScanReport report(String url) =>
        ScanReport.fromVerdict(ScanKind.url, engine.analyzeUrl(url));

    test('survives a restart and stores no full address', () async {
      final history = await DeviceHistory.open(folder);
      await history.add(report('https://paypa1.com/login?session=secret'));
      await history.add(report('https://example.com/'));

      final file = File('${folder.path}${Platform.pathSeparator}history.json');
      expect(await file.readAsString(), isNot(contains('secret')));

      final reopened = await DeviceHistory.open(folder);
      expect(reopened.recent(9).map((item) => item.target), [
        'example.com',
        'paypa1.com',
      ]);
      expect(reopened.recent(9).last.findings.first.code, isNotEmpty);
      await reopened.remove(reopened.recent(1).single.id);
      expect((await DeviceHistory.open(folder)).length, 1);
    });

    test('quick checks are saved one after another', () async {
      final history = await DeviceHistory.open(folder);
      await Future.wait([
        for (var i = 0; i < 25; i++) history.add(report('https://s$i.example')),
      ]);
      expect((await DeviceHistory.open(folder)).length, 25);
      expect(folder.listSync().length, 1);
    });

    test('a damaged file is kept aside and a new history starts', () async {
      final file = File('${folder.path}${Platform.pathSeparator}history.json');
      await file.writeAsString('{"scans": [');
      final report = FlutterError.onError;
      var reported = 0;
      FlutterError.onError = (_) => reported++;
      final history = await DeviceHistory.open(folder);
      FlutterError.onError = report;
      expect(history.length, 0);
      expect(reported, 1);
      expect(File('${file.path}.damaged').existsSync(), isTrue);
    });

    group('in a browser', () {
      late SharedPreferences storage;
      setUp(() async {
        SharedPreferences.setMockInitialValues({});
        storage = await SharedPreferences.getInstance();
      });

      test('survives a restart, also with two open tabs', () async {
        final first = await DeviceHistory.inBrowser(storage);
        final second = await DeviceHistory.inBrowser(storage);
        await first.add(report('https://first.example'));
        await Future.wait([
          second.add(report('https://second.example')),
          second.add(report('https://third.example')),
        ]);
        await first.remove(first.recent(1).single.id);

        final reopened = await DeviceHistory.inBrowser(storage);
        expect(reopened.recent(9).map((item) => item.target), [
          'third.example',
          'second.example',
        ]);
        expect(first.length, 2);
      });

      test('a damaged text is kept aside', () async {
        await storage.setString('history', '{"scans": [');
        final reporter = FlutterError.onError;
        FlutterError.onError = (_) {};
        final history = await DeviceHistory.inBrowser(storage);
        FlutterError.onError = reporter;
        await history.add(report('https://new.example'));
        expect((await DeviceHistory.inBrowser(storage)).length, 1);
        expect(storage.getString('history.damaged'), '{"scans": [');
      });
    });

    for (final (name, content) in [
      ('cut off', utf8.encode('{"flutter.dark_theme": false, "flutter.ser')),
      ('filled with zeros', List.filled(512, 0)),
      ('not text', const [0xff, 0xfe, 0x00, 0xc3, 0x28]),
      ('empty', const <int>[]),
      ('something else', utf8.encode('[1, 2]')),
      ('without a value', utf8.encode('{"flutter.dark_theme": null}')),
    ]) {
      test('settings that are $name are kept aside and restored', () async {
        final file = File(
          '${folder.path}${Platform.pathSeparator}shared_preferences.json',
        );
        const good = '{"flutter.dark_theme": false, "flutter.language": "Є"}';
        await file.writeAsString(good);
        await repairSettings(folder);
        expect(await file.readAsString(), good);

        await file.writeAsBytes(content);
        await repairSettings(folder);
        expect(await file.readAsString(), good);
        expect(await File('${file.path}.damaged').readAsBytes(), content);
      });
    }

    test('damaged settings without a usable copy start again', () async {
      final file = File(
        '${folder.path}${Platform.pathSeparator}shared_preferences.json',
      );
      await repairSettings(folder);
      expect(folder.listSync(), isEmpty);

      await file.writeAsString('{"flutter.');
      await File('${file.path}.backup').writeAsString('{');
      await repairSettings(folder);
      expect(file.existsSync(), isFalse);
      expect(File('${file.path}.damaged').readAsStringSync(), '{"flutter.');
    });

    test('old checks are deleted only when a period is set', () async {
      final history = DeviceHistory.inMemory([
        entry('new'),
        entry('old', age: const Duration(days: 40)),
      ]);
      await history.deleteOlderThan(0);
      expect(history.length, 2);
      await history.deleteOlderThan(30);
      expect(history.recent(5).single.id, 'new');
    });

    test('filters, sorts and pages like the server', () {
      final history = DeviceHistory.inMemory([
        for (var i = 0; i < 45; i++)
          entry(
            '$i',
            score: i,
            category: i.isEven ? 'Safe' : 'UNKNOWN',
            target: 'site$i.example',
            age: Duration(hours: i),
          ),
      ]);
      expect(history.find(const HistoryQuery()).items.length, 20);
      expect(history.find(const HistoryQuery(page: 3)).items.length, 5);
      expect(
        history.find(const HistoryQuery(sort: 'oldest')).items.first.id,
        '44',
      );
      expect(
        history.find(const HistoryQuery(sort: 'risk_high')).items.first.score,
        44,
      );
      expect(history.find(const HistoryQuery(period: 'day')).total, 24);
      expect(
        history.find(const HistoryQuery(level: RiskLevel.unknown)).total,
        22,
      );
      expect(history.find(const HistoryQuery(search: 'SITE7')).total, 1);
    });

    test('statistics count levels and calendar days', () {
      final entries = [
        entry('a', score: 90, category: 'Critical'),
        entry('b', score: 25, category: 'Low', kind: ScanKind.email),
        entry('c', score: 18),
        entry('d', category: 'Safe', age: const Duration(days: 20)),
      ];
      final statistics = ScanStatistics.of(entries);
      expect(statistics.total, 4);
      expect(statistics.threats, 1);
      expect(statistics.elevated, 1);
      expect(statistics.unknown, 1);
      expect(statistics.low, 1);
      expect(statistics.links, 3);
      expect(statistics.messages, 1);
      expect(statistics.critical, 1);
      expect(statistics.score, 75);
      final week = HistoryAnalytics.of(entries, days: 7);
      expect(week.steps.length, 7);
      expect(week.steps.last.total, 3);
      expect(week.steps.last.threats, 1);
      expect(ScanStatistics.of(const []).score, isNull);
    });

    test('exported cells cannot run as formulas', () {
      final history = DeviceHistory.inMemory([
        entry('a', target: '=HYPERLINK("x")'),
      ]);
      expect(history.toCsv(), contains("\"'=HYPERLINK(\"\"x\"\")\""));
    });
  });

  group('scan service', () {
    late DeviceHistory history;
    setUp(() => history = DeviceHistory.inMemory());
    ScanService service(ApiClient api) =>
        ScanService(engine: engine, api: api, history: history);

    test('works without a server', () async {
      final api = FakeApi(configured: false);
      final report = await service(api).scanUrl('https://paypa1.com');
      expect(report.engine, ScanEngine.device);
      expect(report.serverProblem, isNull);
      expect(report.estimate, isNotNull);
      expect(api.posts, isEmpty);
      expect(history.length, 1);
    });

    test(
      'a failure to save is reported and does not hide the result',
      () async {
        final reported = <Object>[];
        final previous = FlutterError.onError;
        FlutterError.onError = (details) => reported.add(details.exception);
        addTearDown(() => FlutterError.onError = previous);
        final report = await ScanService(
          engine: engine,
          api: FakeApi(configured: false),
          history: _FailingHistory(),
        ).scanUrl('https://paypa1.com');
        expect(report.score, greaterThan(40));
        expect(reported.single, isA<RangeError>());
      },
    );

    test('invalid input never reaches the server or the history', () async {
      final api = FakeApi();
      await expectLater(
        service(api).scanUrl('ftp://example.com'),
        throwsA(isA<UrlValidationException>()),
      );
      expect(api.posts, isEmpty);
      expect(history.length, 0);
    });

    test('the server can refuse an address with a reason', () async {
      final api = FakeApi()
        ..failure = (path) =>
            apiFailure(path, 422, {'detail': 'x', 'code': 'PRIVATE_ADDRESS'});
      await expectLater(
        service(api).scanUrl('https://inside.example'),
        throwsA(
          isA<UrlValidationException>().having(
            (error) => error.code,
            'code',
            'PRIVATE_ADDRESS',
          ),
        ),
      );
    });

    test('an incomplete server answer is not shown as a verdict', () async {
      final api = FakeApi()..scanResult = {'status': 'ok'};
      final report = await service(api).scanUrl('https://paypa1.com');
      expect(report.engine, ScanEngine.device);
      expect(report.serverProblem, isA<FormatException>());
      expect(report.level, RiskLevel.high);
    });
  });

  group('API client', () {
    late HttpServer server;
    late List<HttpRequest> requests;
    var status = 200;
    var body = '{"status":"ok"}';
    setUp(() async {
      requests = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        requests.add(request);
        request.response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(body)
          ..close();
      });
    });
    tearDown(() => server.close(force: true));

    test('sends the token and reports the connection state', () async {
      await HttpOverrides.runZoned(() async {
        final states = <ApiConnectivity>[];
        final api = ApiClient(
          onConnectivityChanged: states.add,
          settings: ServerSettings(
            url: 'http://127.0.0.1:${server.port}',
            token: 'service-token',
          ),
          deviceKey: 'k' * 43,
        );
        (status, body) = (200, '{"status":"ok"}');
        await checkServer(api);
        expect(
          requests.single.headers.value('authorization'),
          'Bearer service-token',
        );
        expect(requests.single.headers.value('x-mailbox-key'), 'k' * 43);

        status = 401;
        await expectLater(checkServer(api), throwsA(isA<DioException>()));
        // A page that is not this service must not pass as one.
        (status, body) = (200, '["hello"]');
        await expectLater(checkServer(api), throwsFormatException);
        await server.close(force: true);
        await expectLater(checkServer(api), throwsA(isA<DioException>()));
        expect(states, [
          ApiConnectivity.connected,
          ApiConnectivity.unauthorized,
          ApiConnectivity.connected,
          ApiConnectivity.unavailable,
        ]);
        api.close();
      }, createHttpClient: (context) => _RealHttp().createHttpClient(context));
    });

    test('addresses are cleaned and plain HTTP stays local', () {
      expect(
        ServerSettings.normalize(' guardian.example.com/ '),
        'https://guardian.example.com',
      );
      expect(
        ServerSettings.normalize('192.168.1.5:8000'),
        'http://192.168.1.5:8000',
      );
      expect(
        ServerSettings.normalize('http://localhost:8000/'),
        'http://localhost:8000',
      );
      expect(ServerSettings.normalize(''), '');
      for (final bad in [
        'http://guardian.example.com',
        'http://172.32.0.1',
        'ftp://localhost',
        'https://user:pass@example.com',
        'https://',
        'https://example.com/?a=b',
      ]) {
        expect(ServerSettings.normalize(bad), isNull, reason: bad);
      }
    });
  });

  test('an invitation is an address and a token in one line', () {
    final token = '${'t' * 38}-_+/=';
    for (final text in [
      ' aiguardian://guardian.example.com/#$token\n',
      // A whole message, as it is copied from a messenger.
      'Ваше запрошення: Aiguardian://guardian.example.com/#$token. Дякую!',
    ]) {
      final invitation = ServerSettings.invitation(text);
      expect(invitation?.url, 'https://guardian.example.com', reason: text);
      expect(invitation?.token, token);
    }
    for (final other in [
      '',
      'guardian.example.com',
      'https://guardian.example.com/#$token',
      'aiguardian://guardian.example.com/',
      'aiguardian://guardian.example.com/#short',
      'aiguardian:///#$token',
      'aiguardian://user:pass@guardian.example.com/#$token',
    ]) {
      expect(ServerSettings.invitation(other), isNull, reason: other);
    }
  });

  test('a server on the internet is told from one near by', () {
    for (final (url, near) in const [
      ('http://127.0.0.1:8000', true),
      ('http://192.168.1.5:8000', true),
      ('https://guardian.example.com', false),
      ('https://10.example.com', false),
    ]) {
      expect(ServerSettings(url: url).isNear, near, reason: url);
    }
  });

  test('a database that is away is not called a missing service', () {
    const strings = AppStrings(false);
    String reason(Object? answer) =>
        friendlyApiError(apiFailure('/history', 503, answer), strings);
    expect(
      reason({'detail': 'x', 'code': 'database_unavailable'}),
      strings.databaseUnavailable,
    );
    expect(reason({'detail': 'x'}), strings.serviceMisconfigured);
    expect(reason('<html>'), strings.serviceMisconfigured);
  });

  group('state', () {
    test('the token goes to protected storage, not to preferences', () async {
      final app = await TestApp.create();
      final container = ProviderContainer(overrides: app.overrides);
      addTearDown(container.dispose);
      expect(
        container.read(apiConnectivityProvider),
        ApiConnectivity.notConfigured,
      );
      final saved = await container
          .read(serverProvider.notifier)
          .save(const ServerSettings(url: 'https://a.example', token: 'tkn'));
      expect(saved, isTrue);
      expect(app.secrets.token, 'tkn');
      expect(
        app.preferences.getKeys().map(app.preferences.get),
        isNot(contains('tkn')),
      );
      expect(container.read(apiProvider).isConfigured, isTrue);
      expect(container.read(apiConnectivityProvider), ApiConnectivity.unknown);
    });

    test('a locked key store is reported to the person', () async {
      final app = await TestApp.create();
      app.secrets.broken = true;
      final container = ProviderContainer(overrides: app.overrides);
      addTearDown(container.dispose);
      final report = FlutterError.onError;
      FlutterError.onError = (_) {};
      addTearDown(() => FlutterError.onError = report);
      expect(
        await container
            .read(serverProvider.notifier)
            .save(const ServerSettings(url: 'https://a.example', token: 't')),
        isFalse,
      );
      expect(container.read(serverProvider).token, 't');
    });

    test('an answer that comes after clearing is dropped', () async {
      final app = await TestApp.create(api: FakeApi());
      final container = ProviderContainer(overrides: app.overrides);
      addTearDown(container.dispose);
      final chat = container.read(conversationProvider.notifier);
      final sending = chat.send('Question');
      expect(container.read(conversationProvider).waiting, isTrue);
      chat.clear();
      await sending;
      expect(container.read(conversationProvider).messages, isEmpty);
      expect(container.read(conversationProvider).waiting, isFalse);
    });

    test('learning progress is joined with the server', () async {
      final api = FakeApi();
      final app = await TestApp.create(api: api);
      final container = ProviderContainer(overrides: app.overrides);
      addTearDown(container.dispose);
      final progress = container.read(learningProgressProvider.notifier);
      expect(
        await progress.complete('passwords', (correct: 2, total: 2)),
        isNull,
      );
      expect(await progress.synchronize(), isNull);
      expect(
        container.read(learningProgressProvider).keys,
        unorderedEquals(['phishing', 'passwords']),
      );
      expect(
        api.posts.last.$2['completed_lessons'],
        unorderedEquals(['phishing', 'passwords']),
      );
      api.failure = apiFailure;
      expect(
        await progress.complete('qr-safety', (correct: 1, total: 1)),
        isA<DioException>(),
      );
      expect(container.read(learningProgressProvider), contains('qr-safety'));
    });

    test('only a passed test finishes a lesson, the best one counts', () async {
      final api = FakeApi();
      final app = await TestApp.create(
        api: api,
        // Written by version 2.
        preferences: {
          'learning_progress': '{"two-factor": {"correct": 1, "total": 2}}',
        },
      );
      final container = ProviderContainer(overrides: app.overrides);
      addTearDown(container.dispose);
      final progress = container.read(learningProgressProvider.notifier);
      Map<String, LessonProgress> state() =>
          container.read(learningProgressProvider);
      expect(state()['two-factor']!.done, isTrue);

      await progress.complete('passwords', (correct: 1, total: 3));
      expect(state()['passwords']!.done, isFalse);
      expect(api.posts.last.$2['completed_lessons'], ['two-factor']);
      await progress.complete('passwords', (correct: 3, total: 3));
      await progress.complete('passwords', (correct: 0, total: 3));
      final result = state()['passwords']!;
      expect(result.done, isTrue);
      expect(result.best, (correct: 3, total: 3));
      expect(result.last, (correct: 0, total: 3));
      expect(result.attempts, 3);
    });

    test('the level grows with the finished lessons', () async {
      LearningOverview overview(Iterable<Lesson> done, {String? last}) =>
          LearningOverview(lessons, {
            for (final lesson in done)
              lesson.id: const LessonProgress(done: true),
            ?last: const LessonProgress(step: 2),
          }, last);
      expect(overview(const []).level, 'beginner');
      expect(overview(const []).percent, 0);
      expect(overview(const []).averageResult, isNull);
      final beginner = lessons.where((item) => item.level == 'beginner');
      expect(overview(beginner).level, 'intermediate');
      expect(overview(beginner).next!.level, 'intermediate');
      expect(overview(beginner, last: 'ransomware').next!.id, 'ransomware');
      expect(overview(lessons).next, isNull);
      expect(overview(lessons).percent, 100);
    });
  });

  group('passwords', () {
    PasswordIssue firstIssue(String password) =>
        PasswordReview.of(password).findings.first.issue;
    List<PasswordIssue> issues(String password, [String service = '']) => [
      for (final finding in PasswordReview.of(
        password,
        service: service,
      ).findings)
        finding.issue,
    ];

    test('common passwords and their variants are weak', () {
      for (final password in [
        '',
        'password',
        'password123',
        'P@ssw0rd',
        'passw0rd123!',
        'drowssap',
        'qwerty123',
        'йцукен',
        'gfhjkm', // «пароль» with the English layout switched on.
        '111111111111',
        'abcdefghijklmnop',
        'фівапр12',
        'Marina1995',
        'Надія2020!',
        '24.08.1991',
        '24081991',
        'abcabcabcabcabc',
      ]) {
        expect(
          PasswordReview.of(password).strength.index,
          lessThanOrEqualTo(PasswordStrength.weak.index),
          reason: password,
        );
      }
    });

    test('the reason is named', () {
      expect(firstIssue('P@ssw0rd'), PasswordIssue.common);
      expect(firstIssue('passw0rd123!'), PasswordIssue.commonVariant);
      expect(issues('drowssap'), contains(PasswordIssue.reversed));
      expect(issues('йцукенгш'), contains(PasswordIssue.keyboard));
      expect(issues('xkw-24.08.1991'), contains(PasswordIssue.date));
      expect(issues('aaaaaaaaaaaaaa'), contains(PasswordIssue.repeated));
      expect(issues('Marina1995'), contains(PasswordIssue.year));
      expect(PasswordReview.of('Marina1995').findings.first.fragment, 'Marina');
    });

    test('names of services are recognised in every disguise', () {
      for (final (password, service) in [
        ('Instagram2026!', 'Instagram'),
        ('INSTAGRAM', 'Instagram'),
        ('Inst4gr4m!', 'Instagram'),
        ('1nstagrann99', 'Instagram'),
        ('g00gle77', 'Google'),
        ('OLX2025', 'OLX'),
        ('приватбанк1', 'ПриватБанк'),
        ('Monobank2025', 'monobank'),
      ]) {
        final finding = PasswordReview.of(
          password,
        ).findings.firstWhere((item) => item.issue == PasswordIssue.service);
        expect(finding.service, service, reason: password);
      }
      expect(issues('надійний-ліхтар'), isNot(contains(PasswordIssue.service)));
      expect(
        issues('vK7#mQ2x!Lw9@rTz5&Np'),
        isNot(contains(PasswordIssue.service)),
      );
    });

    test('the name of the service itself is the first guess', () {
      expect(
        issues('Instagram2026!', 'Instagram').first,
        PasswordIssue.sameService,
      );
      expect(
        issues('Instagram2026!', 'https://www.instagram.com/accounts').first,
        PasswordIssue.sameService,
      );
      // A site that is on no list.
      expect(issues('MyShop77', 'myshop.com').first, PasswordIssue.sameService);
      expect(
        PasswordReview.of(
          'Instagram2026!',
          service: 'Instagram',
        ).strength.index,
        lessThanOrEqualTo(PasswordStrength.weak.index),
      );
    });

    test('length alone does not make a password strong', () {
      expect(
        PasswordReview.of('qwertyuiopqwertyuiop').score,
        lessThan(PasswordReview.of('k8Rw#p2VqL4m').score),
      );
    });

    test('long unpredictable passwords are strong', () {
      for (final password in [
        'giraffe-compass-frost-umbrella-37',
        'жирафа-компас-іній-парасоля-37',
        'vK7#mQ2x!Lw9@rTz5&Np',
      ]) {
        final review = PasswordReview.of(password);
        expect(review.strength, PasswordStrength.veryStrong, reason: password);
        expect(review.findings, isEmpty, reason: password);
      }
      expect(
        PasswordReview.of('k8Rw#p2VqL4m').strength,
        PasswordStrength.strong,
      );
      expect(PasswordReview.of('😀' * 3).length, 3);
    });

    test('similar passwords are recognised as reuse', () {
      for (final (first, second, likeness) in [
        ('Kalyna2024!', 'Kalyna2024!', PasswordLikeness.same),
        ('Kalyna2024!', 'kalyna2025', PasswordLikeness.variant),
        ('Kalyna2024!', 'K4lyn4#7', PasswordLikeness.variant),
        ('k8Rw#p2VqL4m', 'k8Rw#p2VqL4m99', PasswordLikeness.variant),
        ('k8Rw#p2VqL4m', 'vK7#mQ2x!Lw9', PasswordLikeness.different),
      ]) {
        expect(comparePasswords(first, second), likeness, reason: second);
      }
    });

    test('generated passwords contain every chosen kind of character', () {
      final random = Random(7);
      final seen = <String>{};
      for (var i = 0; i < 200; i++) {
        final symbols = i.isEven;
        final password = PasswordGenerator.generate(
          length: 12 + i % 29,
          symbols: symbols,
          random: random,
        );
        final review = PasswordReview.of(password);
        expect(review.length, 12 + i % 29);
        expect(review.lowercase && review.uppercase && review.digits, isTrue);
        expect(review.symbols, symbols);
        seen.add(password);
      }
      expect(seen.length, 200);
    });
  });

  group('leaked passwords', () {
    // SHA-1 of "password" is 5BAA6 1E4C9B93F3F0682250B6CF8331B7EE68FD8.
    const suffix = '1E4C9B93F3F0682250B6CF8331B7EE68FD8';
    late _Range range;
    late BreachCheck check;

    setUp(() {
      range = _Range();
      check = BreachCheck(client: Dio()..httpClientAdapter = range);
    });

    test('only the beginning of the hash leaves the device', () async {
      range.body = '${'0' * 35}:3\r\n$suffix:9659365\r\n${'F' * 35}:0';
      expect(await check.count('password'), 9659365);
      final request = range.requests.single;
      expect(
        request.uri.toString(),
        'https://api.pwnedpasswords.com/range/5BAA6',
      );
      expect(request.headers['Add-Padding'], 'true');
      expect(request.data, isNull);
      expect('${request.headers}', isNot(contains(suffix)));
    });

    test('a password that is not listed has no leaks', () async {
      range.body = '${'0' * 35}:3\r\n$suffix:0';
      expect(await check.count('password'), 0);
      expect(await check.count('пароль-якого-немає'), 0);
    });

    test('a failure is never reported as "no leaks"', () async {
      range.status = 503;
      await expectLater(check.count('password'), throwsA(isA<DioException>()));
      range
        ..status = 200
        ..body = '<html>Sign in to this Wi-Fi network</html>';
      await expectLater(check.count('password'), throwsFormatException);
      range.body = '';
      await expectLater(check.count('password'), throwsFormatException);
    });
  });

  group('QR images', () {
    test('codes are read from screenshots and photos', () async {
      const link = 'https://example.com/меню?стіл=12';
      expect(await QrImage.decode(await qrPicture(link)), link);
      expect(await QrImage.decode(await qrPicture('Café')), 'Café');
      expect(await QrImage.decode(await qrPicture(link, inverted: true)), link);
      expect(await QrImage.decode(await qrPicture(link, angle: 0.3)), link);
      expect(
        await QrImage.decode(await qrPicture(link, size: 3200, scale: 40)),
        link,
      );
    });

    test('a picture without a code and a broken file are told apart', () async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawPaint(ui.Paint());
      final image = await recorder.endRecording().toImage(80, 80);
      final empty = await image.toByteData(format: ui.ImageByteFormat.png);
      expect(await QrImage.decode(empty!.buffer.asUint8List()), isNull);
      await expectLater(
        QrImage.decode(Uint8List.fromList(utf8.encode('not a picture'))),
        throwsException,
      );
    });
  });

  test('typed addresses get the missing scheme', () {
    expect(
      UrlScannerPage.completeAddress(' example.com/a '),
      'https://example.com/a',
    );
    for (final text in [
      'https://example.com',
      'http://example.com',
      'name@example.com',
      'javascript:alert(1)',
      'not a URL',
      'word',
    ]) {
      expect(UrlScannerPage.completeAddress(text), text);
    }
  });

  test('the guide chooses the same topics as the backend', () {
    final fixture = readJson('test/fixtures/engine_verdicts.json');
    for (final item in fixture['questions'] as List) {
      expect(
        guide.topicFor(item['input'] as String),
        item['topic'],
        reason: item['input'] as String,
      );
    }
    expect(guide.answer('погода завтра', ukrainian: true), isNotEmpty);
  });

  test('Ukrainian plurals and dates are correct', () {
    const strings = AppStrings(true);
    expect([1, 2, 5, 11, 12, 21, 22, 25, 111].map(strings.checks), [
      '1 перевірка',
      '2 перевірки',
      '5 перевірок',
      '11 перевірок',
      '12 перевірок',
      '21 перевірка',
      '22 перевірки',
      '25 перевірок',
      '111 перевірок',
    ]);
    final now = DateTime(2026, 1, 1, 9);
    expect(
      strings.dateTime(DateTime(2026, 1, 1, 0, 5), now: now),
      'Сьогодні, 00:05',
    );
    expect(
      strings.dateTime(DateTime(2025, 12, 31, 23, 59), now: now),
      'Учора, 23:59',
    );
    expect(
      strings.dateTime(DateTime(2025, 3, 8, 14, 5), now: now),
      '8 бер. 2025, 14:05',
    );
  });

  test('every lesson is complete in both languages', () {
    expect(
      lessons.map((lesson) => lesson.id).toSet(),
      hasLength(lessons.length),
    );
    for (final level in Lesson.levels) {
      expect(
        lessons.where((lesson) => lesson.level == level).length,
        greaterThanOrEqualTo(8),
        reason: level,
      );
    }
    for (final lesson in lessons) {
      void check(LocalizedText text) {
        expect(text.uk.trim(), isNotEmpty, reason: lesson.id);
        expect(text.en.trim(), isNotEmpty, reason: lesson.id);
        expect(text.uk, isNot(matches('[ыэъёЫЭЪЁ]')), reason: lesson.id);
      }

      check(lesson.title);
      check(lesson.summary);
      expect(lesson.goals, hasLength(3));
      expect(lesson.sections.length, greaterThanOrEqualTo(3));
      expect(lesson.sections.where((s) => s.example != null), isNotEmpty);
      expect(lesson.diagram.length, greaterThanOrEqualTo(3));
      expect(lesson.walkthrough.steps.length, greaterThanOrEqualTo(4));
      expect(lesson.control, hasLength(2));
      expect(lesson.quiz.length, greaterThanOrEqualTo(3));
      expect(lesson.takeaways, hasLength(3));
      for (final section in lesson.sections) {
        check(section.title);
        check(section.text);
        expect(section.text.uk, isNot(section.text.en));
      }
      final solution = lesson.practice.solution;
      expect(solution, isNotEmpty, reason: lesson.id);
      expect(solution.length, lessThan(lesson.practice.options.length));
      for (final option in lesson.practice.options) {
        check(option.why);
      }
      for (final question in lesson.quiz) {
        expect(question.answer, lessThan(question.options.length));
        expect(question.options.map((o) => o.uk).toSet(), hasLength(3));
        expect(question.why.uk, isNot(question.why.en));
      }
    }
  });
}

/// Undoes the block on network access that the test framework installs.
class _RealHttp extends HttpOverrides {}

class _FailingHistory extends Fake implements DeviceHistory {
  @override
  Future<void> add(ScanReport report) async => throw RangeError('test');
}

/// The service with the leaked passwords.
class _Range implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  String body = '';
  int status = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(body, status);
  }

  @override
  void close({bool force = false}) {}
}
