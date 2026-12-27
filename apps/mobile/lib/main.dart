import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app_shell.dart';
import 'app/design_system.dart';
import 'app/mac_menu.dart';
import 'app/mail.dart';
import 'app/providers.dart';
import 'app/strings.dart';
import 'screens/assistant_page.dart';
import 'screens/dashboard_page.dart';
import 'screens/email_page.dart';
import 'screens/history_page.dart';
import 'screens/learning_page.dart';
import 'screens/link_scanner_page.dart';
import 'screens/password_page.dart';
import 'screens/process_safety_page.dart';
import 'screens/qr_scanner_page.dart';
import 'screens/settings_page.dart';
import 'services/assistant_guide.dart';
import 'services/device_history.dart';
import 'services/lessons.dart';
import 'services/secret_store.dart';
import 'services/security_engine.dart';
import 'services/settings_file.dart';
import 'services/title_bar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // A browser cannot tell whether somebody uses a screen reader. Without this
  // the page would be one empty picture for it. On a phone it breaks the fields
  // for a finger, and Flutter has a button there that switches it on.
  if (kIsWeb && !GuardianTheme.touch) {
    SemanticsBinding.instance.ensureSemantics();
  }
  LicenseRegistry.addLicense(_fontLicenses);
  try {
    final container = await createContainer();
    runApp(
      UncontrolledProviderScope(
        container: container,
        child: const AiGuardianApp(),
      ),
    );
  } on Object catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'AI Guardian',
        context: ErrorDescription('while starting the application'),
      ),
    );
    runApp(const _StartupFailure());
  }
}

/// The licences of the fonts and the icons, for the page with all licences.
Stream<LicenseEntry> _fontLicenses() async* {
  for (final (name, file) in const [
    ('Inter', 'Inter-OFL'),
    ('JetBrains Mono', 'JetBrainsMono-OFL'),
    ('Lucide', 'Lucide-LICENSE'),
  ]) {
    yield LicenseEntryWithLineBreaks([
      name,
    ], await rootBundle.loadString('assets/fonts/$file.txt'));
  }
}

/// Loads everything the first screen needs, so it opens without placeholders.
///
/// An integration test passes its own [historyFolder] to leave the saved checks
/// of the person alone.
Future<ProviderContainer> createContainer({Directory? historyFolder}) async {
  const secrets = SystemSecretStore();
  await _repairSettings();
  final preferences = await SharedPreferences.getInstance();
  final (engine, guide, lessons, history, token, key) = await (
    SecurityEngine.load(rootBundle),
    AssistantGuide.load(rootBundle),
    Lesson.load(rootBundle),
    _openHistory(historyFolder, preferences),
    _readToken(secrets),
    _readDeviceKey(secrets),
  ).wait;
  await history.deleteOlderThan(
    preferences.getInt(RetentionController.key) ?? 0,
  );
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(preferences),
      secretStoreProvider.overrideWithValue(secrets),
      startupTokenProvider.overrideWithValue(token),
      startupDeviceKeyProvider.overrideWithValue(key),
      securityEngineProvider.overrideWithValue(engine),
      assistantGuideProvider.overrideWithValue(guide),
      lessonsProvider.overrideWithValue(lessons),
      deviceHistoryProvider.overrideWithValue(history),
    ],
  );
}

/// A failure here is only reported: the settings may be readable all the same.
Future<void> _repairSettings() async {
  if (kIsWeb || !(Platform.isWindows || Platform.isLinux)) return;
  try {
    await repairSettings(await getApplicationSupportDirectory());
  } on FileSystemException catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'AI Guardian',
        context: ErrorDescription('while checking the settings file'),
      ),
    );
  }
}

Future<DeviceHistory> _openHistory(
  Directory? folder,
  SharedPreferences preferences,
) async {
  if (kIsWeb) return DeviceHistory.inBrowser(preferences);
  final directory = folder ?? await getApplicationSupportDirectory();
  return DeviceHistory.open(await Directory(directory.path).create());
}

/// The checks do not depend on the token, so a locked or damaged key store
/// only means that the token has to be entered again.
Future<String> _readToken(SecretStore secrets) async {
  try {
    return await secrets.read();
  } on Exception catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'AI Guardian',
        context: ErrorDescription('while reading the access token'),
      ),
    );
    return '';
  }
}

/// Without the key store a new key is used until the application is closed.
Future<String> _readDeviceKey(SecretStore secrets) async {
  try {
    final saved = await secrets.readDeviceKey();
    if (saved.isNotEmpty) return saved;
    final key = SecretStore.newDeviceKey();
    await secrets.writeDeviceKey(key);
    return key;
  } on Exception catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'AI Guardian',
        context: ErrorDescription('while reading the key of this device'),
      ),
    );
    return SecretStore.newDeviceKey();
  }
}

GoRouter _createRouter() => GoRouter(
  initialLocation: AppShell.home,
  onException: (_, state, router) => router.go(AppShell.home),
  routes: [
    ShellRoute(
      builder: (context, state, child) =>
          AppShell(location: state.uri.path, child: child),
      routes: [
        _route('/dashboard', (_) => const DashboardPage()),
        _route(
          '/link',
          (state) => UrlScannerPage(initialUrl: state.extra as String?),
        ),
        _route('/email', (_) => const EmailPage()),
        _route('/qr', (_) => const QrScannerPage()),
        _route('/password', (_) => const PasswordPage()),
        _route('/assistant', (_) => const AssistantPage()),
        _route('/history', (_) => const HistoryPage()),
        _route('/learning', (_) => const LearningPage()),
        _route(
          '/settings',
          (state) => SettingsPage(
            part: SettingsPart.values
                .asNameMap()[state.uri.queryParameters['part']],
          ),
        ),
        _route('/processes', (_) => const ProcessSafetyPage()),
      ],
    ),
  ],
);

GoRoute _route(String path, Widget Function(GoRouterState state) builder) =>
    GoRoute(
      path: path,
      pageBuilder: (context, state) => CustomTransitionPage<void>(
        key: state.pageKey,
        child: builder(state),
        transitionDuration: Motion.of(context, Motion.normal),
        reverseTransitionDuration: Motion.of(context, Motion.fast),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          if (Motion.reduced(context)) return child;
          return FadeTransition(
            opacity: animation.drive(CurveTween(curve: Motion.curve)),
            // The page that leaves must not shine through the new one.
            child: ColoredBox(color: context.palette.background, child: child),
          );
        },
      ),
    );

class AiGuardianApp extends ConsumerStatefulWidget {
  const AiGuardianApp({super.key});

  @override
  ConsumerState<AiGuardianApp> createState() => _AiGuardianAppState();
}

class _AiGuardianAppState extends ConsumerState<AiGuardianApp> {
  late final GoRouter _router = _createRouter();

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      darkThemeProvider,
      (_, dark) =>
          paintTitleBar(dark ? GuardianPalette.dark : GuardianPalette.light),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ukrainian = ref.watch(localeProvider);
    // The mail check must run on every screen, not only on its own.
    ref.listen(mailProvider, (_, _) {});
    final reduceMotion = ref.watch(reduceMotionProvider);
    final app = MaterialApp.router(
      title: 'AI Guardian',
      debugShowCheckedModeBanner: false,
      theme: GuardianTheme.light,
      darkTheme: GuardianTheme.dark,
      themeMode: ref.watch(darkThemeProvider)
          ? ThemeMode.dark
          : ThemeMode.light,
      locale: Locale(ukrainian ? 'uk' : 'en'),
      supportedLocales: const [Locale('uk'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: _router,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations: media.disableAnimations || reduceMotion,
          ),
          // For the navigation bar, and for the wide layout without an app bar.
          child: AnnotatedRegion(
            value: Theme.of(context).appBarTheme.systemOverlayStyle!,
            child: child!,
          ),
        );
      },
    );
    return MacMenu(open: _router.go, child: app);
  }
}

class _StartupFailure extends StatelessWidget {
  const _StartupFailure();

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: GuardianTheme.dark,
    home: Scaffold(
      body: EmptyState(
        icon: AppIcons.circleAlert,
        title: 'AI Guardian',
        message: [
          for (final strings in const [AppStrings(true), AppStrings(false)])
            kIsWeb ? strings.startupFailedInBrowser : strings.startupFailed,
        ].join('\n\n'),
      ),
    ),
  );
}
