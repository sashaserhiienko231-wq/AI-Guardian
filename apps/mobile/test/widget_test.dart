import 'package:ai_guardian/app/app_shell.dart';
import 'package:ai_guardian/app/design_system.dart';
import 'package:ai_guardian/services/lessons.dart';
import 'package:ai_guardian/services/scan_report.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'support.dart';

const desktopSizes = [
  Size(900, 700),
  Size(1280, 720),
  Size(1366, 768),
  Size(1600, 900),
  Size(1920, 1080),
  Size(2560, 1440),
];

/// A clipboard that, like the one of Android, is unreadable in the background.
class FakeClipboard {
  FakeClipboard(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          text = (call.arguments as Map)['text'] as String?;
        }
        if (call.method != 'Clipboard.getData') return null;
        if (busy) throw PlatformException(code: 'Clipboard error');
        final readable =
            !hiddenInBackground ||
            tester.binding.lifecycleState == AppLifecycleState.resumed;
        return readable && text != null ? {'text': text} : null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  String? text;
  bool busy = false;
  bool hiddenInBackground = false;
}

void main() {
  group('with a server', () {
    late FakeApi api;
    setUp(() => api = FakeApi());

    desktopTest('dashboard displays values returned by the API', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);

      expect(find.text('Оцінка безпеки'), findsOneWidget);
      expect(find.text('71/100'), findsOneWidget);
      expect(find.text('7 перевірок'), findsWidgets);
      expect(find.text('server-entry.example'), findsOneWidget);
      expect(find.text('2 перевірки з високим ризиком'), findsOneWidget);
      expect(find.bySemanticsLabel('Огляд'), findsWidgets);
      expect(find.byType(PageHeading), findsOneWidget);
    });

    Finder metric(String label, int value) => find.descendant(
      of: find.widgetWithText(MetricCard, label),
      matching: find.text('$value'),
    );

    desktopTest('dashboard adds up real figures of every part', (tester) async {
      api.mail.addAll(FakeApi.connectedMail);
      final app = await TestApp.create(
        api: api,
        preferences: {'password_checks': 4},
      );
      await app.pump(tester);

      expect(metric('Перевірено посилань', 5), findsOneWidget);
      // 2 in the history of the server and 25 read by the Gmail protection.
      expect(metric('Перевірено листів', 27), findsOneWidget);
      expect(metric('Перевірено паролів', 4), findsOneWidget);
      expect(metric('Високий ризик', 3), findsOneWidget);
      expect(find.text('Небезпечних листів у вашій пошті: 1'), findsOneWidget);
      expect(
        find.text('Пройдено уроків: 0 з ${lessons.length}'),
        findsOneWidget,
      );
    });

    desktopTest('settings show the last connection and why it fails now', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Налаштування');
      expect(
        find.textContaining('Останнє з’єднання: Сьогодні'),
        findsOneWidget,
      );
      expect(find.textContaining('Причина:'), findsNothing);

      api.failure = (path) => apiFailure(path, 401);
      await tapVisible(tester, find.byTooltip('Перевірити з’єднання'));
      expect(
        find.textContaining('Причина: Сервер не прийняв токен доступу'),
        findsOneWidget,
      );
      expect(find.text('Сервер відхилив токен'), findsOneWidget);
      expect(find.text('Сервер недоступний'), findsNothing);
      expect(
        find.textContaining('Останнє з’єднання: Сьогодні'),
        findsOneWidget,
      );
    });

    desktopTest('an invitation replaces the old address it is pasted into', (
      tester,
    ) async {
      FakeClipboard(tester).text = 'aiguardian://new.example.com/#${'n' * 43}';
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Налаштування');
      final address = find.byKey(const Key('server-address'));
      TextEditingController controller(Finder field) =>
          tester.widget<TextField>(field).controller!;
      final token = controller(find.byKey(const Key('server-token')));
      const old = 'http://127.0.0.1:8000';
      for (final selection in const [
        TextSelection(baseOffset: 0, extentOffset: old.length),
        TextSelection(baseOffset: 7, extentOffset: 10),
        TextSelection.collapsed(offset: 0),
        TextSelection.collapsed(offset: 10),
        TextSelection.collapsed(offset: old.length),
      ]) {
        token.clear();
        await tester.enterText(address, old);
        controller(address).selection = selection;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(
          [controller(address).text, token.text],
          ['https://new.example.com', 'n' * 43],
          reason: '$selection',
        );
      }
    });

    desktopTest('an unavailable server is explained and local data is shown', (
      tester,
    ) async {
      api.failure = apiFailure;
      final app = await TestApp.create(
        api: api,
        entries: [entry('local', target: 'device-entry.example')],
      );
      await app.pump(tester);

      expect(find.text('Статистика сервера недоступна'), findsOneWidget);
      expect(find.textContaining('Немає зв’язку із сервером'), findsOneWidget);
      expect(find.text('device-entry.example'), findsOneWidget);
      expect(find.text('server-entry.example'), findsNothing);
      expect(find.text('Тимчасово недоступно'), findsWidgets);
    });

    desktopTest('a link check uses the server verdict', (tester) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Сканер посилань');

      await tester.enterText(
        find.byKey(const Key('url-input')),
        'https://example.com/a?b=c',
      );
      await tester.tap(find.text('Перевірити адресу'));
      await tester.pumpAndSettle();

      expect(api.posts.single.$1, '/api/v1/scanner/url');
      expect(api.posts.single.$2['url'], 'https://example.com/a?b=c');
      expect(find.text('Перевірено сервером'), findsOneWidget);
      expect(find.text('Низький ризик'), findsWidgets);
      expect(app.history.length, 1);
      // The server asks Google about it too: the page says where an address goes.
      expect(find.textContaining('запитує Google'), findsOneWidget);
    });

    desktopTest('a failed server check falls back to the device rules', (
      tester,
    ) async {
      api.failure = (path) => apiFailure(path, 401);
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Сканер посилань');

      await tester.enterText(
        find.byKey(const Key('url-input')),
        'https://paypa1.com/login',
      );
      await tester.tap(find.text('Перевірити адресу'));
      await tester.pumpAndSettle();

      expect(find.text('Підозріло'), findsWidgets);
      expect(find.text('Перевірено на пристрої'), findsOneWidget);
      expect(
        find.textContaining('Сервер не прийняв токен доступу'),
        findsOneWidget,
      );
    });

    desktopTest('email analysis validates fields and submits exact text', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Захист пошти');

      await tapVisible(tester, find.text('Перевірити повідомлення'));
      expect(api.posts, isEmpty);
      expect(find.text('Додайте відправника, тему або текст.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('email-sender')),
        'sender@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('email-body')),
        '  Hello\nworld  ',
      );
      await tapVisible(tester, find.text('Перевірити повідомлення'));

      expect(api.posts.single.$1, '/api/v1/scanner/email');
      expect(api.posts.single.$2['body'], '  Hello\nworld  ');
      expect(find.text('Низький ризик'), findsOneWidget);
      expect(find.textContaining('запитує Google'), findsOneWidget);
    });

    desktopTest('QR input is checked before showing its verdict', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'QR-сканер');

      await tester.enterText(
        find.byKey(const Key('qr-content')),
        'https://example.com',
      );
      await tapVisible(tester, find.text('Перевірити вміст'));

      expect(api.posts.single.$1, '/api/v1/scanner/qr');
      expect(find.text('Низький ризик'), findsOneWidget);
      expect(find.text('Відкрити посилання'), findsOneWidget);
    });

    desktopTest('assistant sends the question with its context', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'AI-помічник');

      await tester.tap(find.text('Які типові ознаки фішингового листа?'));
      await tester.pumpAndSettle();
      expect(api.posts.single.$1, '/api/v1/assistant/chat');
      expect(
        api.posts.single.$2['message'],
        'Які типові ознаки фішингового листа?',
      );
      expect(api.posts.single.$2['language'], 'uk');
      expect(api.posts.single.$2['history'], isEmpty);
      expect(find.text('Відповідь AI · gemini'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('assistant-input')), 'А ще?');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(api.posts.last.$2['history'], [
        {'role': 'user', 'content': 'Які типові ознаки фішингового листа?'},
        {
          'role': 'assistant',
          'content': 'Example response from the test API.',
          'steps': [
            {'type': 'thought', 'signature': 'c2ln'},
          ],
        },
      ]);

      // The conversation survives a visit to another screen.
      await open(tester, 'Центр паролів');
      await open(tester, 'AI-помічник');
      expect(find.text('А ще?'), findsOneWidget);

      // A new dialog starts without the old context, which can be reopened.
      await tester.tap(find.text('Новий діалог'));
      await tester.pumpAndSettle();
      expect(find.text('Що ви хочете дізнатися?'), findsOneWidget);
      await tester.tap(find.byTooltip('Діалоги цього сеансу'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Які типові ознаки фішингового листа?').last);
      await tester.pumpAndSettle();
      expect(find.text('А ще?'), findsOneWidget);

      await tester.tap(find.byTooltip('Очистити діалог'));
      await tester.pumpAndSettle();
      expect(find.text('Що ви хочете дізнатися?'), findsOneWidget);
      expect(find.byTooltip('Діалоги цього сеансу'), findsNothing);
    });

    desktopTest('assistant shows the exact reason of a failure', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'AI-помічник');
      api.failure = (path) => apiFailure(path, 503, {
        'code': 'invalid_key',
        'provider_message': 'API key not valid.',
      });
      await tester.tap(find.text('Як створити надійний пароль?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Google відхилив API-ключ'), findsOneWidget);
      expect(find.textContaining('API key not valid.'), findsOneWidget);
      expect(find.textContaining('Відповідь AI'), findsNothing);
    });

    desktopTest('assistant renders code with its own copy button', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'AI-помічник');
      api.chat = {
        'answer':
            'Ось приклад:\n\n```\nnslookup example.com\n```\n\n**Готово**',
        'truncated': true,
      };
      await tester.tap(find.text('Що таке DNS простими словами?'));
      await tester.pumpAndSettle();
      expect(find.text('nslookup example.com'), findsOneWidget);
      expect(find.byTooltip('Скопіювати код'), findsOneWidget);
      expect(find.textContaining('обмеження довжини'), findsOneWidget);
    });

    desktopTest('assistant says when the server has no AI', (tester) async {
      api.aiProvider = 'local';
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'AI-помічник');
      expect(find.textContaining('а не AI'), findsOneWidget);
      await tester.tap(find.text('Підключити Gemini'));
      await tester.pumpAndSettle();
      expect(find.text('Перевірити підключення Gemini API'), findsOneWidget);
    });

    desktopTest('the Gemini check shows real answers or the reason', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Налаштування');
      final button = find.text('Перевірити підключення Gemini API');
      await tapVisible(tester, button);
      expect(api.posts.last.$1, contains('/assistant/diagnostics'));
      expect(find.text('Gemini працює'), findsOneWidget);
      expect(find.textContaining('Модель: gemini-helium'), findsOneWidget);
      expect(find.textContaining('1,5 с'), findsOneWidget);
      expect(find.textContaining('Остання успішна перевірка'), findsOneWidget);
      await tapVisible(tester, find.text('Запитання й відповіді'));
      expect(find.text('Це шахрайство.'), findsOneWidget);

      api.geminiReport = {
        ...api.geminiReport,
        'ok': false,
        'answers': <dynamic>[],
        'error': {'code': 'provider_quota', 'provider_message': 'Quota'},
      };
      await tapVisible(tester, button);
      expect(find.text('Gemini не працює'), findsOneWidget);
      expect(find.textContaining('Ліміт запитів'), findsOneWidget);
      // The time of the last success stays.
      expect(find.textContaining('Остання успішна перевірка'), findsOneWidget);
      expect(app.preferences.getInt('gemini_last_success'), isNotNull);
    });

    desktopTest('assistant offers the guide when the server fails', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'AI-помічник');
      api.failure = (path) => apiFailure(path, 504);

      await tester.tap(find.text('Які типові ознаки фішингового листа?'));
      await tester.pumpAndSettle();
      expect(find.text('Сервер не відповів вчасно.'), findsOneWidget);

      await tester.tap(find.text('Відповісти з довідника'));
      await tester.pumpAndSettle();
      expect(find.text('Вбудований довідник'), findsOneWidget);
      expect(find.text('Сервер не відповів вчасно.'), findsNothing);
      expect(find.text('Які типові ознаки фішингового листа?'), findsOneWidget);
    });

    desktopTest('history filters and sorting are done by the server', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Історія загроз');

      await tester.tap(find.byType(DropdownButton<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Спочатку старіші').last);
      await tester.pumpAndSettle();
      expect(api.reads.last, contains('sort=oldest'));

      await tester.tap(find.byType(DropdownButton<String>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Підвищений').last);
      await tester.pumpAndSettle();
      expect(api.reads.last, contains('level=elevated'));
      expect(api.reads.last, contains('sort=oldest'));

      await tester.tap(find.byKey(const Key('delete-scan-1')));
      await tester.pumpAndSettle();
      expect(api.deleted, isEmpty, reason: 'deletion must be confirmed');
      await tester.tap(find.text('Видалити'));
      await tester.pumpAndSettle();
      expect(api.deleted, ['/api/v1/history/scan-1']);
    });

    desktopTest('deleting everything names the real number of checks', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Історія загроз');
      await tester.tap(find.byType(DropdownButton<String>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Підвищений').last);
      await tester.pumpAndSettle();

      Future<void> ask() async {
        await tester.tap(find.byTooltip('Видалити все'));
        await tester.pumpAndSettle();
      }

      await ask();
      // One check matches the filter, but all four are deleted.
      expect(find.textContaining('(4 перевірки)'), findsOneWidget);
      expect(find.textContaining('(1 перевірка)'), findsNothing);
      await tester.tap(find.text('Скасувати'));
      await tester.pumpAndSettle();
      expect(api.deleted, isEmpty);

      await ask();
      await tester.tap(find.widgetWithText(TextButton, 'Видалити все'));
      await tester.pumpAndSettle();
      expect(api.deleted, ['/api/v1/history']);
    });

    desktopTest('nothing is deleted when the number of checks is unknown', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Історія загроз');
      api.failure = apiFailure;
      await tester.tap(find.byTooltip('Видалити все'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('Немає зв’язку із сервером'), findsOneWidget);
      expect(api.deleted, isEmpty);
    });

    desktopTest('lessons finished on the server are marked', (tester) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await open(tester, 'Навчальний центр');
      expect(find.text('Пройдено'), findsOneWidget);
    });
  });

  group('on the device', () {
    desktopTest('the first start leads to the first check', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);
      expect(find.text('Почніть із першої перевірки'), findsOneWidget);
      expect(find.textContaining('/100'), findsNothing);
      expect(find.text('Режим на пристрої'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('dashboard-url')),
        'xn--80ak6aa92e.com',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(app.history.recent(1).single.target, 'xn--80ak6aa92e.com');
      expect(find.text('Перевірено на пристрої'), findsOneWidget);
    });

    desktopTest('invalid addresses are explained and not saved', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Сканер посилань');

      for (final (input, message) in [
        ('not a URL', 'Введіть коректну вебадресу з HTTP або HTTPS.'),
        ('', 'Введіть коректну вебадресу з HTTP або HTTPS.'),
        ('javascript:alert(1)', 'Введіть коректну вебадресу з HTTP або HTTPS.'),
        (
          'http://192.168.1.1/',
          engine.errorText('PRIVATE_ADDRESS', ukrainian: true)!,
        ),
      ]) {
        await tester.enterText(find.byKey(const Key('url-input')), input);
        await tester.tap(find.text('Перевірити адресу'));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget, reason: input);
      }
      expect(app.history.length, 0);
    });

    desktopTest('an unknown site is never called safe', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Сканер посилань');
      await tester.enterText(
        find.byKey(const Key('url-input')),
        'https://some-unknown-site.org/',
      );
      await tester.tap(find.text('Перевірити адресу'));
      await tester.pumpAndSettle();
      expect(find.text('Не вдалося визначити'), findsWidgets);
      expect(find.text('Низький ризик'), findsNothing);
    });

    desktopTest('a dangerous link opens only after a confirmation', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Сканер посилань');
      await tester.enterText(
        find.byKey(const Key('url-input')),
        'https://paypa1.com/login',
      );
      await tester.tap(find.text('Перевірити адресу'));
      await tester.pumpAndSettle();
      expect(find.text('Відкрити посилання'), findsNothing);

      await tapVisible(tester, find.text('Усе одно відкрити'));
      expect(find.text('Це посилання схоже на небезпечне'), findsOneWidget);
      await tester.tap(find.text('Скасувати'));
      await tester.pumpAndSettle();
      expect(find.text('Це посилання схоже на небезпечне'), findsNothing);
    });

    desktopTest('password analysis stays local and discloses its limits', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Центр паролів');

      const password = 'A-long-example-Passphrase-984!';
      await tester.enterText(find.byKey(const Key('password-input')), password);
      await tester.pumpAndSettle();

      expect(find.text('100/100'), findsOneWidget);
      expect(find.text('Дуже сильний'), findsOneWidget);
      expect(find.textContaining('а не гарантія'), findsOneWidget);
      expect(find.textContaining('частину його хешу'), findsOneWidget);
      expect(app.breaches.checked, isEmpty, reason: 'only on request');

      await tapVisible(tester, find.text('Перевірити на витоки'));
      expect(app.breaches.checked, [password]);
      expect(find.text('У відомих витоках не знайдено'), findsOneWidget);
      expect(find.textContaining('не доводить'), findsOneWidget);

      expect(app.history.length, 0);
      expect(app.preferences.getInt('password_checks'), 1);
      expect(
        app.preferences.getKeys().map((key) => '${app.preferences.get(key)}'),
        everyElement(isNot(contains(password))),
      );
    });

    desktopTest('a leaked password is very weak whatever it looks like', (
      tester,
    ) async {
      final app = await TestApp.create();
      app.breaches.leaks = 2254650;
      await app.pump(tester);
      await open(tester, 'Центр паролів');
      final input = find.byKey(const Key('password-input'));
      await tester.enterText(input, 'giraffe-compass-frost-umbrella-37');
      await tester.pumpAndSettle();
      expect(find.text('Дуже сильний'), findsOneWidget);
      await tapVisible(tester, find.text('Перевірити на витоки'));
      expect(find.text('Дуже слабкий'), findsOneWidget);
      expect(find.textContaining('2\u00a0254\u00a0650 разів'), findsOneWidget);

      // The verdict belongs to that text only.
      await tester.enterText(input, 'giraffe-compass-frost-umbrella-38');
      await tester.pumpAndSettle();
      expect(find.textContaining('Знайдено у витоках'), findsNothing);
    });

    desktopTest('an unavailable leak check is not called safe', (tester) async {
      final app = await TestApp.create();
      app.breaches.offline = true;
      await app.pump(tester);
      await open(tester, 'Центр паролів');
      await tester.enterText(
        find.byKey(const Key('password-input')),
        'k8Rw#p2VqL4m',
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Перевірити на витоки'));
      expect(find.text('Не вдалося перевірити витоки'), findsOneWidget);
      expect(find.textContaining('витоках не знайдено'), findsNothing);
      expect(find.text('Перевірити ще раз'), findsOneWidget);
    });

    desktopTest('a password with the name of its service is explained', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Центр паролів');
      await tester.enterText(
        find.byKey(const Key('password-input')),
        'Instagram2026!',
      );
      await tester.enterText(
        find.byKey(const Key('password-service')),
        'Instagram',
      );
      await tester.pumpAndSettle();
      expect(find.text('Слабкий'), findsOneWidget);
      expect(find.textContaining('Містить назву Instagram'), findsOneWidget);
      // Fragments appear only together with the password itself.
      expect(find.textContaining('«Instagram»'), findsNothing);
      await tester.tap(find.byTooltip('Показати пароль').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('«Instagram»'), findsOneWidget);

      await tapVisible(tester, find.text('Чи схожий він на інший ваш пароль?'));
      await tester.enterText(
        find.byKey(const Key('password-other')),
        'instagram2025',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Надто схожі'), findsOneWidget);
      await tapVisible(tester, find.text('Очистити поля'));
      expect(find.text('Оцінка пароля'), findsOneWidget);
    });

    desktopTest('assistant answers from the guide and says so', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'AI-помічник');
      await tester.tap(find.text('Які типові ознаки фішингового листа?'));
      await tester.pumpAndSettle();
      expect(find.text('Вбудований довідник'), findsOneWidget);
      expect(find.textContaining('Відповідь AI'), findsNothing);
    });

    desktopTest('history can be filtered, deleted and cleared', (tester) async {
      final app = await TestApp.create(
        entries: [
          entry('a', target: 'calm.example', category: 'Safe'),
          entry('b', target: 'danger.example', score: 90, category: 'Critical'),
        ],
      );
      await app.pump(tester);
      await open(tester, 'Історія загроз');
      expect(find.text('calm.example'), findsOneWidget);

      await tester.tap(find.byType(DropdownButton<String>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Високий').last);
      await tester.pumpAndSettle();
      expect(find.text('calm.example'), findsNothing);
      expect(find.text('danger.example'), findsOneWidget);

      await tester.tap(find.byKey(const Key('delete-b')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Видалити'));
      await tester.pumpAndSettle();
      expect(app.history.length, 1);
      expect(find.text('За цими фільтрами нічого немає'), findsOneWidget);

      await tester.tap(find.text('Скинути фільтри'));
      await tester.pumpAndSettle();
      expect(find.text('calm.example'), findsOneWidget);
      await tester.tap(find.byTooltip('Видалити все'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Видалити все'));
      await tester.pumpAndSettle();
      expect(app.history.length, 0);
      expect(find.text('Перевірок ще немає'), findsOneWidget);
    });

    group('a copied password', () {
      Future<FakeClipboard> copy(WidgetTester tester) async {
        final clipboard = FakeClipboard(tester);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final app = await TestApp.create();
        await app.pump(tester, size: const Size(800, 1800));
        GoRouter.of(tester.element(find.byType(AppShell))).go('/password');
        await tester.pumpAndSettle();
        await tapVisible(tester, find.text('Копіювати'));
        expect(clipboard.text, hasLength(20));
        return clipboard;
      }

      Future<void> state(WidgetTester tester, AppLifecycleState state) async {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }

      desktopTest('leaves the clipboard after a minute', (tester) async {
        final clipboard = await copy(tester);
        expect(find.textContaining('через 60 секунд'), findsOneWidget);
        await tester.pump(const Duration(seconds: 50));
        expect(clipboard.text, isNotEmpty);
        await tester.pump(const Duration(seconds: 11));
        expect(clipboard.text, isEmpty);
      });

      desktopTest('does not take later text with it', (tester) async {
        final clipboard = await copy(tester);
        clipboard.text = 'адреса зустрічі';
        await tester.pump(const Duration(seconds: 61));
        expect(clipboard.text, 'адреса зустрічі');
      });

      desktopTest('is cleared later when another program is using the '
          'clipboard', (tester) async {
        final clipboard = await copy(tester);
        clipboard.busy = true;
        await tester.pump(const Duration(seconds: 61));
        expect(clipboard.text, isNotEmpty);
        clipboard.busy = false;
        await tester.pump(const Duration(seconds: 6));
        expect(clipboard.text, isEmpty);
      });

      desktopTest('is cleared when the application is closed', (tester) async {
        final clipboard = await copy(tester);
        await tester.binding.handleRequestAppExit();
        expect(clipboard.text, isEmpty);
      });

      final onAndroid = TargetPlatformVariant.only(TargetPlatform.android);
      testWidgets('waits on Android until the application is open again', (
        tester,
      ) async {
        final clipboard = await copy(tester);
        clipboard.hiddenInBackground = true;
        expect(find.textContaining('Поверніться сюди'), findsOneWidget);
        await state(tester, AppLifecycleState.inactive);
        await state(tester, AppLifecycleState.hidden);
        await state(tester, AppLifecycleState.paused);
        await tester.pump(const Duration(minutes: 5));
        expect(clipboard.text, isNotEmpty);

        await state(tester, AppLifecycleState.hidden);
        await state(tester, AppLifecycleState.inactive);
        await state(tester, AppLifecycleState.resumed);
        expect(clipboard.text, isEmpty);
      }, variant: onAndroid);

      testWidgets('never costs the text copied in another application', (
        tester,
      ) async {
        final clipboard = await copy(tester);
        clipboard.hiddenInBackground = true;
        await state(tester, AppLifecycleState.inactive);
        // A short look at the other application: the minute has not passed.
        await state(tester, AppLifecycleState.resumed);
        expect(clipboard.text, isNotEmpty);

        await state(tester, AppLifecycleState.inactive);
        clipboard.text = 'https://example.com/my-note';
        await tester.pump(const Duration(seconds: 90));
        await state(tester, AppLifecycleState.resumed);
        await tester.pump(const Duration(minutes: 2));
        expect(clipboard.text, 'https://example.com/my-note');
      }, variant: onAndroid);
    });

    /// From the first step of a lesson to its practical task.
    Future<void> goToPractice(WidgetTester tester, Lesson lesson) async {
      for (var step = 0; step < lesson.sections.length + 2; step++) {
        await tapVisible(tester, find.text('Далі'));
      }
      expect(find.text(lesson.practice.prompt.uk), findsOneWidget);
    }

    Future<void> answerQuiz(
      WidgetTester tester,
      Lesson lesson, {
      required bool right,
    }) async {
      for (final question in lesson.quiz) {
        final answer = right
            ? question.answer
            : (question.answer + 1) % question.options.length;
        await tapVisible(tester, find.text(question.options[answer].uk));
        expect(find.text(question.why.uk), findsOneWidget);
      }
      await tapVisible(tester, find.text('Показати результат'));
    }

    desktopTest('a lesson leads through practice and test and is remembered', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Навчальний центр');
      expect(
        find.text('Рекомендований урок: ${lessons.first.title.uk}'),
        findsOneWidget,
      );
      final lesson = lessons.first;
      await tapVisible(tester, find.text('Почати урок'));
      expect(find.text(lesson.goals.first.uk), findsOneWidget);
      await tapVisible(tester, find.text('Далі'));
      expect(find.text(lesson.sections.first.text.uk), findsOneWidget);
      await tapVisible(tester, find.text('Назад'));
      await goToPractice(tester, lesson);

      // A wrong choice is explained and can be repeated.
      final options = lesson.practice.options;
      final wrong = options.firstWhere((option) => !option.correct);
      await tapVisible(tester, find.text(wrong.text.uk));
      await tapVisible(tester, find.text('Перевірити'));
      expect(find.textContaining('Не зовсім'), findsOneWidget);
      expect(find.text(wrong.why.uk), findsOneWidget);
      await tapVisible(tester, find.text('Спробувати ще'));
      for (final index in lesson.practice.solution) {
        await tapVisible(tester, find.text(options[index].text.uk));
      }
      await tapVisible(tester, find.text('Перевірити'));
      expect(find.text('Усе правильно!'), findsOneWidget);

      await tapVisible(tester, find.text('Далі'));
      await tapVisible(tester, find.text('Показати відповідь').first);
      expect(find.text(lesson.control.first.answer.uk), findsOneWidget);

      await tapVisible(tester, find.text('Далі'));
      await answerQuiz(tester, lesson, right: true);
      expect(find.text('Урок пройдено'), findsOneWidget);
      expect(find.text('Правильних відповідей: 3 з 3'), findsOneWidget);
      await tapVisible(tester, find.text('Завершити урок'));
      expect(find.text('Пройдено'), findsOneWidget);

      // Another start of the application.
      await app.pump(tester);
      await open(tester, 'Навчальний центр');
      expect(find.text('Пройдено'), findsOneWidget);
      expect(
        find.text('Пройдено уроків: 1 з ${lessons.length}'),
        findsOneWidget,
      );
      expect(find.text('Практика: 1 з ${lessons.length}'), findsOneWidget);
      expect(find.text('Середній бал тестів: 100%'), findsOneWidget);
      expect(
        find.textContaining('Рекомендований урок: ${lessons[1].title.uk}'),
        findsOneWidget,
      );
    });

    desktopTest('a failed test does not finish a lesson but can be repeated', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Навчальний центр');
      final lesson = lessons.first;
      await tapVisible(tester, find.text(lesson.title.uk));
      await goToPractice(tester, lesson);
      await tapVisible(tester, find.text('Далі'));
      await tapVisible(tester, find.text('Далі'));
      await answerQuiz(tester, lesson, right: false);
      expect(find.text('Ще трохи'), findsOneWidget);

      await tapVisible(tester, find.text('Пройти тест ще раз'));
      await answerQuiz(tester, lesson, right: true);
      expect(find.text('Урок пройдено'), findsOneWidget);
      expect(find.text('Найкращий результат: 3/3'), findsWidgets);

      await tapVisible(tester, find.text('Наступний урок'));
      expect(find.text(lessons[1].goals.first.uk), findsOneWidget);
    });

    desktopTest('reading goes on where it stopped', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Навчальний центр');
      final lesson = lessons[2];
      await tapVisible(tester, find.text(lesson.title.uk));
      await tapVisible(tester, find.text('Далі'));
      await tapVisible(tester, find.text('Далі'));
      await tester.tap(find.byTooltip('Закрити'));
      await tester.pumpAndSettle();

      await app.pump(tester);
      await open(tester, 'Навчальний центр');
      expect(find.text('Розпочато'), findsOneWidget);
      expect(find.text('Ви зупинилися на: ${lesson.title.uk}'), findsOneWidget);
      await tapVisible(tester, find.text('Продовжити'));
      expect(find.text(lesson.sections[1].text.uk), findsOneWidget);
    });

    desktopTest('a level shows only its own lessons', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Навчальний центр');
      await tapVisible(tester, find.text('Інструменти й методи захисників'));
      expect(find.text(lessons.first.title.uk), findsNothing);
      expect(find.text(lessons.last.title.uk), findsOneWidget);
      await tapVisible(tester, find.text('Інструменти й методи захисників'));
      expect(find.text(lessons.first.summary.uk), findsOneWidget);
    });

    for (final size in const [Size(360, 640), Size(740, 360)]) {
      testWidgets('every step of every lesson fits a phone $size', (
        tester,
      ) async {
        final app = await TestApp.create();
        await app.pump(tester, size: size);
        await tester.tap(find.widgetWithText(NavigationDestination, 'Ще'));
        await tester.pumpAndSettle();
        await tapVisible(
          tester,
          find.widgetWithText(ListTile, 'Навчальний центр'),
        );
        for (final lesson in lessons) {
          await tapVisible(tester, find.text(lesson.summary.uk));
          await goToPractice(tester, lesson);
          for (final option in lesson.practice.options.take(1)) {
            await tapVisible(tester, find.text(option.text.uk));
          }
          await tapVisible(tester, find.text('Перевірити'));
          await tapVisible(tester, find.text('Далі'));
          await tapVisible(tester, find.text('Далі'));
          await answerQuiz(tester, lesson, right: true);
          expectNoErrors(tester, lesson.id);
          await tapVisible(tester, find.text('Завершити урок'));
        }
        expect(find.textContaining('Усі уроки пройдено'), findsOneWidget);
      });
    }

    desktopTest('the background of both themes is opaque', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);
      for (var i = 0; i < 2; i++) {
        // Everything is drawn on the canvas, the page on its own surface.
        final palette = tester.element(find.byType(PageHeading)).palette;
        for (final color in [palette.canvas, palette.background]) {
          expect(color.a, 1);
        }
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect((scaffold.backgroundColor ?? palette.background).a, 1);
        await open(tester, 'Налаштування');
        await tester.tap(find.byType(Switch).first);
        await tester.pumpAndSettle();
      }
    });

    desktopTest('theme and language are applied and remembered', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Налаштування');

      Brightness brightness() =>
          Theme.of(tester.element(find.byType(PageHeading))).brightness;
      expect(brightness(), Brightness.dark);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.light);

      await tester.tap(find.text('Англійська'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsWidgets);
      expect(find.text('Link scanner'), findsOneWidget);

      await app.pump(tester);
      expect(brightness(), Brightness.light);
      expect(find.text('Overview'), findsWidgets);
    });

    desktopTest('an unsafe server address is refused', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await open(tester, 'Налаштування');
      await tester.enterText(
        find.byKey(const Key('server-address')),
        'http://guardian.example.com',
      );
      await tapVisible(tester, find.text('Зберегти й перевірити'));
      expect(find.textContaining('Введіть адресу з HTTPS'), findsOneWidget);
      expect(app.preferences.getString('server_url'), isNull);
    });

    desktopTest('desktop sidebar can collapse and expand', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);

      await tester.tap(find.byTooltip('Згорнути бічну панель'));
      await tester.pumpAndSettle();
      expect(app.preferences.getBool('sidebar_expanded'), isFalse);
      expect(find.text('Сканер посилань'), findsNothing);

      await app.pump(tester);
      expect(find.text('Сканер посилань'), findsNothing);
      await tester.tap(find.byTooltip('Розгорнути бічну панель'));
      await tester.pumpAndSettle();
      expect(app.preferences.getBool('sidebar_expanded'), isTrue);
      expect(find.text('Сканер посилань'), findsOneWidget);
    });

    desktopTest('application menu opens product information', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester);
      await tester.tap(find.byTooltip('Меню застосунку'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Про AI Guardian'));
      await tester.pumpAndSettle();
      expect(find.textContaining('на ознаки шахрайства'), findsOneWidget);
    });

    testWidgets(
      'keyboard shortcuts open the screens',
      (tester) async {
        final app = await TestApp.create();
        await app.pump(tester);
        final key = defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.meta
            : LogicalKeyboardKey.control;
        await tester.sendKeyDownEvent(key);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('url-input')), findsOneWidget);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.macOS,
      }),
    );

    final entries = [
      for (var i = 0; i < 45; i++)
        entry(
          '$i',
          kind: ScanKind.values[i % 3],
          score: i * 7 % 100,
          category: const ['UNKNOWN', 'Safe', 'Critical'][i % 3],
          target: 'a-rather-long-subdomain-name-$i.some-example-site.com',
          age: Duration(hours: i * 5),
        ),
    ];

    desktopTest('every screen fits every desktop size', (tester) async {
      final app = await TestApp.create(entries: entries);
      await app.pump(tester);
      for (final size in desktopSizes) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        for (final label in const [
          'Огляд', 'Сканер посилань', 'Захист пошти', 'QR-сканер', //
          'Центр паролів', 'AI-помічник', 'Історія загроз',
          'Навчальний центр', 'Налаштування', 'Перевірка процесів',
        ]) {
          await tapVisible(
            tester,
            find
                .byWidgetPredicate(
                  (widget) =>
                      widget is Semantics && widget.properties.label == label,
                )
                .first,
          );
          expectNoErrors(tester, '$label at $size');
          expect(find.byType(PageScaffold), findsOneWidget);
          expect(
            tester.widget<PageHeading>(find.byType(PageHeading)).title,
            label,
          );
        }
      }
    });

    for (final (size, scale) in [
      (const Size(360, 640), 1.0),
      (const Size(393, 851), 1.3),
      (const Size(740, 360), 1.0),
    ]) {
      testWidgets('every screen fits a phone $size at text scale $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        final app = await TestApp.create(entries: entries);
        await app.pump(tester, size: size);
        expectNoErrors(tester, 'Огляд');

        for (final label in const ['Посилання', 'Історія', 'Огляд']) {
          await tester.tap(find.widgetWithText(NavigationDestination, label));
          await tester.pumpAndSettle();
          expectNoErrors(tester, label);
        }
        for (final label in const [
          'Захист пошти', 'Центр паролів', 'AI-помічник', //
          'Навчальний центр', 'Налаштування',
        ]) {
          await tester.tap(find.widgetWithText(NavigationDestination, 'Ще'));
          await tester.pumpAndSettle();
          await tapVisible(tester, find.widgetWithText(ListTile, label));
          expectNoErrors(tester, label);
          expect(
            tester.widget<PageHeading>(find.byType(PageHeading)).title,
            label,
          );
        }
      });
    }

    testWidgets('the theme follows the system until somebody chooses one', (
      tester,
    ) async {
      final system = tester.platformDispatcher;
      addTearDown(system.clearPlatformBrightnessTestValue);
      Future<void> expectTheme(Brightness device, Brightness shown) async {
        system.platformBrightnessTestValue = device;
        await tester.pumpAndSettle();
        final page = tester.element(find.byType(PageHeading));
        expect(Theme.of(page).brightness, shown);
      }

      final app = await TestApp.create();
      await app.pump(tester, size: const Size(1280, 900));
      GoRouter.of(tester.element(find.byType(AppShell))).go('/settings');
      await tester.pumpAndSettle();
      await expectTheme(Brightness.light, Brightness.dark);

      await tapVisible(
        tester,
        find.widgetWithText(AppSwitchRow, 'Як у системі'),
      );
      await expectTheme(Brightness.light, Brightness.light);
      await expectTheme(Brightness.dark, Brightness.dark);

      await tapVisible(tester, find.byTooltip('Світла тема'));
      await expectTheme(Brightness.dark, Brightness.light);
      expect(app.preferences.getBool('system_theme'), isFalse);
      expect(app.preferences.getBool('dark_theme'), isFalse);
    });

    group('the system bars of Android', () {
      void expectReadable(Brightness theme, String place) {
        final icons = theme == Brightness.dark
            ? Brightness.light
            : Brightness.dark;
        final bars = SystemChrome.latestStyle!;
        expect(bars.statusBarIconBrightness, icons, reason: place);
        expect(bars.statusBarColor, Colors.transparent, reason: place);
        expect(bars.systemNavigationBarIconBrightness, icons, reason: place);
        expect(
          ThemeData.estimateBrightnessForColor(bars.systemNavigationBarColor!),
          theme,
          reason: place,
        );
        // Otherwise Android draws a grey strip over the application.
        expect(bars.systemNavigationBarContrastEnforced, isFalse);
      }

      for (final theme in Brightness.values) {
        final other = Brightness.values[1 - theme.index];

        testWidgets('are readable on every screen, ${theme.name}', (
          tester,
        ) async {
          final app = await TestApp.create(
            preferences: {'dark_theme': theme == Brightness.dark},
          );
          await app.pump(tester, size: const Size(393, 851));
          expectReadable(theme, 'start');
          for (final label in const ['Посилання', 'Історія', 'Огляд']) {
            await tester.tap(find.widgetWithText(NavigationDestination, label));
            await tester.pumpAndSettle();
            expectReadable(theme, label);
          }
          for (final label in const [
            'Захист пошти', 'Центр паролів', 'AI-помічник', //
            'Навчальний центр', 'Налаштування',
          ]) {
            await tester.tap(find.widgetWithText(NavigationDestination, 'Ще'));
            await tester.pumpAndSettle();
            expectReadable(theme, 'menu');
            await tapVisible(tester, find.widgetWithText(ListTile, label));
            expectReadable(theme, label);
          }

          // The settings are open: the change applies without a restart.
          await tapVisible(tester, find.byType(Switch).first);
          expectReadable(other, 'after the change');
          await tester.tap(find.widgetWithText(NavigationDestination, 'Огляд'));
          await tester.pumpAndSettle();
          expectReadable(other, 'overview after the change');
        });

        testWidgets('are readable on a wide screen, ${theme.name}', (
          tester,
        ) async {
          final app = await TestApp.create(
            preferences: {'dark_theme': theme == Brightness.dark},
          );
          await app.pump(tester, size: const Size(915, 412));
          expect(find.byType(AppBar), findsNothing);
          expectReadable(theme, 'start');
        });
      }
    });

    testWidgets('Android is told which back presses the application handles', (
      tester,
    ) async {
      bool? handled;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            handled = call.arguments as bool;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final app = await TestApp.create();
      await app.pump(tester, size: const Size(393, 851));
      expect(handled, isNot(isTrue), reason: 'the overview closes');

      for (final label in ['Посилання', 'Історія']) {
        await tester.tap(find.widgetWithText(NavigationDestination, label));
        await tester.pumpAndSettle();
        expect(handled, isTrue, reason: label);
      }
      await tester.tap(find.widgetWithText(NavigationDestination, 'Огляд'));
      await tester.pumpAndSettle();
      expect(handled, isFalse);
    });

    testWidgets(
      'the camera checks a code once and is then released',
      (tester) async {
        final original = MobileScannerPlatform.instance;
        final camera = FakeCamera();
        MobileScannerPlatform.instance = camera;
        addTearDown(() => MobileScannerPlatform.instance = original);
        final app = await TestApp.create();
        await app.pump(tester, size: const Size(393, 851));
        await tester.tap(
          find.widgetWithText(NavigationDestination, 'QR-сканер'),
        );
        await pumpFor(tester, const Duration(seconds: 1));
        expect(camera.running, isTrue);

        camera.see('https://раypal.com/login');
        await pumpFor(tester, const Duration(seconds: 2));
        expect(find.text('https://раypal.com/login'), findsOneWidget);
        expect(find.text('Можлива підробка бренду'), findsOneWidget);
        expect(camera.running, isFalse);
        await tester.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'a code without readable text is reported',
      (tester) async {
        final original = MobileScannerPlatform.instance;
        final camera = FakeCamera();
        MobileScannerPlatform.instance = camera;
        addTearDown(() => MobileScannerPlatform.instance = original);
        final app = await TestApp.create();
        await app.pump(tester, size: const Size(393, 851));
        await tester.tap(
          find.widgetWithText(NavigationDestination, 'QR-сканер'),
        );
        await pumpFor(tester, const Duration(seconds: 1));

        camera.see(null);
        await pumpFor(tester, const Duration(milliseconds: 300));
        expect(find.textContaining('Код знайдено'), findsNothing);
        for (var i = 0; i < 3; i++) {
          camera.see(null);
          await tester.pump();
        }
        await pumpFor(tester, const Duration(seconds: 1));
        expect(find.textContaining('Код знайдено'), findsOneWidget);
        expect(camera.running, isFalse);

        await tester.tap(find.text('Сканувати інший код'));
        await pumpFor(tester, const Duration(seconds: 1));
        expect(camera.running, isTrue);
        await tester.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('the arrow of the send button is readable', (tester) async {
      final app = await TestApp.create(preferences: {'dark_theme': false});
      await app.pump(tester, size: const Size(873, 700));
      await tester.tap(find.byTooltip('AI-помічник'));
      await tester.pumpAndSettle();
      final icon = find.byIcon(AppIcons.arrowUp);
      expect(IconTheme.of(tester.element(icon)).color, Colors.white);
    });

    testWidgets('a phone on its side shows the destinations', (tester) async {
      final app = await TestApp.create();
      await app.pump(tester, size: const Size(873, 393));
      for (final label in ['Огляд', 'Сканер посилань', 'Центр паролів']) {
        final item = find.byTooltip(label);
        expect(item, findsOneWidget, reason: label);
        expect(tester.getRect(item).bottom, lessThan(393), reason: label);
      }
    });

    testWidgets('the menu stays above the system buttons', (tester) async {
      final app = await TestApp.create();
      tester.view.padding = const FakeViewPadding(bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      addTearDown(tester.view.reset);
      await app.pump(tester, size: const Size(393, 640));
      await tester.tap(find.widgetWithText(NavigationDestination, 'Ще'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Налаштування'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('Налаштування')).bottom,
        lessThan(640 - 48),
      );
    });

    testWidgets('the system back button returns to the overview', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester, size: const Size(393, 851));
      await tester.tap(find.widgetWithText(NavigationDestination, 'Історія'));
      await tester.pumpAndSettle();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PageHeading>(find.byType(PageHeading)).title,
        'Огляд',
      );
    });

    testWidgets(
      'a swipe from the edge goes back on an iPhone',
      (tester) async {
        final app = await TestApp.create();
        await app.pump(tester, size: const Size(393, 851));
        String title() =>
            tester.widget<PageHeading>(find.byType(PageHeading)).title;
        await goTo(tester, '/password');
        await tester.dragFrom(const Offset(150, 400), const Offset(200, 0));
        await tester.pumpAndSettle();
        expect(title(), 'Центр паролів');
        await tester.dragFrom(const Offset(5, 400), const Offset(200, 0));
        await tester.pumpAndSettle();
        // Android has a gesture of its own for this.
        final apple = defaultTargetPlatform == TargetPlatform.iOS;
        expect(title(), apple ? 'Огляд' : 'Центр паролів');
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.android,
      }),
    );

    testWidgets(
      'the menu of a Mac opens pages and edits text',
      (tester) async {
        final messenger = tester.binding.defaultBinaryMessenger;
        var menus = <Object?>[];
        messenger.setMockMethodCallHandler(SystemChannels.menu, (call) async {
          menus = (call.arguments as Map)['0'] as List;
          return null;
        });
        Object? copied;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'];
          }
          return switch (call.method) {
            'Clipboard.getData' => {'text': copied},
            'Clipboard.hasStrings' => {'value': copied != null},
            _ => null,
          };
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(SystemChannels.menu, null);
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        });
        Map named(List<Object?> items, String label) =>
            items.cast<Map>().singleWhere((item) => item['label'] == label);
        Future<void> choose(String menu, String label) async {
          final item = named(named(menus, menu)['children'] as List, label);
          await messenger.handlePlatformMessage(
            SystemChannels.menu.name,
            SystemChannels.menu.codec.encodeMethodCall(
              MethodCall('Menu.selectedCallback', item['id']),
            ),
            (_) {},
          );
          await tester.pumpAndSettle();
        }

        final app = await TestApp.create();
        await app.pump(tester);
        await choose('AI Guardian', 'Налаштування…');
        expect(
          tester.widget<PageHeading>(find.byType(PageHeading)).title,
          'Налаштування',
        );
        await choose('Перегляд', 'Сканер посилань');
        final field = find.byKey(const Key('url-input'));
        String text() => tester
            .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .controller
            .text;
        await tester.enterText(field, 'example.com');
        await choose('Редагування', 'Вибрати все');
        await choose('Редагування', 'Вирізати');
        expect(text(), isEmpty);
        await choose('Редагування', 'Вставити');
        expect(text(), 'example.com');

        await tester.tap(find.text('УКР'));
        await tester.pumpAndSettle();
        await choose('Edit', 'Select all');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    desktopTest('reduced motion shows the final state at once', (tester) async {
      final app = await TestApp.create(
        entries: entries,
        preferences: {'reduce_motion': true},
      );
      await app.pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('delete-0')), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
