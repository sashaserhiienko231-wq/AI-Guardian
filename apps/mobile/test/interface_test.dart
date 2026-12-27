import 'dart:math';

import 'package:ai_guardian/app/app_shell.dart';
import 'package:ai_guardian/app/design_system.dart';
import 'package:ai_guardian/app/learning_progress.dart';
import 'package:ai_guardian/app/providers.dart';
import 'package:ai_guardian/app/server_history.dart';
import 'package:ai_guardian/screens/lesson_card.dart';
import 'package:ai_guardian/screens/scan_result.dart';
import 'package:ai_guardian/services/api_client.dart';
import 'package:ai_guardian/services/history_analytics.dart';
import 'package:ai_guardian/services/lessons.dart';
import 'package:ai_guardian/services/password_clipboard.dart';
import 'package:ai_guardian/services/scan_report.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'support.dart';

const _high = 'HIGH';

/// A server with a history of [total] checks, one check an hour.
class _LongHistory extends FakeApi {
  _LongHistory(this.total, {this.every = const Duration(hours: 1)});

  final int total;
  final Duration every;

  @override
  Future<Map<String, dynamic>> getMap(String path) async {
    if (!path.startsWith('/api/v1/history')) return super.getMap(path);
    reads.add(path);
    final query = Uri.parse(path).queryParameters;
    final limit = int.parse(query['limit']!);
    final first = (int.parse(query['page'] ?? '1') - 1) * limit;
    return {
      'items': [
        for (var index = first; index < min(first + limit, total); index++)
          {
            'id': '$index',
            'scan_type': 'url',
            'risk_score': 0,
            'risk_category': 'UNKNOWN',
            'target': 'example.com',
            'created_at': DateTime.now()
                .subtract(every * index)
                .toUtc()
                .toIso8601String(),
            'indicators': <dynamic>[],
          },
      ],
      'total': total,
    };
  }
}

void main() {
  group('accessibility', () {
    test('every colour of a text is readable on every surface', () {
      double contrast(Color a, Color b) {
        final (x, y) = (a.computeLuminance(), b.computeLuminance());
        return (max(x, y) + 0.05) / (min(x, y) + 0.05);
      }

      for (final palette in const [
        GuardianPalette.dark,
        GuardianPalette.light,
      ]) {
        expect(
          contrast(Colors.white, palette.primary),
          greaterThanOrEqualTo(4.5),
        );
        for (final surface in [
          palette.canvas, palette.background, palette.surface, //
          palette.raised, palette.overlay,
        ]) {
          final tones = [
            palette.accent, palette.success, palette.neutral, //
            palette.warning, palette.danger,
          ];
          for (final (text, ground) in [
            for (final text in [palette.text, palette.muted, palette.faint])
              (text, surface),
            for (final tone in tones) ...[
              (tone, surface),
              // A badge puts its text on a tint of the same colour.
              (tone, Color.alphaBlend(tone.withValues(alpha: 0.12), surface)),
            ],
          ]) {
            expect(
              contrast(text, ground),
              greaterThanOrEqualTo(4.5),
              reason: '$text on $ground',
            );
          }
        }
      }
    });

    for (final dark in [true, false]) {
      for (final (size, platform) in const [
        (Size(411, 914), TargetPlatform.android),
        (Size(1366, 900), TargetPlatform.windows),
      ]) {
        testWidgets('every page is readable on ${platform.name}, '
            '${dark ? 'dark' : 'light'}', (tester) async {
          final camera = MobileScannerPlatform.instance;
          MobileScannerPlatform.instance = FakeCamera();
          addTearDown(() => MobileScannerPlatform.instance = camera);
          final app = await TestApp.create(
            api: FakeApi(),
            entries: [
              entry('a', score: 85, category: _high),
              entry('b'),
            ],
            // In English: the font of the tests draws Latin letters as solid
            // squares. Instead of Cyrillic ones it draws frames so thin that
            // their measured colour depends on the system.
            preferences: {'dark_theme': dark, languageKey: false},
          );
          await app.pump(tester, size: size);
          final semantics = tester.ensureSemantics();
          for (final path in pagePaths) {
            await goTo(tester, path);
            await expectLater(
              tester,
              meetsGuideline(textContrastGuideline),
              reason: path,
            );
          }
          semantics.dispose();
          await tester.pumpWidget(const SizedBox());
        }, variant: TargetPlatformVariant.only(platform));
      }
    }

    desktopTest('without animations every part can still grow', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await (await TestApp.create()).pump(tester);
      var opened = 0;
      for (final path in pagePaths) {
        await goTo(tester, path);
        final parts = find.byType(Disclosure);
        for (var i = 0; i < parts.evaluate().length; i++) {
          await tapVisible(
            tester,
            find
                .descendant(of: parts.at(i), matching: find.byType(InkWell))
                .first,
          );
          opened++;
          expectNoErrors(tester, '$path, part $i');
        }
      }
      expect(opened, isPositive);
      await goTo(tester, '/link');
      await tester.enterText(find.byType(TextField).first, 'example.com');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(ScanResultCard), findsOneWidget);
      expectNoErrors(tester, 'the result of a check');
    });

    desktopTest('the whole navigation works with the keyboard alone', (
      tester,
    ) async {
      await (await TestApp.create()).pump(tester);
      final reached = <String>{};
      for (var step = 0; step < 40 && reached.length < 10; step++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focus = FocusManager.instance.primaryFocus?.context;
        final item = focus?.findAncestorWidgetOfExactType<NavigationItem>();
        if (item != null) reached.add(item.label);
      }
      expect(reached, hasLength(10));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PageHeading>(find.byType(PageHeading)).title,
        reached.last,
      );
    });
  });

  group('notifications', () {
    late FakeApi api;
    setUp(() {
      api = FakeApi();
      api.mail = {
        ...api.mail,
        ...FakeApi.connectedMail,
        'last_check_at': DateTime.now().toUtc().toIso8601String(),
      };
      api.mailFindings.addAll([
        mailFinding('one'),
        // Only doubtful, so it does not call for attention.
        mailFinding('two', score: 31, subject: 'Рахунок за жовтень'),
      ]);
      api.sources['blocklist'] = {
        ...api.sources['blocklist']!,
        'state': 'stale',
      };
    });

    desktopTest('name dangers and broken sources until they are read', (
      tester,
    ) async {
      final app = await TestApp.create(api: api);
      await app.pump(tester);
      await tester.tap(find.byTooltip('Сповіщення, нових: 2'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Список блокування: '), findsOneWidget);
      // It was never set up: a choice of the person, not a problem.
      expect(find.textContaining('Google Safe Browsing: '), findsNothing);
      expect(find.text('Рахунок за жовтень'), findsNothing);

      await tester.tap(find.text('Ваш рахунок заблоковано').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PageHeading>(find.byType(PageHeading)).title,
        'Захист пошти',
      );

      // They stay read after a restart, and a new danger is announced alone.
      api.mailFindings.add(mailFinding('three', subject: 'Виграш'));
      await app.pump(tester);
      expect(find.byTooltip('Сповіщення, нових: 1'), findsOneWidget);
    });

    desktopTest('are empty when everything works', (tester) async {
      await (await TestApp.create(api: FakeApi())).pump(tester);
      await tester.tap(find.byTooltip('Сповіщення'));
      await tester.pumpAndSettle();
      expect(find.text('Нічого не потребує уваги'), findsOneWidget);
    });
  });

  group('charts', () {
    final now = DateTime(2026, 12, 26, 15);
    HistoryEntry check(
      int daysAgo, {
      bool dangerous = false,
      List<String> signs = const [],
    }) => HistoryEntry(
      id: '$daysAgo',
      kind: ScanKind.url,
      score: dangerous ? 85 : 0,
      category: dangerous ? _high : 'UNKNOWN',
      findings: [for (final sign in signs) Finding(sign)],
      target: 'example.com',
      createdAt: DateTime(2026, 12, 26 - daysAgo, daysAgo == 0 ? 1 : 23, 59),
    );

    test('count every check in its own day or week', () {
      final checks = [
        check(0),
        check(0, dangerous: true, signs: ['A', 'B']),
        check(6, dangerous: true, signs: ['B']),
        check(7),
      ];
      final week = HistoryAnalytics.of(checks, days: 7, now: now);
      expect(
        [for (final step in week.steps) step.total],
        [1, 0, 0, 0, 0, 0, 2],
      );
      expect(week.steps.last.threatsSoFar, 2);
      expect(week.steps.first.last, DateTime(2026, 12, 20));
      expect((week.total, week.threats), (3, 2));
      // Only the main sign of a check decides about its kind.
      expect(week.types, [(code: 'A', count: 1), (code: 'B', count: 1)]);

      final quarter = HistoryAnalytics.of(checks, days: 90, now: now);
      expect(quarter.steps, hasLength(13));
      expect(quarter.steps.last.total, 3);
      expect(quarter.steps[11].total, 1);
      expect(quarter.steps.first.first, DateTime(2026, 9, 28));
      expect(quarter.total, checks.length);
    });

    test('compare with the period before only when it is known', () {
      final started = HistoryAnalytics.of(
        [check(1), check(3)],
        days: 7,
        now: now,
      );
      expect((started.previousTotal, started.previousThreats), (null, null));
      expect(started.steps.last.threatsBefore, isNull);

      final known = HistoryAnalytics.of(
        [
          check(1),
          check(8, dangerous: true),
          check(13, dangerous: true),
          check(14, dangerous: true),
        ],
        days: 7,
        now: now,
      );
      expect((known.previousTotal, known.previousThreats), (2, 2));
      expect(
        [for (final step in known.steps) step.threatsBefore],
        [1, 1, 1, 1, 1, 2, 2],
      );
    });

    test('of the server read every page of a long history', () async {
      Future<(int, int)> read(_LongHistory api) async {
        final container = ProviderContainer(
          overrides: [apiProvider.overrideWithValue(api)],
        );
        addTearDown(container.dispose);
        container.listen(serverEntriesProvider, (_, _) {});
        final entries = await container.read(serverEntriesProvider.future);
        return (entries.length, api.reads.length);
      }

      expect(await read(_LongHistory(230)), (230, 3));
      // As many as this device keeps itself.
      expect(await read(_LongHistory(5000)), (1000, 10));
      // Nothing older than two of the longest periods is needed.
      expect(await read(_LongHistory(5000, every: const Duration(days: 1))), (
        200,
        2,
      ));
    });

    desktopTest('follow the chosen period and never show invented figures', (
      tester,
    ) async {
      final app = await TestApp.create(
        entries: [
          entry(
            'old',
            age: const Duration(days: 20),
            score: 85,
            category: _high,
          ),
        ],
      );
      await app.pump(tester, size: const Size(1280, 2000));
      expect(find.text('Перевірок ще замало'), findsOneWidget);
      expect(find.byType(ChartCard), findsNothing);
      await tester.tap(find.text('30 днів'));
      await tester.pumpAndSettle();
      expect(find.byType(ChartCard), findsNWidgets(2));
      expect(find.text('Перевірок ще замало'), findsNothing);
    });
  });

  group('history', () {
    desktopTest('offers a first check instead of filters', (tester) async {
      await (await TestApp.create()).pump(tester);
      await goTo(tester, '/history');
      expect(find.byType(SearchField), findsNothing);
      await tester.tap(find.text('Перевірити адресу'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('url-input')), findsOneWidget);
    });

    desktopTest('is sorted by its column headings', (tester) async {
      final app = await TestApp.create(
        entries: [
          entry('a', target: 'calm.example'),
          entry(
            'b',
            target: 'danger.example',
            score: 85,
            category: _high,
            age: const Duration(hours: 5),
          ),
        ],
      );
      await app.pump(tester);
      await goTo(tester, '/history');
      bool dangerFirst() =>
          tester.getTopLeft(find.text('danger.example')).dy <
          tester.getTopLeft(find.text('calm.example')).dy;
      expect(dangerFirst(), isFalse);
      await tester.tap(find.text('Ризик').last);
      await tester.pumpAndSettle();
      expect(dangerFirst(), isTrue);
      await tester.tap(find.text('Ризик').last);
      await tester.pumpAndSettle();
      expect(dangerFirst(), isFalse);

      await tester.tap(find.text('danger.example'));
      await tester.pumpAndSettle();
      expect(find.text('Високий ризик'), findsWidgets);
      expect(find.byTooltip('Закрити'), findsOneWidget);
    });

    desktopTest('of the server is sorted by the server', (tester) async {
      final api = FakeApi();
      await (await TestApp.create(api: api)).pump(tester);
      await goTo(tester, '/history');
      await tester.tap(find.text('Ризик').last);
      await tester.pumpAndSettle();
      expect(api.reads.last, contains('sort=risk_high'));
    });
  });

  group('processes', () {
    const channel = MethodChannel('ai_guardian/process_scanner');
    var found = <(int, String, List<String>)>[];
    setUp(() {
      found = [
        (4120, r'C:\Windows\explorer.exe', []),
        (980, r'C:\Program Files\Reader\reader.exe', []),
        (9004, r'C:\Users\Olena\Downloads\setup.exe', ['writableLocation']),
        (
          7312,
          r'C:\Users\Olena\AppData\Local\Temp\svchost.exe',
          ['writableLocation', 'systemNameElsewhere'],
        ),
      ];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => {
              'unreadable': 41,
              'processes': [
                for (final (pid, path, reasons) in found)
                  {
                    'pid': pid,
                    'name': path.split(r'\').last,
                    'path': path,
                    'reasons': reasons,
                  },
              ],
            },
          );
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    Future<void> scan(WidgetTester tester) async {
      await (await TestApp.create()).pump(tester);
      await goTo(tester, '/processes');
      await tester.tap(find.text('Перевірити процеси'));
      await tester.pumpAndSettle();
    }

    double place(WidgetTester tester, String name) =>
        tester.getTopLeft(find.text(name)).dy;

    desktopTest('are searched, filtered and sorted', (tester) async {
      await scan(tester);
      expect(find.text('2 програми потребують уваги'), findsOneWidget);
      // The highest risk stands first.
      expect(
        place(tester, 'svchost.exe'),
        lessThan(place(tester, 'setup.exe')),
      );
      expect(
        place(tester, 'setup.exe'),
        lessThan(place(tester, 'explorer.exe')),
      );
      await tester.tap(find.text('Програма'));
      await tester.pumpAndSettle();
      expect(
        place(tester, 'explorer.exe'),
        lessThan(place(tester, 'svchost.exe')),
      );

      final search = find.descendant(
        of: find.byType(SearchField),
        matching: find.byType(TextField),
      );
      for (final (query, name) in [
        ('412', 'explorer.exe'),
        ('READER', 'reader.exe'),
        (r'\downloads', 'setup.exe'),
      ]) {
        await tester.enterText(search, query);
        await tester.pumpAndSettle();
        expect(find.text(name), findsOneWidget, reason: query);
        expect(find.text('svchost.exe'), findsNothing, reason: query);
      }
      await tester.enterText(search, 'missing');
      await tester.pumpAndSettle();
      expect(find.text('Такої програми не знайдено'), findsOneWidget);
      await tester.enterText(search, '');
      await tester.tap(find.text('Потребують уваги').last);
      await tester.pumpAndSettle();
      expect(find.text('explorer.exe'), findsNothing);

      await tester.tap(find.text('setup.exe'));
      await tester.pumpAndSettle();
      expect(find.text(r'C:\Users\Olena\Downloads\setup.exe'), findsOneWidget);
      // The place alone is no proof: installers run from there too.
      expect(find.text('Підвищений'), findsWidgets);
    });

    desktopTest('without a sign are not called a threat', (tester) async {
      found.removeWhere((process) => process.$3.isNotEmpty);
      await scan(tester);
      expect(find.text('2 програми потребують уваги'), findsNothing);
      expect(find.text('Без ознак'), findsNWidgets(2));
      expect(find.text('Високий'), findsNothing);
    });
  });

  group('passwords', () {
    desktopTest('stay hidden until the person asks', (tester) async {
      await (await TestApp.create()).pump(tester);
      await goTo(tester, '/password');
      EditableText typed() => tester.widget(
        find.descendant(
          of: find.byKey(const Key('password-input')),
          matching: find.byType(EditableText),
        ),
      );
      expect(typed().obscureText, isTrue);
      expect(find.text('•' * 20), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);

      await tester.tap(find.byTooltip('Показати пароль').first);
      await tester.tap(find.byTooltip('Показати пароль').last);
      await tester.pumpAndSettle();
      expect(typed().obscureText, isFalse);
      expect(find.text('•' * 20), findsNothing);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        hasLength(20),
      );
    });
  });

  group('assistant', () {
    Future<FakeApi> chat(WidgetTester tester) async {
      final api = FakeApi();
      await (await TestApp.create(api: api)).pump(tester);
      await goTo(tester, '/assistant');
      return api;
    }

    Iterable<Object?> questions(FakeApi api) => [
      for (final (path, body) in api.posts)
        if (path.endsWith('/assistant/chat')) body['message'],
    ];

    desktopTest('Enter sends and Shift+Enter begins a new line', (
      tester,
    ) async {
      final api = await chat(tester);
      final input = find.byKey(const Key('assistant-input'));
      await tester.enterText(input, 'Перший рядок');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pumpAndSettle();
      expect(questions(api), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(questions(api), hasLength(1));
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      // The person sees how long the answer took.
      expect(find.textContaining(RegExp(r'^\d+(,\d)? м?с$')), findsOneWidget);
    });

    desktopTest('an unanswered question can be sent again', (tester) async {
      final api = await chat(tester);
      api.failure = (path) => path.endsWith('/chat') ? apiFailure(path) : null;
      await tester.enterText(
        find.byKey(const Key('assistant-input')),
        'Що таке DNS?',
      );
      await tester.tap(find.byTooltip('Надіслати'));
      await tester.pumpAndSettle();
      api.failure = null;
      await tester.tap(find.text('Надіслати ще раз'));
      await tester.pumpAndSettle();
      expect(questions(api), ['Що таке DNS?', 'Що таке DNS?']);
      // On the screen it stands once.
      expect(find.text('Що таке DNS?'), findsOneWidget);
      expect(find.text('Надіслати ще раз'), findsNothing);
    });

    desktopTest('a screen reader reads a list line by line', (tester) async {
      final api = await chat(tester);
      api.chat = {'answer': 'Як діяти:\n\n1. Змініть пароль\n2. Вийдіть усюди'};
      await tester.enterText(
        find.byKey(const Key('assistant-input')),
        'Що робити?',
      );
      await tester.tap(find.byTooltip('Надіслати'));
      await pumpFor(tester, const Duration(seconds: 3));
      final semantics = tester.ensureSemantics();
      await tester.pump();
      final read = [
        for (final node in tester.semantics.simulatedAccessibilityTraversal())
          node.value.isEmpty ? node.label : node.value,
      ];
      expect(read.skipWhile((text) => text != 'Як діяти:').take(5), [
        'Як діяти:', '1.', 'Змініть пароль', '2.', 'Вийдіть усюди', //
      ]);
      semantics.dispose();
    });

    testWidgets(
      'a phone on its side keeps the note about the AI',
      (tester) async {
        await (await TestApp.create()).pump(tester, size: const Size(740, 360));
        await goTo(tester, '/assistant');
        final note = find.textContaining('Вбудований довідник');
        expect(note, findsOneWidget);
        expect(
          find.byKey(const Key('assistant-input')).hitTestable(),
          findsOne,
        );
        await tester.ensureVisible(note);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  });

  testWidgets(
    'a checked picture with a QR code stays above its content',
    (tester) async {
      const channel = MethodChannel('ai_guardian/clipboard');
      final data = (await tester.runAsync(
        () => qrPicture('https://paypa1-secure.com/login'),
      ))!;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => data,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await (await TestApp.create()).pump(tester);
      await goTo(tester, '/qr');
      final picture = find.bySemanticsLabel('Перевірене зображення');
      expect(picture, findsNothing);
      await tester.runAsync(() async {
        await tester.tap(find.text('Вставити зображення'));
        // The code is read in an isolate, which needs real time.
        for (var i = 0; i < 100 && picture.evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await pumpFor(tester, const Duration(seconds: 2));
      expect(picture, findsOneWidget);
      final content = find.byKey(const Key('qr-content'));
      expect(
        tester.widget<TextField>(content).controller!.text,
        'https://paypa1-secure.com/login',
      );
      expect(find.byType(RiskScoreIndicator), findsOneWidget);

      await tester.enterText(content, 'https://example.com');
      await pumpFor(tester, const Duration(seconds: 1));
      expect(picture, findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  group('lessons', () {
    test('every lesson has its own picture', () {
      final icons = {for (final lesson in lessons) lesson.icon};
      expect(icons, hasLength(lessons.length));
      expect(icons, isNot(contains(AppIcons.graduationCap)));
    });

    testWidgets('are found by state, level and text', (tester) async {
      await (await TestApp.create()).pump(tester, size: const Size(1280, 2600));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppShell)),
      );
      final finished = lessons[3];
      await container.read(learningProgressProvider.notifier).complete(
        finished.id,
        (correct: 1, total: 1),
      );
      await goTo(tester, '/learning');
      Iterable<Lesson> shown() => tester
          .widgetList<LessonCard>(find.byType(LessonCard))
          .map((card) => card.lesson);
      expect(shown(), hasLength(lessons.length));

      await tapVisible(tester, find.text('Пройдені'));
      expect([for (final lesson in shown()) lesson.id], [finished.id]);
      await tapVisible(tester, find.text('Не пройдені'));
      expect(shown(), hasLength(lessons.length - 1));
      expect(shown(), isNot(contains(finished)));

      await tapVisible(tester, find.text('Усі'));
      await tapVisible(tester, find.text('Середній').first);
      expect({for (final lesson in shown()) lesson.level}, {'intermediate'});
      await tester.enterText(find.byType(TextField).first, 'такого немає');
      await tester.pumpAndSettle();
      expect(shown(), isEmpty);
      expect(find.byType(EmptyState), findsOneWidget);
    });
  });

  group('settings', () {
    for (final size in const [Size(1280, 800), Size(411, 914)]) {
      testWidgets(
        'a link opens the right section at ${size.width.round()} px',
        (tester) async {
          await (await TestApp.create()).pump(tester, size: size);
          await goTo(tester, '/settings');
          Rect server() =>
              tester.getRect(find.textContaining('Сервер не підключено'));
          expect(server().top, greaterThan(size.height * 0.5));
          await goTo(tester, '/settings?part=server');
          await tester.pumpAndSettle();
          expect(server().top, lessThan(size.height * 0.5));
        },
        variant: TargetPlatformVariant.only(
          size.width > 600 ? TargetPlatform.windows : TargetPlatform.android,
        ),
      );
    }
  });

  test('the licences of the fonts and icons are part of the package', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final name in ['Inter-OFL', 'JetBrainsMono-OFL', 'Lucide-LICENSE']) {
      expect(
        await rootBundle.loadString('assets/fonts/$name.txt'),
        contains('Copyright'),
        reason: name,
      );
    }
  });

  group('the title bar', () {
    const channel = MethodChannel('ai_guardian/window');
    final calls = <Map<Object?, Object?>>[];
    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.arguments as Map<Object?, Object?>);
            return null;
          });
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    testWidgets(
      'follows the theme of the application',
      (tester) async {
        await (await TestApp.create()).pump(tester);
        final computer = defaultTargetPlatform != TargetPlatform.android;
        expect(calls, hasLength(computer ? 1 : 0));
        await tester.tap(find.byTooltip('Світла тема'));
        await tester.pumpAndSettle();
        expect(
          [for (final call in calls) call['background']],
          computer
              ? [
                  GuardianPalette.dark.canvas.toARGB32(),
                  GuardianPalette.light.canvas.toARGB32(),
                ]
              : isEmpty,
        );
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
        TargetPlatform.android,
      }),
    );
  });

  group('what a system can do', () {
    testWidgets(
      'decides about the camera, the clipboard and the processes',
      (tester) async {
        MobileScannerPlatform.instance = FakeCamera();
        final system = defaultTargetPlatform;
        final phone =
            system == TargetPlatform.android || system == TargetPlatform.iOS;
        final app = await TestApp.create();
        await app.pump(tester, size: const Size(1366, 900));
        expect(
          find.text('Перевірка процесів'),
          phone ? findsNothing : findsOneWidget,
        );

        await goTo(tester, '/qr');
        final camera = phone || system == TargetPlatform.macOS;
        expect(find.text('Камера'), camera ? findsOneWidget : findsNothing);
        // Only a phone starts the camera without a question.
        expect(
          find.byType(MobileScanner),
          phone ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('коди зчитуються із зображень'),
          camera ? findsNothing : findsOneWidget,
        );
        expect(
          find.text('Вставити зображення'),
          phone ? findsNothing : findsOneWidget,
        );

        await goTo(tester, '/processes');
        expect(
          find.text('Ця перевірка працює лише на комп’ютерах'),
          phone ? findsOneWidget : findsNothing,
        );
        expectNoErrors(tester, '$system');
      },
      variant: TargetPlatformVariant.all(excluding: {TargetPlatform.fuchsia}),
    );

    testWidgets(
      'an Apple system forgets a copied password by itself',
      (tester) async {
        const channel = MethodChannel('ai_guardian/clipboard');
        final calls = <MethodCall>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final clipboard = PasswordClipboard();
        await clipboard.copy('three-made-up-words');
        expect(calls.single.method, 'copySecret');
        expect(calls.single.arguments, {
          'text': 'three-made-up-words',
          'seconds': 60,
        });
        // No timer may be left that would read the clipboard later.
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      }),
    );
  });
}
