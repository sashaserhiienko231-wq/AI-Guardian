import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_guardian/app/design_system.dart';
import 'package:ai_guardian/app/protection.dart';
import 'package:ai_guardian/app/providers.dart';
import 'package:ai_guardian/app/strings.dart';
import 'package:ai_guardian/services/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// A server that takes its time for a check.
class _SlowApi extends FakeApi {
  final answer = Completer<void>();

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async {
    final result = await super.post(path, body, timeout: timeout);
    if (path.contains('/protection/')) await answer.future;
    return result;
  }
}

/// A server on the internet that sleeps between requests.
class _DistantApi extends FakeApi {
  _DistantApi({this.isNear = false});

  @override
  final bool isNear;
  Completer<void>? waking;

  @override
  Future<Map<String, dynamic>> getMap(String path) async {
    await waking?.future;
    return super.getMap(path);
  }

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async {
    await waking?.future;
    return super.post(path, body, timeout: timeout);
  }
}

void main() {
  late FakeApi api;
  setUp(() => api = FakeApi());

  Finder row(ProtectionSource source) => find.byKey(ValueKey(source));
  void expectState(ProtectionSource source, String label) => expect(
    find.descendant(of: row(source), matching: find.text(label)),
    findsOneWidget,
    reason: '$source',
  );

  Future<TestApp> start(WidgetTester tester, {bool server = true}) async {
    final app = await TestApp.create(api: server ? api : null);
    await app.pump(tester);
    return app;
  }

  desktopTest('every source shows what its own test has found', (tester) async {
    await start(tester);
    expectState(ProtectionSource.rules, 'Готово');
    expectState(ProtectionSource.server, 'Підключено');
    expectState(ProtectionSource.gemini, 'Підключено');
    expectState(ProtectionSource.gmail, 'Потрібна авторизація');
    expectState(ProtectionSource.dns, 'Готово');
    expectState(ProtectionSource.safeBrowsing, 'Не налаштовано');
    expectState(ProtectionSource.blocklist, 'Готово');
    expect(find.textContaining('оновлено 20'), findsOneWidget);
  });

  for (final (answer, label) in const [
    ('verified', 'Перевірено'),
    ('unavailable', 'Тимчасово недоступно'),
    ('error', 'Помилка підключення'),
    ('stale', 'Застарів'),
    ('checking', 'Перевіряємо…'),
    ('a word from the future', 'Помилка підключення'),
  ]) {
    desktopTest('the answer "$answer" is shown as "$label"', (tester) async {
      api.sources['dns'] = {'state': answer};
      await start(tester);
      expectState(ProtectionSource.dns, label);
    });
  }

  desktopTest('without a server only the rules are ready', (tester) async {
    await start(tester, server: false);
    expectState(ProtectionSource.rules, 'Готово');
    for (final source in ProtectionSource.values.skip(1)) {
      expectState(source, 'Не налаштовано');
    }
    await tapVisible(tester, row(ProtectionSource.dns));
    expect(find.textContaining('лише з сервером'), findsOneWidget);
    await tester.tap(find.text('Налаштування сервера'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('server-address')), findsOneWidget);
  });

  desktopTest('a lost connection takes back every earlier success', (
    tester,
  ) async {
    await start(tester);
    api.failure = apiFailure;
    // The panel notices it by itself.
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await tester.pumpAndSettle();
    expectState(ProtectionSource.rules, 'Готово');
    for (final source in ProtectionSource.values.skip(1)) {
      expectState(source, 'Тимчасово недоступно');
    }
    await tapVisible(tester, row(ProtectionSource.server));
    expect(find.textContaining('сам цей пристрій'), findsOneWidget);
    await tester.tap(find.byTooltip('Закрити'));
    await tester.pumpAndSettle();

    api.failure = null;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expectState(ProtectionSource.server, 'Підключено');
    expectState(ProtectionSource.dns, 'Готово');
  });

  desktopTest('a distant server is not woken every few minutes', (
    tester,
  ) async {
    api = _DistantApi();
    await start(tester);
    int asked() => api.reads.where((path) => path.endsWith('/session')).length;
    final before = asked();
    await tester.pump(const Duration(minutes: 29));
    await tester.pumpAndSettle();
    expect(asked(), before);
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(asked(), before + 1);
  });

  for (final (status, label, reason) in const [
    (401, 'Потрібна авторизація', 'не прийняв токен'),
    (500, 'Помилка підключення', 'Сервер'),
    (404, 'Помилка підключення', 'не сервер AI Guardian'),
  ]) {
    desktopTest('a server that answers $status is not called connected', (
      tester,
    ) async {
      api.failure = (path) => apiFailure(path, status);
      await start(tester);
      expectState(ProtectionSource.server, label);
      await tapVisible(tester, row(ProtectionSource.server));
      expect(find.textContaining(reason), findsWidgets);
    });
  }

  desktopTest('an older server cannot vouch for its sources', (tester) async {
    api.failure = (path) =>
        path.endsWith('/protection') ? apiFailure(path, 404) : null;
    await start(tester);
    expectState(ProtectionSource.server, 'Підключено');
    expectState(ProtectionSource.dns, 'Тимчасово недоступно');
    await tapVisible(tester, row(ProtectionSource.dns));
    expect(find.textContaining('Сервер старіший'), findsOneWidget);
  });

  desktopTest('Gemini is verified only after real answers', (tester) async {
    await start(tester);
    await tapVisible(tester, row(ProtectionSource.gemini));
    expect(find.textContaining('Google прийняв ключ'), findsOneWidget);
    await tapVisible(tester, find.text('Перевірити знову'));
    expect(api.posts.last.$1, '/api/v1/protection/gemini/check');
    expect(find.text('Перевірено'), findsNothing);

    await tapVisible(tester, find.text('Поставити 5 справжніх запитань'));
    expect(api.posts.last.$1, contains('/assistant/diagnostics'));
    expect(find.text('Перевірено'), findsWidgets);
    expect(find.textContaining('Остання відповідь'), findsOneWidget);
    expect(find.textContaining('Google прийняв ключ'), findsNothing);
  });

  desktopTest('the reason of a Gemini failure is explained', (tester) async {
    api.sources['gemini'] = {'state': 'error', 'code': 'invalid_key'};
    await start(tester);
    expectState(ProtectionSource.gemini, 'Помилка підключення');
    await tapVisible(tester, row(ProtectionSource.gemini));
    expect(find.textContaining('відхилив API-ключ'), findsOneWidget);
    expect(find.textContaining('GEMINI_API_KEY=ваш_ключ'), findsOneWidget);
  });

  desktopTest('Safe Browsing works as soon as the server has a key', (
    tester,
  ) async {
    await start(tester);
    await tapVisible(tester, row(ProtectionSource.safeBrowsing));
    expect(find.text('4.'), findsOneWidget);
    expect(
      find.textContaining('GOOGLE_SAFE_BROWSING_API_KEY=ваш_ключ'),
      findsOneWidget,
    );
    expect(find.text('API-ключ не налаштовано'), findsNothing);
    // The state stays the same, and still every press has an answer.
    for (var press = 1; press <= 2; press++) {
      await tapVisible(tester, find.text('Перевірити знову'));
      expect(api.posts.length, press);
      expect(api.posts.last.$1, '/api/v1/protection/safe_browsing/check');
      expect(find.text('API-ключ не налаштовано'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d\d:\d\d:\d\d$')), findsOneWidget);
    }
    api.sources['safe_browsing'] = FakeApi.safeBrowsing('connected', http: 200);
    await tapVisible(tester, find.text('Перевірити знову'));
    expect(find.text('Google Safe Browsing підключено'), findsOneWidget);
    expect(find.text('4.'), findsNothing);
    await tester.tap(find.byTooltip('Закрити'));
    await tester.pumpAndSettle();
    expectState(ProtectionSource.safeBrowsing, 'Підключено');
    expect(find.text('API v5 · 184 мс'), findsOneWidget);
  });

  for (final (state, code, http, reason, result, shown) in const [
    (
      'error',
      'invalid_key',
      400,
      'API_KEY_INVALID',
      'Помилка авторизації Google API',
      'HTTP 400 · API_KEY_INVALID',
    ),
    (
      'error',
      'permission_denied',
      403,
      'API_KEY_SERVICE_BLOCKED',
      'Помилка авторизації Google API',
      'HTTP 403 · API_KEY_SERVICE_BLOCKED',
    ),
    (
      'error',
      'api_disabled',
      403,
      'SERVICE_DISABLED',
      'Safe Browsing API не ввімкнено',
      'HTTP 403 · SERVICE_DISABLED',
    ),
    (
      'unavailable',
      'limit',
      429,
      'RESOURCE_EXHAUSTED',
      'Перевищено ліміт запитів',
      'HTTP 429 · RESOURCE_EXHAUSTED',
    ),
    (
      'unavailable',
      'unreachable',
      null,
      '',
      'Google Safe Browsing тимчасово недоступний',
      'unreachable',
    ),
    (
      'unavailable',
      'google_down',
      503,
      'UNAVAILABLE',
      'Google Safe Browsing тимчасово недоступний',
      'HTTP 503 · UNAVAILABLE',
    ),
    (
      'error',
      'unexpected_answer',
      200,
      '',
      'Google дав неочікувану відповідь',
      'HTTP 200 · unexpected_answer',
    ),
    (
      'error',
      'test_page_not_listed',
      200,
      '',
      'Google дав неочікувану відповідь',
      'HTTP 200 · test_page_not_listed',
    ),
  ]) {
    desktopTest(
      'Safe Browsing explains "$code" on the card and in its details',
      (tester) async {
        api.sources['safe_browsing'] = FakeApi.safeBrowsing(
          state,
          code: code,
          http: http,
          reason: reason,
        );
        await start(tester);
        final card = row(ProtectionSource.safeBrowsing);
        expect(
          find.descendant(of: card, matching: find.text(result)),
          findsOneWidget,
        );
        await tapVisible(
          tester,
          find.descendant(
            of: card,
            matching: find.byTooltip('Перевірити знову'),
          ),
        );
        expect(find.text('$result · $shown'), findsOneWidget);
        await tapVisible(tester, card);
        await tapVisible(tester, find.text('Перевірити знову'));
        expect(find.text(result), findsNWidgets(2), reason: 'card and details');
        expect(
          find.textContaining(RegExp(':\\d\\d · $shown\$')),
          findsOneWidget,
        );
        // Something to do is said for every failure, not only for the internet.
        expect(
          find.textContaining('Перевірте інтернет'),
          code == 'unreachable' ? findsOneWidget : findsNothing,
        );
        expect(api.posts.length, 2);
      },
    );
  }

  desktopTest('the card of Safe Browsing checks and leads to the setup', (
    tester,
  ) async {
    await start(tester);
    final card = row(ProtectionSource.safeBrowsing);
    Finder button(String name) =>
        find.descendant(of: card, matching: find.byTooltip(name));
    api.sources['safe_browsing'] = FakeApi.safeBrowsing('connected', http: 200);
    await tapVisible(tester, button('Перевірити знову'));
    expect(api.posts.single.$1, '/api/v1/protection/safe_browsing/check');
    expect(find.text('Google Safe Browsing підключено'), findsOneWidget);
    expectState(ProtectionSource.safeBrowsing, 'Підключено');

    // The steps are there although everything works.
    await tapVisible(tester, button('Налаштувати ключ'));
    expect(find.text('4.'), findsOneWidget);
    expect(find.text('Налаштувати ключ'), findsNothing);
    await tester.tap(find.byTooltip('Закрити'));
    await tester.pumpAndSettle();
    await tapVisible(tester, card);
    expect(find.text('4.'), findsNothing);
    await tapVisible(tester, find.text('Налаштувати ключ'));
    expect(find.text('4.'), findsOneWidget);
    // The other cards have no buttons of their own.
    expect(find.byTooltip('Перевірити знову'), findsOneWidget);
  });

  desktopTest('a second press during a check sends nothing', (tester) async {
    final slow = _SlowApi();
    final app = await TestApp.create(api: slow);
    await app.pump(tester);
    final card = find.descendant(
      of: row(ProtectionSource.safeBrowsing),
      matching: find.byTooltip('Перевірити знову'),
    );
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pump();
    expectState(ProtectionSource.safeBrowsing, 'Перевіряємо…');
    await tester.tap(card, warnIfMissed: false);
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.byTooltip('Закрити'), findsNothing, reason: 'nothing opens');
    // Also not from the details of the same source.
    await tester.ensureVisible(row(ProtectionSource.safeBrowsing));
    await tester.pump();
    await tester.tap(row(ProtectionSource.safeBrowsing));
    await pumpFor(tester, const Duration(seconds: 1));
    final button = find.widgetWithText(SecondaryButton, 'Перевірити знову');
    expect(tester.widget<SecondaryButton>(button).busy, isTrue);
    expect(
      find.descendant(
        of: button,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    await tester.tap(button, warnIfMissed: false);
    await tester.pump();
    expect(slow.posts.length, 1);

    slow.sources['safe_browsing'] = FakeApi.safeBrowsing(
      'connected',
      http: 200,
    );
    slow.answer.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<SecondaryButton>(button).busy, isFalse);
    expect(find.text('Підключено'), findsWidgets);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(slow.posts.length, 2);
  });

  desktopTest('the way to Google is shown step by step', (tester) async {
    Finder fact(String name, String value) => find.byWidgetPredicate(
      (widget) =>
          widget is FactRow &&
          widget.label == name &&
          widget.value.contains(value),
      description: '$name: $value',
    );
    api.sources['safe_browsing'] = FakeApi.safeBrowsing(
      'connected',
      http: 200,
      success: '2025-11-20T10:00:00Z',
      error: {
        'at': '2025-11-19T10:00:00Z',
        'code': 'invalid_key',
        'http_status': 400,
        'reason': 'API_KEY_INVALID',
      },
    );
    await start(tester);
    await tapVisible(tester, row(ProtectionSource.safeBrowsing));
    for (final (name, value) in const [
      ('Сервер', 'Підключено · http://localhost'),
      ('Ключ на сервері', 'знайдено'),
      ('Версія API', 'v5'),
      ('Запит до Google', 'надіслано'),
      ('Відповідь Google', 'HTTP 200 · 184 мс'),
      ('Остання успішна перевірка', '20 лист. 2025'),
      (
        'Остання помилка',
        ' · Помилка авторизації Google API · HTTP 400 · API_KEY_INVALID',
      ),
    ]) {
      expect(fact(name, value), findsOneWidget, reason: name);
    }

    api.sources['safe_browsing'] = FakeApi.safeBrowsing(
      'unavailable',
      code: 'unreachable',
      sent: false,
    );
    await tapVisible(tester, find.text('Перевірити знову'));
    expect(fact('Запит до Google', 'не надіслано'), findsOneWidget);
    expect(fact('Відповідь Google', 'немає'), findsOneWidget);
    expect(fact('Остання помилка', ''), findsNothing);

    // The server itself is the broken step.
    api.failure = apiFailure;
    await tapVisible(tester, find.text('Перевірити знову'));
    expect(fact('Сервер', 'Тимчасово недоступно'), findsOneWidget);
    expect(fact('Версія API', ''), findsNothing);
  });

  desktopTest('a server without the diagnosis still shows the state', (
    tester,
  ) async {
    api.sources['safe_browsing'] = {
      'state': 'verified',
      'code': '',
      'checked_at': '2025-11-20T10:00:00Z',
    };
    await start(tester);
    expectState(ProtectionSource.safeBrowsing, 'Перевірено');
    await tapVisible(tester, row(ProtectionSource.safeBrowsing));
    expect(find.text('Версія API'), findsNothing);
    await tapVisible(tester, find.text('Перевірити знову'));
    expect(find.text('Google Safe Browsing підключено'), findsOneWidget);
  });

  desktopTest('the result stays in view in a low window', (tester) async {
    final app = await TestApp.create(api: api);
    await app.pump(tester, size: const Size(1100, 480));
    await tapVisible(tester, row(ProtectionSource.safeBrowsing));
    await tapVisible(tester, find.text('Перевірити знову'));
    // Without scrolling both can be pressed or read.
    expect(find.text('API-ключ не налаштовано').hitTestable(), findsOneWidget);
    expect(find.text('Перевірити знову').hitTestable(), findsOneWidget);
  });

  desktopTest('every other source answers a press too', (tester) async {
    await start(tester);
    for (final (source, result) in const [
      (ProtectionSource.rules, 'Правила на пристрої: Готово'),
      (ProtectionSource.server, 'Сервер: Підключено'),
      (ProtectionSource.dns, 'Перевірка DNS: Готово'),
      (ProtectionSource.blocklist, 'Список блокування: Готово'),
      (ProtectionSource.gemini, 'Gemini API: Підключено'),
    ]) {
      await tapVisible(tester, row(source));
      expect(find.text(result), findsNothing);
      await tapVisible(tester, find.text('Перевірити знову'));
      expect(find.text(result), findsOneWidget);
      await tester.tap(find.byTooltip('Закрити'));
      await tester.pumpAndSettle();
    }
  });

  desktopTest('the blocklist names its sources, dates and failures', (
    tester,
  ) async {
    await start(tester);
    await tapVisible(tester, row(ProtectionSource.blocklist));
    expect(find.textContaining('147\u00a0678'), findsOneWidget);
    expect(find.text('CERT Polska'), findsOneWidget);
    expect(find.textContaining('129\u00a0882, оновлено 20'), findsOneWidget);
    expect(
      find.textContaining(RegExp('застарів; джерело не відповідає')),
      findsOneWidget,
    );
  });

  test(
    'no missing setting asks for a restart: the server reads them again',
    () {
      for (final uk in [true, false]) {
        final strings = AppStrings(uk);
        final steps = [
          for (final source in ProtectionSource.values)
            ...strings.sourceSetup(source, needsServer: false),
          strings.aiError('not_configured')!,
        ];
        expect(steps.where((step) => step.contains('.env')), hasLength(4));
        expect(steps.join(), isNot(matches(RegExp('restart|перезапуст'))));
      }
    },
  );

  desktopTest('a test that could not start is no result', (tester) async {
    await start(tester);
    await tapVisible(tester, row(ProtectionSource.dns));
    api.failure = (path) =>
        path.endsWith('/check') ? apiFailure(path, 429) : null;
    await tapVisible(tester, find.text('Перевірити знову'));
    expect(find.textContaining('Забагато запитів'), findsOneWidget);
  });

  for (final source in [ProtectionSource.dns, ProtectionSource.gmail]) {
    desktopTest('a repeated check of $source without a connection takes back '
        'its earlier success', (tester) async {
      api.mail = {
        ...api.mail,
        ...FakeApi.connectedMail,
        'auto_check': false,
        'last_check_at': '2026-12-26T10:00:00Z',
      };
      await start(tester);
      await tapVisible(tester, row(source));
      api.failure = apiFailure;
      await tapVisible(tester, find.text('Перевірити знову'));
      await tester.tap(find.byTooltip('Закрити'));
      await tester.pumpAndSettle();
      expectState(source, 'Тимчасово недоступно');
      expectState(ProtectionSource.server, 'Тимчасово недоступно');
    });
  }

  desktopTest('the state of Gmail follows its last check', (tester) async {
    for (final (changes, label) in const [
      ({'last_check_at': '2026-12-26T10:00:00Z'}, 'Підключено'),
      ({'last_error': 'google_unreachable'}, 'Тимчасово недоступно'),
      ({'last_error': 'check_failed'}, 'Помилка підключення'),
      ({'access': 'expired'}, 'Потрібна авторизація'),
      ({'configured': false}, 'Не налаштовано'),
    ]) {
      api.mail = {
        ...api.mail,
        'configured': true,
        ...FakeApi.connectedMail,
        // Not due, so that the application does not ask for a check itself.
        'auto_check': false,
        ...changes,
      };
      await start(tester);
      expectState(ProtectionSource.gmail, label);
    }
  });

  test('a request that gets lost takes back every success at once', () async {
    var reachable = true;
    var tests = 0;
    // The client itself has to notice the loss, so the server is a real one.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final path = request.uri.path;
      if (path.endsWith('/session')) tests++;
      if (!reachable) {
        final socket = await request.response.detachSocket(writeHeaders: false);
        return socket.destroy();
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(await api.getMap(path)))
        ..close();
    });
    final blocked = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = blocked);

    final url = 'http://127.0.0.1:${server.port}';
    final app = await TestApp.create(preferences: {serverUrlKey: url});
    final container = ProviderContainer(overrides: app.overrides);
    addTearDown(container.dispose);
    final shown = <String>[];
    var last = '';
    container.listen(protectionProvider, (_, sources) {
      final now = [
        for (final source in [ProtectionSource.server, ProtectionSource.dns])
          sources[source]!.state.name,
      ].join(', ');
      if (now != last) shown.add(last = now);
    }, fireImmediately: true);
    Future<void> expectShown(List<String> states, {required int after}) async {
      while (shown.length < states.length) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      // Time for a test too many.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(shown, states);
      expect(tests, after);
      shown.clear();
    }

    const works = ['checking, checking', 'connected, ready'];
    await expectShown(works, after: 1);

    reachable = false;
    Future<void> request() =>
        container.read(apiProvider).getMap('/api/v1/mail/status');
    await expectLater(request(), throwsA(isA<DioException>()));
    await expectShown([works.first, 'unavailable, unavailable'], after: 2);
    await expectLater(request(), throwsA(isA<DioException>()));
    await expectShown([], after: 2);

    reachable = true;
    await request();
    await expectShown(works, after: 3);

    // Another server has not proved anything yet.
    await container
        .read(serverProvider.notifier)
        .save(ServerSettings(url: '$url/other'));
    await expectShown(works, after: 4);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('rules that find nothing are not ready', () {
    expect(
      engine.analyzeUrl('https://paypal-login7.top/').score,
      greaterThan(39),
    );
    expect(engine.analyzeUrl('https://example.com/').score, 0);
  });

  test('only addresses of this device count as this device', () {
    for (final (url, expected) in const [
      ('http://127.0.0.1:8000', true),
      ('http://localhost:8000', true),
      ('http://192.168.0.10:8000', false),
      ('https://guardian.example', false),
      ('https://127.example.com', false),
    ]) {
      expect(ServerSettings(url: url).isThisDevice, expected, reason: url);
    }
  });

  for (final near in [false, true]) {
    desktopTest('a long wait for a ${near ? 'near' : 'distant'} server', (
      tester,
    ) async {
      final server = api = _DistantApi(isNear: near);
      await start(tester);
      final hint = find.textContaining('може тривати до хвилини');
      Future<void> expectHint() async {
        await pumpFor(tester, const Duration(seconds: 3));
        expect(hint, findsNothing, reason: 'most answers come sooner');
        await pumpFor(tester, const Duration(seconds: 2));
        expect(hint, near ? findsNothing : findsOneWidget);
        server.waking!.complete();
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
        server.waking = null;
      }

      await open(tester, 'Налаштування');
      server.waking = Completer();
      final again = find.byTooltip('Перевірити з’єднання');
      await tester.ensureVisible(again);
      await tester.tap(again);
      await expectHint();

      await open(tester, 'Сканер посилань');
      server.waking = Completer();
      await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
      await tester.tap(find.text('Перевірити адресу'));
      await expectHint();
    });
  }

  desktopTest('an invitation fills in the address and the token', (
    tester,
  ) async {
    final app = await start(tester);
    await open(tester, 'Налаштування');
    TextField field(String key) =>
        tester.widget<TextField>(find.byKey(Key(key)));
    await tester.enterText(
      find.byKey(const Key('server-address')),
      'aiguardian://guardian.example.com/#${'t' * 43}',
    );
    await tester.pumpAndSettle();
    expect(
      field('server-address').controller!.text,
      'https://guardian.example.com',
      reason: 'the token is not left visible',
    );
    expect(field('server-token').controller!.text, 't' * 43);
    expect(field('server-token').obscureText, isTrue);

    await tapVisible(tester, find.text('Зберегти й перевірити'));
    expect(find.text('Сервер прийняв підключення.'), findsOneWidget);
    expect(app.secrets.token, 't' * 43);
    expect(
      app.preferences.getString('server_url'),
      'https://guardian.example.com',
    );
    // The next step is offered where the person is.
    await tapVisible(
      tester,
      find.descendant(
        of: find.byType(NotificationCard),
        matching: find.text('Підключити Gmail'),
      ),
    );
    expect(find.text('Захист Gmail'), findsOneWidget);
  });

  desktopTest('an invitation typed by hand keeps the end of its token', (
    tester,
  ) async {
    final app = await start(tester);
    await open(tester, 'Налаштування');
    final field = find.byKey(const Key('server-address'));
    String address() => tester.widget<TextField>(field).controller!.text;
    await tester.enterText(field, '');
    for (final letter in 'aiguardian://typed.example.com/#${'n' * 43}'.split(
      '',
    )) {
      await tester.enterText(field, address() + letter);
    }
    await tapVisible(tester, find.text('Зберегти й перевірити'));
    expect(address(), 'https://typed.example.com');
    expect(app.secrets.token, 'n' * 43);
    expect(
      app.preferences.getString('server_url'),
      'https://typed.example.com',
    );
  });

  desktopTest('a person can delete everything of theirs from the server', (
    tester,
  ) async {
    final app = await start(tester);
    await open(tester, 'Налаштування');
    Future<void> delete() async {
      await tapVisible(tester, find.text('Видалити мої дані'));
      expect(find.textContaining('прогрес навчання'), findsOneWidget);
      await tester.tap(find.text('Видалити мої дані').last);
      await tester.pumpAndSettle();
    }

    api.failure = (path) => path.endsWith('/me') ? apiFailure(path) : null;
    await delete();
    expect(find.textContaining('Немає зв’язку'), findsOneWidget);
    expect(find.text('Від’єднати'), findsOneWidget, reason: 'still connected');

    api
      ..failure = null
      ..deletion = {'revoked': false};
    await delete();
    expect(api.deleted, ['/api/v1/me']);
    expect(
      find.textContaining('Ваші дані на сервері видалено'),
      findsOneWidget,
    );
    expect(find.textContaining('myaccount.google.com'), findsOneWidget);
    expect(app.preferences.getString('server_url'), '');
    expect(find.text('Від’єднати'), findsNothing);
  });

  desktopTest('the personal key can be taken to the second device', (
    tester,
  ) async {
    final app = await start(tester);
    await open(tester, 'Налаштування');
    await tapVisible(tester, find.text('Для мого другого пристрою'));
    final field = find.byKey(const Key('personal-key'));
    expect(tester.widget<TextField>(field).obscureText, isTrue);

    await tester.enterText(field, 'too short');
    await tapVisible(tester, find.text('Зберегти й перевірити'));
    expect(find.textContaining('Вставте повний ключ'), findsOneWidget);
    expect(app.secrets.deviceKey, 'k' * 43);

    await tester.enterText(field, 'n' * 43);
    app.secrets.broken = true;
    await tapVisible(tester, find.text('Зберегти й перевірити'));
    expect(find.textContaining('ключ не змінено'), findsOneWidget);

    app.secrets.broken = false;
    await tapVisible(tester, find.text('Зберегти й перевірити'));
    expect(app.secrets.deviceKey, 'n' * 43);
  });

  for (final size in const [Size(360, 640), Size(740, 360)]) {
    testWidgets('every explanation fits a phone $size', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final app = await TestApp.create(api: api);
      await app.pump(tester, size: size);
      for (final source in ProtectionSource.values) {
        await tapVisible(tester, row(source));
        expectNoErrors(tester, '$source');
        await tester.tap(find.byTooltip('Закрити'));
        await tester.pumpAndSettle();
      }
    });
  }

  test('a new key is long and never repeats', () {
    expect(DeviceKeyController.isUsable('k' * 31), isFalse);
    expect(DeviceKeyController.isUsable('${'k' * 40}\n'), isFalse);
  });
}
