import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app_shell.dart';
import 'app/auth_redirect.dart';
import 'app/design_system.dart';
import 'app/providers.dart';
import 'screens/assistant_page.dart';
import 'screens/dashboard_page.dart';
import 'screens/history_page.dart';
import 'screens/learning_page.dart';
import 'screens/password_page.dart';
import 'screens/process_safety_page.dart';
import 'screens/protection_center_page.dart';
import 'screens/qr_scanner_page.dart';
import 'screens/scanner_pages.dart';
import 'screens/settings_page.dart';
import 'screens/auth_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      child: const AiGuardianApp(),
    ),
  );
}

GoRouter _createRouter(ValueNotifier<AuthStatus> authStatus) => GoRouter(
  initialLocation: '/dashboard',
  refreshListenable: authStatus,
  redirect: (context, state) => authRedirect(authStatus.value, state.uri),
  routes: [
    GoRoute(path: '/login', builder: (context, state) => const AuthPage()),
    ShellRoute(
      builder: (context, state, child) =>
          AppShell(location: state.uri.path, child: child),
      routes: [
        _route('/dashboard', const DashboardPage()),
        _route('/link', const UrlScannerPage()),
        _route('/email', const EmailPage()),
        _route('/qr', const QrScannerPage()),
        _route('/password', const PasswordPage()),
        GoRoute(
          path: '/assistant',
          builder: (context, state) {
            final extra = state.extra;
            final token = extra is Map ? extra['scan_context_token'] : null;
            return AssistantPage(
              scanContextToken: token is String ? token : null,
            );
          },
        ),
        _route('/history', const HistoryPage()),
        _route('/learning', const LearningPage()),
        _route('/settings', const SettingsPage()),
        _route('/processes', const ProcessSafetyPage()),
        _route('/protection', const ProtectionCenterPage()),
      ],
    ),
  ],
);

GoRoute _route(String path, Widget child) => GoRoute(
  path: path,
  pageBuilder: (context, state) => CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 160),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.012),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  ),
);

class AiGuardianApp extends ConsumerStatefulWidget {
  const AiGuardianApp({super.key});

  @override
  ConsumerState<AiGuardianApp> createState() => _AiGuardianAppState();
}

class _AiGuardianAppState extends ConsumerState<AiGuardianApp>
    with WidgetsBindingObserver {
  late final ValueNotifier<AuthStatus> _authStatus;
  late final GoRouter _router;
  late final ProviderSubscription<AuthState> _authSubscription;
  Timer? _connectivityTimer;

  @override
  void initState() {
    super.initState();
    _authStatus = ValueNotifier(ref.read(authStateProvider).status);
    _router = _createRouter(_authStatus);
    _authSubscription = ref.listenManual<AuthState>(authStateProvider, (
      previous,
      next,
    ) {
      _authStatus.value = next.status;
    });
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      unawaited(ref.read(apiProvider).checkConnectivity());
      unawaited(ref.read(authStateProvider.notifier).restore());
      _startConnectivityChecks();
    });
  }

  void _startConnectivityChecks() {
    _connectivityTimer?.cancel();
    _connectivityTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) => unawaited(ref.read(apiProvider).checkConnectivity()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(apiProvider).checkConnectivity());
      _startConnectivityChecks();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _connectivityTimer?.cancel();
      _connectivityTimer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivityTimer?.cancel();
    _authSubscription.close();
    _router.dispose();
    _authStatus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authStateProvider);
    if (auth.status == AuthStatus.initializing) {
      return const MaterialApp(
        home: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp.router(
      title: 'AI Guardian',
      debugShowCheckedModeBanner: false,
      theme: GuardianTheme.light(),
      darkTheme: GuardianTheme.dark(),
      themeMode: themeMode,
      routerConfig: _router,
    );
  }
}
