import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_guardian/app/design_system.dart';
import 'package:ai_guardian/services/scan_report.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'support.dart';

/// Draws every screen and its states with the real fonts. The other tests use
/// the square letters of Flutter, so only here a text has its real width.
///
/// With `--dart-define=PICTURES=<folder>` every screen is saved as a picture.
const _pictures = String.fromEnvironment('PICTURES');

const _fonts = {
  'Inter': ['Inter-Regular', 'Inter-Medium', 'Inter-SemiBold', 'Inter-Bold'],
  'Inter Display': ['InterDisplay-SemiBold'],
  'JetBrains Mono': ['JetBrainsMono-Regular', 'JetBrainsMono-Medium'],
  'Lucide': ['Lucide'],
};

/// Results of real checks, as this device saves them.
List<HistoryEntry> realChecks() {
  final samples = [
    for (final link in [
      'https://www.wikipedia.org/',
      'https://paypa1-secure.com/login',
      'https://privat24-bonus.top/card',
      'https://github.com/',
      'http://files.example.net/update.exe',
      'https://bit.ly/3xYz',
      'https://xn--80ak6aa92e.com/login',
      'https://login.microsoftonline.com.verify-account.top/',
      'https://diia.gov.ua/',
    ])
      ScanReport.fromVerdict(ScanKind.url, engine.analyzeUrl(link)),
    ScanReport.fromVerdict(
      ScanKind.email,
      engine.analyzeEmail(
        sender: 'security@privat-bank24.top',
        subject: 'Ваш рахунок заблоковано',
        body: 'Терміново підтвердіть дані: https://privat-bank24.top/login',
      ),
    ),
    ScanReport.fromVerdict(
      ScanKind.qr,
      engine.analyzeQr('WIFI:T:WPA;S:Cafe;P:12345678;;'),
    ),
  ];
  return [
    for (var index = 0; index < 60; index++)
      if (samples[index * 7 % samples.length] case final report)
        HistoryEntry(
          id: '$index',
          kind: report.kind,
          score: report.score,
          category: report.category,
          findings: report.findings,
          target: report.target,
          createdAt: DateTime.now().subtract(
            Duration(hours: index * index ~/ 3, minutes: 7 * index),
          ),
        ),
  ];
}

/// Never answers while [silent], so a screen keeps waiting.
class _Api extends FakeApi {
  bool silent = false;

  @override
  Future<Map<String, dynamic>> getMap(String path) =>
      silent ? Completer<Map<String, dynamic>>().future : super.getMap(path);

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) => silent
      ? Completer<Map<String, dynamic>>().future
      : super.post(path, body, timeout: timeout);
}

/// Runs frames without waiting for the end of all movement: busy indicators
/// and the line of the camera never stop.
Future<void> _settle(WidgetTester tester) =>
    pumpFor(tester, const Duration(milliseconds: 1200));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await _settle(tester);
  await tester.tap(finder.first);
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await _settle(tester);
}

/// Controls of a size for the finger or the pointer. Text that can only be
/// selected is no control.
class _ControlSize extends MinimumTapTargetGuideline {
  const _ControlSize({required super.size, required super.link});

  @override
  bool shouldSkipNode(SemanticsNode node) =>
      super.shouldSkipNode(node) ||
      node.getSemanticsData().flagsCollection.isReadOnly;
}

/// Every control has a name and is large enough.
Future<void> _expectUsable(WidgetTester tester, String name) async {
  final semantics = tester.ensureSemantics();
  await tester.pump();
  for (final guideline in [
    labeledTapTargetGuideline,
    _onPhone
        ? const _ControlSize(
            size: Size(48, 48),
            link:
                'https://support.google.com/accessibility/android/answer/7101858',
          )
        : const _ControlSize(
            size: Size(24, 24),
            link: 'https://www.w3.org/TR/WCAG22/#target-size-minimum',
          ),
  ]) {
    await expectLater(tester, meetsGuideline(guideline), reason: name);
  }
  semantics.dispose();
}

/// Examples in empty fields: the start is enough.
const _examples = {'https://example.com', 'https://guardian.example.com'};

/// No text ends with dots for want of room, and no word is torn apart.
void _expectWhole(WidgetTester tester, String name) {
  final broken = <String>{};
  void visit(RenderObject object) {
    if (object is RenderOffstage && object.offstage) return;
    if (object is RenderParagraph && object.hasSize) {
      final text = object.text.toPlainText();
      if (object.didExceedMaxLines && !_examples.contains(text)) {
        broken.add('cut: $text');
      }
      for (final token in RegExp(r'\S+').allMatches(text)) {
        // Addresses, paths and a hidden password break where the line ends.
        if (RegExp(r'\w[.@/\\]\w|•').hasMatch(token[0]!)) continue;
        for (final word in RegExp(r'[^\-—/]+').allMatches(token[0]!)) {
          final boxes = object.getBoxesForSelection(
            TextSelection(
              baseOffset: token.start + word.start,
              extentOffset: token.start + word.end,
            ),
          );
          if (boxes.any((box) => box.top >= boxes.first.bottom)) {
            broken.add('torn: ${word[0]} in $text');
          }
        }
      }
    }
    object.visitChildren(visit);
  }

  visit(tester.binding.renderViews.single);
  expect(broken, isEmpty, reason: name);
}

Future<void> _save(WidgetTester tester, String name) async {
  expectNoErrors(tester, name);
  _expectWhole(tester, name);
  await _expectUsable(tester, name);
  if (_pictures.isEmpty) return;
  // Tests draw shadows as solid shapes.
  debugDisableShadows = false;
  tester.binding.renderViews.single.visitChildren(_repaint);
  await tester.pump();
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(view.paintBounds);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_pictures/$name.png').writeAsBytes(data!.buffer.asUint8List());
  });
  debugDisableShadows = true;
}

void _repaint(RenderObject object) {
  object.markNeedsPaint();
  object.visitChildren(_repaint);
}

typedef _Shot = Future<void> Function(String name);

/// A server with a connected mailbox and three marked messages.
_Api _withMail() {
  final api = _Api();
  api.mail = {
    ...api.mail,
    ...FakeApi.connectedMail,
    'last_check_at': DateTime.now().toUtc().toIso8601String(),
    'checked': 128,
    'threats': 1,
    'suspicious': 2,
    'ai_consent': true,
  };
  for (final (id, score, sender, subject, signs) in [
    (
      'one',
      85,
      'security@privat-bank24.top',
      'Ваш рахунок заблоковано',
      ['LINK_TEXT_MISMATCH', 'URGENT_LANGUAGE'],
    ),
    (
      'two',
      36,
      'delivery@nova-poshta-track.example',
      'Посилка чекає на оплату доставки',
      ['DELIVERY_LURE'],
    ),
    (
      'three',
      31,
      'hr@example.net',
      'Рахунок за жовтень',
      ['FINANCIAL_REQUEST'],
    ),
  ]) {
    api.mailFindings.add({
      'id': id,
      'sender': sender,
      'subject': subject,
      'links': [sender.split('@').last],
      'risk_score': score,
      'risk_category': score > 60 ? 'High Risk' : 'Suspicious',
      'indicators': signs,
      'ai_report': null,
      'received_at': '2026-12-26T07:59:00Z',
      'created_at': '2026-12-26T08:00:00Z',
    });
  }
  return api;
}

/// What a person can meet besides the usual look of a page.
final _states = <String, Future<void> Function(WidgetTester, _Api, _Shot shot)>{
  'server': (tester, api, shot) async {
    await shot('overview_server');
    api.failure = apiFailure;
    await _tap(tester, find.byTooltip('Оновити'));
    await shot('overview_offline');
    await goTo(tester, '/history');
    await shot('history_offline');
    await goTo(tester, '/settings?part=server');
    await shot('settings_offline');
  },
  'waiting': (tester, api, shot) async {
    api.silent = true;
    await _tap(tester, find.byTooltip('Оновити'));
    await goTo(tester, '/history');
    await shot('history_waiting');
    await goTo(tester, '/link');
    await _type(tester, 'url-input', 'https://example.com/login');
    await _tap(tester, find.text('Перевірити адресу'));
    await shot('link_waiting');
  },
  'mail': (tester, api, shot) async {
    await goTo(tester, '/email');
    await shot('mail_connected');
    await _tap(tester, find.text('Ваш рахунок заблоковано'));
    await _tap(tester, find.text('Пояснити з Gemini'));
    await shot('mail_explained');
    await _tap(tester, find.byIcon(AppIcons.bell));
    await shot('notifications');
  },
  'assistant': (tester, api, shot) async {
    Future<void> ask(String question) async {
      await _type(tester, 'assistant-input', question);
      await _tap(tester, find.byIcon(AppIcons.arrowUp));
    }

    await goTo(tester, '/assistant');
    api.chat = {'answer': _markdown};
    await ask('Як перевірити домен посилання?');
    await pumpFor(tester, const Duration(seconds: 4));
    await shot('assistant_answer');
    api.failure = (path) => path.endsWith('/chat') ? apiFailure(path) : null;
    await ask('А що робити, якщо я вже ввів код?');
    await shot('assistant_error');
    api
      ..failure = null
      ..silent = true;
    await _tap(tester, find.text('Надіслати ще раз'));
    await shot('assistant_waiting');
  },
  'sources': (tester, api, shot) async {
    await _tap(tester, find.text('Gemini API'));
    await shot('source_gemini');
    await _tap(tester, find.byTooltip('Закрити'));
    await _tap(tester, find.text('Список блокування'));
    await shot('source_blocklist');
    await _tap(tester, find.byTooltip('Закрити'));
    final error = {
      'at': DateTime.now().toUtc().toIso8601String(),
      'code': 'invalid_key',
      'http_status': 400,
      'reason': 'API_KEY_INVALID',
    };
    for (final (name, answer) in [
      (
        'failed',
        FakeApi.safeBrowsing(
          'error',
          code: 'invalid_key',
          http: 400,
          reason: 'API_KEY_INVALID',
          error: error,
        ),
      ),
      (
        'works',
        FakeApi.safeBrowsing(
          'connected',
          http: 200,
          success: DateTime.now().toUtc().toIso8601String(),
          error: error,
        ),
      ),
    ]) {
      api.sources['safe_browsing'] = answer;
      await _tap(tester, find.byTooltip('Перевірити знову'));
      await shot('card_safe_browsing_$name');
      await _tap(tester, find.text('Google Safe Browsing'));
      await _tap(tester, find.text('Перевірити знову'));
      await shot('source_safe_browsing_$name');
      await _tap(tester, find.byTooltip('Закрити'));
    }
    await goTo(tester, '/settings?part=gemini');
    await _tap(tester, find.text('Перевірити підключення Gemini API'));
    await shot('settings_gemini');
  },
  'lesson': (tester, api, shot) async {
    final lesson = lessons.first;
    await goTo(tester, '/learning');
    await _tap(tester, find.text('Почати урок'));
    await shot('lesson_goals');
    await _tap(tester, find.text('Далі'));
    await shot('lesson_theory');
    for (var step = 0; step < lesson.sections.length + 1; step++) {
      await _tap(tester, find.text('Далі'));
    }
    await _tap(tester, find.text(lesson.practice.options.first.text.uk));
    await _tap(tester, find.text('Перевірити'));
    await shot('lesson_practice');
    await _tap(tester, find.text('Далі'));
    await _tap(tester, find.text('Далі'));
    for (final question in lesson.quiz) {
      await _tap(tester, find.text(question.options[question.answer].uk));
    }
    await shot('lesson_quiz');
    await _tap(tester, find.text('Показати результат'));
    await shot('lesson_result');
  },
  'device': (tester, api, shot) async {
    await goTo(tester, '/history');
    await _tap(tester, find.text('Цей пристрій'));
    await _tap(tester, find.textContaining('paypa1-secure').first);
    await shot('history_details');
    await _tap(tester, find.byTooltip('Закрити'));
    await _tap(tester, find.byTooltip('Видалити все'));
    await shot('history_confirm');
  },
};

/// The same without a server: every check runs on the device.
final _deviceStates =
    <String, Future<void> Function(WidgetTester, TestApp, _Shot shot)>{
      'first start': (tester, app, shot) async {
        await shot('overview_empty');
        await goTo(tester, '/history');
        await shot('history_empty');
        await goTo(tester, '/email');
        await shot('mail_no_server');
        await goTo(tester, '/assistant');
        await shot('assistant_guide');
        await goTo(tester, '/settings');
        await shot('settings_no_server');
      },
      'results': (tester, app, shot) async {
        await goTo(tester, '/link');
        await _type(tester, 'url-input', 'https://paypa1-secure.com/login');
        await _tap(tester, find.text('Перевірити адресу'));
        await shot('link_danger');
        await _type(tester, 'url-input', 'https://www.wikipedia.org/');
        await _tap(tester, find.text('Перевірити адресу'));
        await shot('link_unknown');
        await goTo(tester, '/email');
        await _type(tester, 'email-sender', 'security@privat-bank24.top');
        await _type(tester, 'email-subject', 'Ваш рахунок заблоковано');
        await _type(
          tester,
          'email-body',
          'Терміново підтвердіть дані картки: https://privat-bank24.top/login',
        );
        await _tap(tester, find.text('Перевірити повідомлення'));
        await shot('mail_manual');
      },
      'codes': (tester, app, shot) async {
        await goTo(tester, '/qr');
        if (find.text('Фото або текст').evaluate().isNotEmpty) {
          await _tap(tester, find.text('Фото або текст'));
        }
        await _type(tester, 'qr-content', 'https://privat24-bonus.top/card');
        await _tap(tester, find.text('Перевірити вміст'));
        await shot('qr_danger');
      },
      'passwords': (tester, app, shot) async {
        app.breaches.leaks = 18423;
        await goTo(tester, '/password');
        await _type(tester, 'password-input', 'Facebook2024!');
        await _type(tester, 'password-service', 'Facebook');
        await shot('password_weak');
        await _tap(tester, find.text('Перевірити на витоки'));
        await shot('password_leaked');
        app.breaches.leaks = 0;
        await _type(tester, 'password-input', r'vK9#tR2!mQ7$zL4&wX8n');
        await shot('password_strong');
      },
      'processes': (tester, app, shot) async {
        await goTo(tester, '/processes');
        if (_onPhone) return shot('processes_phone');
        await _tap(tester, find.text('Перевірити процеси'));
        await shot('processes_found');
        await _tap(tester, find.text('svchost.exe').first);
        await shot('processes_details');
      },
    };

bool get _onPhone => defaultTargetPlatform == TargetPlatform.android;

const _markdown = '''
**Домен** — це частина адреси перед першою косою рискою. Читайте її справа наліво.

## Що перевірити

1. Знайдіть останню крапку: `privat24.ua`, а не `privat24.ua.verify.top`.
2. Порівняйте кожну літеру з офіційною адресою.
3. Не відкривайте скорочені посилання з листів.

| Адреса | Чия вона |
|---|---|
| `privat24.ua` | банку |
| `privat24-bonus.top` | невідомо чия |

```python
from urllib.parse import urlsplit
print(urlsplit("https://privat24-bonus.top/card").hostname)
```

> Якщо сумніваєтеся, відкрийте сайт через закладку.
''';

void main() {
  final camera = MobileScannerPlatform.instance;
  const processes = MethodChannel('ai_guardian/process_scanner');
  setUp(() {
    MobileScannerPlatform.instance = FakeCamera();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          processes,
          (_) async => {
            'unreadable': 41,
            'processes': [
              for (final (pid, name, folder, reasons) in [
                (4120, 'explorer.exe', r'C:\Windows', <String>[]),
                (980, 'svchost.exe', r'C:\Windows\System32', <String>[]),
                (
                  7312,
                  'svchost.exe',
                  r'C:\Users\Olena\AppData\Local\Temp',
                  ['writableLocation', 'systemNameElsewhere'],
                ),
                (
                  9004,
                  'installer.exe',
                  r'C:\Users\Olena\Downloads',
                  ['writableLocation'],
                ),
                for (var index = 0; index < 26; index++)
                  (
                    10000 + index * 4,
                    'program$index.exe',
                    r'C:\Program Files\Vendor\Application with a long name',
                    <String>[],
                  ),
              ])
                {
                  'pid': pid,
                  'name': name,
                  'path': '$folder\\$name',
                  'reasons': reasons,
                },
            ],
          },
        );
  });
  tearDown(() {
    MobileScannerPlatform.instance = camera;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(processes, null);
  });

  setUpAll(() async {
    for (final MapEntry(key: family, value: files) in _fonts.entries) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(
          File(
            'assets/fonts/$file.ttf',
          ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
        );
      }
      await loader.load();
    }
  });

  TargetPlatformVariant platformOf(Size size) => TargetPlatformVariant.only(
    size.width > 600 ? TargetPlatform.windows : TargetPlatform.android,
  );
  String nameOf(Size size, bool dark) =>
      '${size.width.round()}x${size.height.round()}_${dark ? 'dark' : 'light'}';

  void useTextScale(WidgetTester tester, double scale) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  for (final dark in [true, false]) {
    for (final (size, scale) in const [
      (Size(1536, 864), 1.0),
      (Size(1536, 2300), 1.0),
      (Size(411, 914), 1.0),
      (Size(411, 3000), 1.0),
      // A small phone with the largest common text.
      (Size(360, 4000), 1.3),
    ]) {
      testWidgets('every page ${nameOf(size, dark)}', (tester) async {
        useTextScale(tester, scale);
        final app = await TestApp.create(
          api: FakeApi(),
          entries: realChecks(),
          preferences: {'dark_theme': dark},
        );
        await app.pump(tester, size: size);
        await tapVisible(tester, find.text('Цей пристрій'));
        for (final page in pagePaths) {
          await goTo(tester, page);
          await _save(tester, '${nameOf(size, dark)}_${page.substring(1)}');
        }
      }, variant: platformOf(size));
    }

    for (final (size, scale) in const [
      (Size(1366, 1000), 1.0),
      (Size(393, 1100), 1.0),
      (Size(360, 1400), 1.3),
    ]) {
      Future<TestApp> start(WidgetTester tester, FakeApi? api) async {
        useTextScale(tester, scale);
        final app = await TestApp.create(
          api: api,
          entries: api == null ? const [] : realChecks(),
          preferences: {'dark_theme': dark},
        );
        await app.pump(tester, size: size);
        return app;
      }

      for (final MapEntry(key: name, value: show) in _states.entries) {
        testWidgets('state $name ${nameOf(size, dark)}', (tester) async {
          final api = name == 'mail' ? _withMail() : _Api();
          await start(tester, api);
          await show(
            tester,
            api,
            (shot) => _save(tester, '${nameOf(size, dark)}_$shot'),
          );
          await tester.pumpWidget(const SizedBox());
        }, variant: platformOf(size));
      }
      for (final MapEntry(key: name, value: show) in _deviceStates.entries) {
        testWidgets('state $name ${nameOf(size, dark)}', (tester) async {
          await show(
            tester,
            await start(tester, null),
            (shot) => _save(tester, '${nameOf(size, dark)}_$shot'),
          );
          await tester.pumpWidget(const SizedBox());
        }, variant: platformOf(size));
      }
    }
  }
}
