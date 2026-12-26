import 'package:ai_guardian/app/protection.dart';
import 'package:ai_guardian/app/providers.dart';
import 'package:ai_guardian/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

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

  desktopTest('Safe Browsing without a key leads to the steps', (tester) async {
    await start(tester);
    await tapVisible(tester, row(ProtectionSource.safeBrowsing));
    expect(find.text('4.'), findsOneWidget);
    expect(
      find.textContaining('GOOGLE_SAFE_BROWSING_API_KEY=ваш_ключ'),
      findsOneWidget,
    );
    api.sources['safe_browsing'] = {'state': 'verified'};
    await tapVisible(tester, find.text('Перевірити знову'));
    expect(find.text('4.'), findsNothing);
    expect(find.text('Перевірено'), findsWidgets);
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
