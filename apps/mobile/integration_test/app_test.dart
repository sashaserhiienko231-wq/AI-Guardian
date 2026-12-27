import 'dart:io';
import 'dart:ui' as ui;

import 'package:ai_guardian/app/app_shell.dart';
import 'package:ai_guardian/app/design_system.dart';
import 'package:ai_guardian/app/gemini.dart';
import 'package:ai_guardian/app/learning_progress.dart';
import 'package:ai_guardian/app/mail.dart';
import 'package:ai_guardian/app/providers.dart';
import 'package:ai_guardian/main.dart';
import 'package:ai_guardian/services/api_client.dart';
import 'package:ai_guardian/services/mail_notifier.dart';
import 'package:ai_guardian/services/process_scanner.dart';
import 'package:ai_guardian/services/qr_image.dart';
import 'package:ai_guardian/services/scan_report.dart';
import 'package:ai_guardian/services/secret_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zxing2/qrcode.dart';

/// Runs the real application with its real plugins and files, on a computer, a
/// phone or a simulator:
///
///     flutter test integration_test -d windows
///
/// A browser has its own test, `browser_test.py`.
///
/// To include the scenarios that need the backend, start it and add
/// `--dart-define=TEST_SERVER=http://127.0.0.1:8000` and
/// `--dart-define=TEST_TOKEN=<API_AUTH_TOKEN of that test server>`.
const _server = String.fromEnvironment('TEST_SERVER');
const _token = String.fromEnvironment('TEST_TOKEN');
final _isPhone = Platform.isAndroid || Platform.isIOS;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Settings of the installed application stay untouched.
  SharedPreferences.setPrefix('integration_test.');

  late Directory folder;
  late ProviderContainer container;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('ai_guardian_test');
    await (await SharedPreferences.getInstance()).clear();
  });
  tearDown(() async {
    await (await SharedPreferences.getInstance()).clear();
    await folder.delete(recursive: true);
  });

  Future<void> start(WidgetTester tester) async {
    // A restart closes the application first. Two of them cannot share the menu of a Mac.
    await tester.pumpWidget(const SizedBox());
    container = await createContainer(historyFolder: folder);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: const AiGuardianApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> goTo(WidgetTester tester, String path, [Object? extra]) async {
    GoRouter.of(tester.element(find.byType(AppShell))).go(path, extra: extra);
    await tester.pumpAndSettle();
  }

  testWidgets('every screen opens with real data in both themes', (
    tester,
  ) async {
    await start(tester);
    for (final brightness in Brightness.values) {
      container
          .read(darkThemeProvider.notifier)
          .set(brightness == Brightness.dark);
      for (final path in [
        '/dashboard', '/link', '/email', '/password', '/processes', //
        '/assistant', '/learning', '/history', '/settings',
      ]) {
        await goTo(tester, path);
        final heading = find.byType(PageHeading);
        expect(heading, findsOneWidget, reason: path);
        expect(Theme.of(tester.element(heading)).brightness, brightness);
        expect(tester.takeException(), isNull, reason: path);
      }
    }
  });

  testWidgets('checks survive a restart of the application', (tester) async {
    await start(tester);
    await goTo(tester, '/link', 'https://paypa1-secure.com/login?token=secret');
    await tester.pumpAndSettle();
    expect(find.text('Підозріло'), findsWidgets);

    final file = File('${folder.path}${Platform.pathSeparator}history.json');
    final saved = await file.readAsString();
    expect(saved, contains('paypa1-secure.com'));
    expect(saved, isNot(contains('token=secret')));

    await start(tester);
    await goTo(tester, '/history');
    expect(find.text('paypa1-secure.com'), findsOneWidget);
  });

  testWidgets('a code is read from a picture and checked', (tester) async {
    final matrix = Encoder.encode(
      'https://xn--80ak6aa92e.com/login',
      ErrorCorrectionLevel.m,
    ).matrix!;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawPaint(Paint()..color = Colors.white)
      ..translate(40, 40)
      ..scale(8);
    for (var x = 0; x < matrix.width; x++) {
      for (var y = 0; y < matrix.height; y++) {
        if (matrix.get(x, y) == 1) {
          canvas.drawRect(
            Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
            Paint(),
          );
        }
      }
    }
    final side = matrix.width * 8 + 80;
    final content = await tester.runAsync(() async {
      final image = await recorder.endRecording().toImage(side, side);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return QrImage.decode(data!.buffer.asUint8List());
    });
    expect(content, 'https://xn--80ak6aa92e.com/login');

    await start(tester);
    final report = await container.read(scanServiceProvider).scanQr(content!);
    expect(report.level, isNot(RiskLevel.low));
    expect(container.read(deviceHistoryProvider).length, 1);
  });

  testWidgets('the token is kept by the protected storage of the system', (
    tester,
  ) async {
    const store = SystemSecretStore();
    final previous = await store.read();
    addTearDown(() => store.write(previous));
    await store.write('integration-test-value');
    expect(await store.read(), 'integration-test-value');
    await store.write('');
    expect(await store.read(), '');
  });

  testWidgets(
    'a second copy closes and leaves the history alone',
    (tester) async {
      await start(tester);
      await container
          .read(scanServiceProvider)
          .scanUrl('https://paypa1.com/login');
      final file = File('${folder.path}${Platform.pathSeparator}history.json');
      final before = await file.readAsString();

      // Two copies at once, because people also click twice.
      final copies = await Future.wait([
        for (var i = 0; i < 2; i++)
          Process.start(Platform.resolvedExecutable, const []),
      ]);
      for (final copy in copies) {
        final code = await copy.exitCode.timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            copy.kill();
            return -1;
          },
        );
        expect(code, 0, reason: 'a second copy must not keep running');
      }
      expect(await file.readAsString(), before);
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsOneWidget);
      // macOS itself opens an application only once.
    },
    skip: !Platform.isWindows && !Platform.isLinux,
  );

  testWidgets('a computer lists its running programs', (tester) async {
    final report = await const ProcessScanner().scan();
    expect(report.checked, greaterThan(10));
    for (final process in report.processes) {
      // Linux lets a program choose its own name.
      if (!Platform.isLinux) expect(process.path, endsWith(process.name));
      expect(process.processId, isPositive);
      expect(process.processId, isNot(pid));
      expect(process.isSuspicious, process.reasons.isNotEmpty);
    }
    // Only the call itself is checked: the clipboard belongs to the person.
    await QrImage.fromClipboard();
  }, skip: _isPhone);

  testWidgets('the notifications of the system are connected', (tester) async {
    final before = FlutterError.onError;
    final problems = <FlutterErrorDetails>[];
    FlutterError.onError = problems.add;
    await SystemMailNotifier().show(threats: const [], uk: true);
    FlutterError.onError = before;
    expect(problems, isEmpty);
    // The regular check of a phone; a computer ignores both calls.
    await SystemMailNotifier().schedule(enabled: true, minutes: 15);
    await SystemMailNotifier().schedule(enabled: false, minutes: 15);
  });

  testWidgets('a leaked password is recognised by the real service', (
    tester,
  ) async {
    await start(tester);
    final service = container.read(breachCheckProvider);
    final leaks = await tester.runAsync(() => service.count('password123'));
    expect(leaks, greaterThan(100000));
    final own = await tester.runAsync(
      () =>
          service.count('Vj9!${DateTime.now().microsecondsSinceEpoch}-лелека'),
    );
    expect(own, 0);
  });

  testWidgets('the application works with a running server', (tester) async {
    await start(tester);
    const store = SystemSecretStore();
    final previous = await store.read();
    addTearDown(() => store.write(previous));

    final controller = container.read(serverProvider.notifier);
    await controller.save(const ServerSettings(url: _server, token: 'wrong'));
    await expectLater(
      checkServer(container.read(apiProvider)),
      throwsA(anything),
    );
    expect(
      container.read(apiConnectivityProvider),
      ApiConnectivity.unauthorized,
    );

    await controller.save(const ServerSettings(url: _server, token: _token));
    await checkServer(container.read(apiProvider));
    expect(container.read(apiConnectivityProvider), ApiConnectivity.connected);

    final report = await container
        .read(scanServiceProvider)
        .scanUrl('https://paypa1-secure.com/login');
    expect(report.engine, ScanEngine.server);
    expect(report.serverProblem, isNull);
    expect(report.level, RiskLevel.high);

    // Without a key and a Google project the application says so, and no more.
    await container.read(geminiProvider.notifier).check();
    final gemini = container.read(geminiProvider);
    expect(gemini.report!.ok, isFalse);
    expect(gemini.report!.errorCode, 'not_configured');
    expect(gemini.report!.answers, isEmpty);
    await container.read(mailProvider.notifier).refresh();
    final mail = container.read(mailProvider).status!;
    expect(mail.configured, isFalse);
    expect(mail.missing, contains('GOOGLE_CLIENT_ID'));

    final progress = container.read(learningProgressProvider.notifier);
    expect(
      await progress.complete('ransomware', (correct: 3, total: 3)),
      isNull,
    );
    final stored = await container
        .read(apiProvider)
        .getMap('/api/v1/learning/progress');
    expect(stored['completed_lessons'], contains('ransomware'));

    container.read(serverHistoryProvider.notifier).useServer(true);
    for (final path in ['/dashboard', '/history', '/learning']) {
      await goTo(tester, path);
      expect(tester.takeException(), isNull, reason: path);
    }
    await goTo(tester, '/history');
    expect(find.text('paypa1-secure.com'), findsWidgets);

    // The server disappears: the rules of the device go on.
    await controller.save(
      const ServerSettings(url: 'http://127.0.0.1:9', token: _token),
    );
    final alone = await container
        .read(scanServiceProvider)
        .scanUrl('https://paypa1-secure.com/login');
    expect(alone.engine, ScanEngine.device);
    expect(alone.serverProblem, isNotNull);
    expect(alone.level, RiskLevel.high);
  }, skip: _server.isEmpty);
}
