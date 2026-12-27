import 'package:ai_guardian/app/design_system.dart';
import 'package:ai_guardian/services/api_client.dart';
import 'package:ai_guardian/services/mail_protection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

void main() {
  late FakeApi api;
  setUp(() => api = FakeApi());

  void connectMailbox([Map<String, dynamic> changes = const {}]) => api.mail = {
    ...api.mail,
    ...FakeApi.connectedMail,
    'last_check_at': DateTime.now().toUtc().toIso8601String(),
    ...changes,
  };

  Future<TestApp> start(WidgetTester tester) async {
    final app = await TestApp.create(api: api);
    await app.pump(tester);
    await open(tester, 'Захист пошти');
    return app;
  }

  /// The busy indicator turns until the person comes back.
  Future<void> startSignIn(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Підключити Gmail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Підключити Gmail'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  group('Gmail', () {
    desktopTest('needs an own server', (tester) async {
      await (await TestApp.create()).pump(tester);
      await open(tester, 'Захист пошти');
      expect(
        find.textContaining('потрібен сервер AI Guardian'),
        findsOneWidget,
      );
      expect(find.text('Підключити Gmail'), findsNothing);
    });

    desktopTest('names the missing settings of the server', (tester) async {
      api.mail = {
        ...api.mail,
        'configured': false,
        'missing': ['GOOGLE_CLIENT_ID', 'MAIL_TOKEN_KEY'],
      };
      await start(tester);
      expect(
        find.textContaining('GOOGLE_CLIENT_ID, MAIL_TOKEN_KEY'),
        findsOneWidget,
      );
      expect(find.text('Підключити Gmail'), findsNothing);
    });

    desktopTest('is connected on the page of Google and checked at once', (
      tester,
    ) async {
      final app = await start(tester);
      app.secrets.deviceKey = '';
      await startSignIn(tester);
      expect(app.opened.single.host, 'accounts.google.com');
      expect(app.secrets.deviceKey, 'k' * 43, reason: 'the key in use is kept');
      expect(find.textContaining('Завершіть вхід'), findsOneWidget);

      // Still in the browser.
      await tester.pump(const Duration(seconds: 4));
      expect(find.textContaining('Завершіть вхід'), findsOneWidget);
      // Browsers may block the window of a page and do not tell it.
      await tester.tap(find.text('Відкрити сторінку Google ще раз'));
      expect(app.opened, hasLength(2));
      expect(app.opened.first, app.opened.last);

      connectMailbox();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('olena@gmail.com'), findsOneWidget);
      expect(api.posts.map((post) => post.$1), contains('/api/v1/mail/check'));
    });

    desktopTest('on a shared server only the code connects the mailbox', (
      tester,
    ) async {
      await start(tester);
      await startSignIn(tester);
      api.mail = {...api.mail, 'confirm': true};
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.textContaining('Введіть 6 цифр'), findsOneWidget);
      expect(find.text('olena@gmail.com'), findsNothing);

      final field = find.byKey(const Key('mail-code'));
      await tester.enterText(field, '04');
      await tapVisible(tester, find.text('Підтвердити'));
      expect(api.posts.last.$1, isNot(contains('confirm')));

      await tester.enterText(field, '111111');
      await tapVisible(tester, find.text('Підтвердити'));
      expect(find.textContaining('Це не той код'), findsOneWidget);

      await tester.enterText(field, FakeApi.mailCode);
      await tapVisible(tester, find.text('Підтвердити'));
      expect(find.text('olena@gmail.com'), findsOneWidget);
      expect(api.posts.last.$1, '/api/v1/mail/check');
    });

    desktopTest('a sign-in that is over has to be started again', (
      tester,
    ) async {
      api.mail = {...api.mail, 'confirm': true};
      await start(tester);
      api.mail = {...api.mail, 'confirm': false};
      await tester.enterText(find.byKey(const Key('mail-code')), '111111');
      api.failure = (path) => path.endsWith('/confirm')
          ? apiFailure(path, 400, {'detail': 'x', 'code': 'sign_in_expired'})
          : null;
      await tapVisible(tester, find.text('Підтвердити'));
      expect(find.textContaining('Цей вхід уже завершено'), findsOneWidget);
      expect(find.text('Підключити Gmail'), findsOneWidget);
    });

    desktopTest('the first screen offers to connect the own mailbox once', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      expect(find.text('Підключіть власний Gmail'), findsOneWidget);
      await tapVisible(tester, find.text('Підключити Gmail'));
      expect(find.text('Захист Gmail'), findsOneWidget);
      expect(app.opened, isEmpty, reason: 'nothing starts without a click');

      await open(tester, 'Огляд');
      await tapVisible(tester, find.text('Не зараз'));
      expect(find.text('Підключіть власний Gmail'), findsNothing);
      await app.pump(tester);
      expect(find.text('Підключіть власний Gmail'), findsNothing);
    });

    desktopTest('the first screen offers a server before the mailbox', (
      tester,
    ) async {
      final app = await TestApp.create();
      await app.pump(tester);
      expect(find.text('Увімкніть повний захист'), findsOneWidget);
      expect(find.text('Підключіть власний Gmail'), findsNothing);
      await tapVisible(tester, find.text('Підключити сервер'));
      expect(find.byKey(const Key('server-address')), findsOneWidget);
      expect(find.textContaining('Сервер не підключено'), findsOneWidget);

      await open(tester, 'Огляд');
      await tapVisible(tester, find.text('Не зараз'));
      expect(find.text('Увімкніть повний захист'), findsNothing);
    });

    desktopTest('a server is asked again only when mail is due', (
      tester,
    ) async {
      connectMailbox();
      await start(tester);
      final asked = api.reads.length;
      await tester.pump(const Duration(minutes: 4, seconds: 30));
      expect(
        api.reads.skip(asked).where((path) => path.contains('/mail/')),
        isEmpty,
        reason: 'every question would wake a server that sleeps',
      );

      connectMailbox({'last_check_at': '2026-12-20T08:00:00Z'});
      await tapVisible(tester, find.text('Кожні 15 хвилин'));
      await tester.tap(find.text('Щогодини').last);
      await tester.pumpAndSettle();
      expect(api.posts.last.$1, '/api/v1/mail/settings');
      await tester.pump(const Duration(minutes: 2, seconds: 1));
      await tester.pumpAndSettle();
      expect(api.posts.map((post) => post.$1), contains('/api/v1/mail/check'));
    });

    desktopTest('never opens a sign-in page of another site', (tester) async {
      api.signInPage = 'https://accounts.google.com.evil.top/login';
      final app = await start(tester);
      await tapVisible(tester, find.text('Підключити Gmail'));
      expect(app.opened, isEmpty);
      expect(find.textContaining('Завершіть вхід'), findsNothing);
      expect(find.byIcon(AppIcons.circleAlert), findsWidgets);
    });

    desktopTest('the sign-in can be given up', (tester) async {
      await start(tester);
      await startSignIn(tester);
      await tester.tap(find.text('Скасувати'));
      await tester.pumpAndSettle();
      expect(find.text('Підключити Gmail'), findsOneWidget);
    });

    desktopTest('explains a suspicious message only after the consent', (
      tester,
    ) async {
      connectMailbox();
      api.mailFindings.add(mailFinding('one'));
      await start(tester);
      await tapVisible(tester, find.text('Ваш рахунок заблоковано'));
      expect(
        find.textContaining('Посилання ведуть на: privat-bank24.top'),
        findsOneWidget,
      );
      expect(find.text('Пояснити з Gemini'), findsNothing);

      const consent = 'Пояснювати підозрілі листи за допомогою Gemini';
      await tapVisible(tester, find.text(consent));
      expect(
        find.textContaining('Google може використовувати цей текст'),
        findsOneWidget,
      );
      await tester.tap(find.text('Скасувати'));
      await tester.pumpAndSettle();
      expect(api.posts, isEmpty);

      await tapVisible(tester, find.text(consent));
      await tester.tap(find.text('Дозволити'));
      await tester.pumpAndSettle();
      expect(api.posts.single.$1, '/api/v1/mail/settings');
      expect(api.posts.single.$2, {'ai_consent': true});

      await tapVisible(tester, find.text('Пояснити з Gemini'));
      expect(find.text('Це шахрайський лист.'), findsOneWidget);
      expect(find.text('Висока'), findsOneWidget);
      expect(find.textContaining('Видаліть лист'), findsOneWidget);
    });

    desktopTest('one finding can be removed and the list cleared', (
      tester,
    ) async {
      connectMailbox();
      api.mailFindings.addAll([
        mailFinding('one'),
        mailFinding('two', subject: 'Другий'),
      ]);
      await start(tester);
      await tapVisible(tester, find.text('Другий'));
      await tapVisible(tester, find.text('Прибрати зі списку'));
      expect(find.text('Другий'), findsNothing);
      expect(api.deleted, ['/api/v1/mail/findings/two']);

      await tapVisible(tester, find.byTooltip('Очистити список'));
      api.mailFindings.clear();
      await tester.tap(find.widgetWithText(TextButton, 'Видалити'));
      await tester.pumpAndSettle();
      expect(api.deleted.last, '/api/v1/mail/findings');
      expect(find.textContaining('Це не гарантія'), findsOneWidget);
    });

    desktopTest('the regular check can be changed and stopped', (tester) async {
      connectMailbox();
      final app = await start(tester);
      await tapVisible(tester, find.text('Кожні 15 хвилин'));
      await tester.tap(find.text('Щогодини').last);
      await tester.pumpAndSettle();
      expect(api.posts.last.$2, {'interval_minutes': 60});

      await tapVisible(tester, find.text('Сповіщати про небезпечні листи'));
      expect(app.notifier.schedules.last, (true, 60));
      expect(app.preferences.getBool(mailNotificationsKey), isTrue);

      await tapVisible(tester, find.text('Автоматично перевіряти нові листи'));
      expect(api.posts.last.$2, {'auto_check': false});
      expect(app.notifier.schedules.last.$1, isFalse);
      expect(find.text('Як часто'), findsNothing);
    });

    desktopTest('refused notifications stay switched off', (tester) async {
      connectMailbox();
      final app = await start(tester);
      app.notifier.allowed = false;
      await tapVisible(tester, find.text('Сповіщати про небезпечні листи'));
      expect(find.textContaining('Сповіщення заборонено'), findsOneWidget);
      expect(app.preferences.getBool(mailNotificationsKey), isFalse);
      expect(app.notifier.schedules.last.$1, isFalse);
    });

    desktopTest('is disconnected completely', (tester) async {
      connectMailbox();
      final app = await start(tester);
      await tapVisible(tester, find.text('Від’єднати Gmail'));
      await tester.tap(find.text('Від’єднати'));
      await tester.pumpAndSettle();
      expect(api.posts.last.$1, '/api/v1/mail/disconnect');
      // The history and the lessons on the server belong to the same key.
      expect(app.secrets.deviceKey, 'k' * 43);
      expect(app.notifier.schedules.last.$1, isFalse);
      expect(find.textContaining('доступ скасовано'), findsOneWidget);
      expect(find.text('Підключити Gmail'), findsOneWidget);
    });

    desktopTest('says when Google has ended the access', (tester) async {
      connectMailbox({'access': 'expired', 'last_error': 'access_expired'});
      await start(tester);
      expect(find.text('Потрібен повторний вхід'), findsOneWidget);
      expect(find.textContaining('через 7 днів'), findsOneWidget);
      expect(find.text('Увійти знову'), findsOneWidget);
      expect(find.text('Перевірити зараз'), findsNothing);
    });

    desktopTest('a failed check is not shown as a safe mailbox', (
      tester,
    ) async {
      connectMailbox();
      await start(tester);
      api.failure = (path) =>
          apiFailure(path, 502, {'detail': 'x', 'code': 'google_unreachable'});
      await tapVisible(tester, find.text('Перевірити зараз'));
      expect(find.textContaining('Пошту не перевірено'), findsOneWidget);
    });

    for (final size in const [Size(360, 640), Size(740, 360)]) {
      testWidgets('a connected mailbox fits a phone $size', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        connectMailbox({'last_error': 'google_limit', 'ai_consent': true});
        api.mailFindings.add(mailFinding('one', subject: 'Довга тема ' * 12));
        final app = await TestApp.create(api: api);
        await app.pump(tester, size: size);
        await tester.tap(find.widgetWithText(NavigationDestination, 'Ще'));
        await tester.pumpAndSettle();
        await tapVisible(tester, find.widgetWithText(ListTile, 'Захист пошти'));
        await tapVisible(tester, find.textContaining('Довга тема'));
        await tapVisible(tester, find.text('Пояснити з Gemini'));
        expect(find.text('Це шахрайський лист.'), findsOneWidget);
        expectNoErrors(tester, 'Gmail');
      });
    }
  });

  group('regular mail check', () {
    late SharedPreferences preferences;
    late FakeMailNotifier notifier;

    setUp(() async {
      SharedPreferences.setMockInitialValues({mailNotificationsKey: true});
      preferences = await SharedPreferences.getInstance();
      notifier = FakeMailNotifier();
    });

    Future<void> sync(ApiClient api) => syncMail(
      api: api,
      preferences: preferences,
      notifier: notifier,
      uk: true,
    );

    test('announces a threat once and stays silent about doubts', () async {
      connectMailbox();
      api.mailFindings.addAll([
        mailFinding('threat'),
        mailFinding('doubt', score: 25, created: '2026-12-26T09:00:00Z'),
      ]);
      await sync(api);
      await sync(api);
      expect(notifier.shown, [1]);

      api.mailFindings.add(mailFinding('new', created: '2026-12-26T10:00:00Z'));
      await sync(api);
      expect(notifier.shown, [1, 1]);
    });

    test('announces nothing without the permission of the person', () async {
      await preferences.setBool(mailNotificationsKey, false);
      connectMailbox();
      api.mailFindings.add(mailFinding('threat'));
      await sync(api);
      expect(notifier.shown, isEmpty);
    });

    test('asks a sleeping server to look only when it is time', () async {
      connectMailbox();
      await sync(api);
      expect(api.posts, isEmpty);

      connectMailbox({'last_check_at': '2026-12-20T08:00:00Z'});
      await sync(api);
      expect(api.posts.single.$1, '/api/v1/mail/check');

      connectMailbox({
        'last_check_at': '2026-12-20T08:00:00Z',
        'access': 'expired',
      });
      await sync(api);
      expect(api.posts, hasLength(1));
    });

    test('does not take a strange answer for an empty mailbox', () {
      api.mail = {'hello': 'world'};
      expect(sync(api), throwsFormatException);
    });
  });
}
