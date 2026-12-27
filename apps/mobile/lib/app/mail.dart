import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/mail_notifier.dart';
import '../services/mail_protection.dart';
import 'providers.dart';
import 'strings.dart';

final mailNotifierProvider = Provider<MailNotifier>(
  (ref) => SystemMailNotifier(),
);

/// Opens the sign-in page of Google in the browser of the person.
final pageOpenerProvider = Provider<Future<bool> Function(Uri page)>(
  (ref) => (page) async {
    try {
      return await launchUrl(page, mode: LaunchMode.externalApplication);
    } on PlatformException {
      return false;
    }
  },
);

enum MailActivity { none, connecting, checking, changing }

class MailState {
  const MailState({
    this.status,
    this.findings = const [],
    this.activity = MailActivity.none,
    this.explaining = const {},
    this.error,
    this.signInPage,
  });

  /// Null while the server has not answered yet.
  final MailStatus? status;
  final List<MailFinding> findings;
  final MailActivity activity;

  /// Findings that Gemini is explaining now.
  final Set<String> explaining;
  final Object? error;

  /// The page of Google that was opened. A browser may have blocked its window,
  /// and the application cannot know that.
  final Uri? signInPage;

  bool get busy => activity != MailActivity.none;

  MailState copyWith({
    MailStatus? status,
    List<MailFinding>? findings,
    MailActivity? activity,
    Set<String>? explaining,
    Object? Function()? error,
    Uri? signInPage,
  }) => MailState(
    status: status ?? this.status,
    findings: findings ?? this.findings,
    activity: activity ?? this.activity,
    explaining: explaining ?? this.explaining,
    error: error == null ? this.error : error(),
    signInPage: signInPage,
  );
}

/// The connected mailbox, checked regularly while the application is open.
class MailController extends Notifier<MailState> {
  static const _pause = Duration(minutes: 2);
  static const _signInPause = Duration(seconds: 3);
  static const _signInTime = Duration(minutes: 10);

  Timer? _signIn;
  int _generation = 0;

  @override
  MailState build() {
    final api = ref.watch(apiProvider);
    _generation++;
    if (api.isConfigured) {
      final regular = Timer.periodic(_pause, (_) {
        final status = state.status;
        // Only when there can be something new: every question wakes a server
        // that sleeps, and its database.
        if (status == null ||
            status.connected && (status.push || status.isDue(DateTime.now()))) {
          _sync(quiet: true);
        }
      });
      ref.onDispose(regular.cancel);
      unawaited(Future(() => _sync(quiet: true)));
    }
    ref.onDispose(() => _signIn?.cancel());
    return const MailState();
  }

  /// Runs [action] and applies its result unless the server was changed.
  Future<void> _run(
    MailActivity activity,
    Future<MailState> Function() action, {
    bool quiet = false,
  }) async {
    if (state.busy || !ref.read(apiProvider).isConfigured) return;
    final generation = _generation;
    if (!quiet) state = state.copyWith(activity: activity, error: () => null);
    MailState? next;
    Object? failure;
    try {
      next = await action();
    } on Exception catch (error) {
      failure = error;
    }
    if (!ref.mounted || generation != _generation) return;
    if (quiet && state.busy) return;
    if (next != null) {
      state = next;
    } else if (!quiet || state.status == null) {
      state = state.copyWith(activity: MailActivity.none, error: () => failure);
    }
  }

  ApiClient get _api => ref.read(apiProvider);

  Future<MailState> _loaded(ApiClient api, MailStatus status) async {
    final findings = status.connected
        ? await loadFindings(api)
        : <MailFinding>[];
    // The person is looking at the list, so nothing has to be announced.
    await takeNewThreats(ref.read(sharedPreferencesProvider), findings);
    return MailState(status: status, findings: findings);
  }

  Future<void> _sync({bool quiet = false}) =>
      _run(MailActivity.checking, () async {
        final (:status, :findings) = await syncMail(
          api: _api,
          preferences: ref.read(sharedPreferencesProvider),
          notifier: ref.read(mailNotifierProvider),
          uk: ref.read(localeProvider),
        );
        return MailState(status: status, findings: findings);
      }, quiet: quiet);

  Future<void> refresh() => _sync();

  Future<void> check() => _run(MailActivity.checking, () async {
    final api = _api;
    return _loaded(
      api,
      MailStatus(
        await api.post(
          '/api/v1/mail/check',
          const {},
          timeout: mailCheckTimeout,
        ),
      ),
    );
  });

  /// Starts the sign-in and waits until Google has sent the person back.
  Future<void> connect() async {
    if (state.busy) return;
    final generation = _generation;
    state = state.copyWith(
      activity: MailActivity.connecting,
      error: () => null,
    );
    try {
      // Without a saved key the mailbox could not be found after a restart.
      final secrets = ref.read(secretStoreProvider);
      final key = ref.read(deviceKeyProvider);
      if (await secrets.readDeviceKey() != key) {
        await secrets.writeDeviceKey(key);
      }
      if (!ref.mounted || generation != _generation) return;
      final api = _api;
      final answer = await api.post('/api/v1/mail/connect', const {});
      final page = Uri.tryParse(answer['auth_url']?.toString() ?? '');
      // A password must never be typed on a page that the server invented.
      if (page == null ||
          page.scheme != 'https' ||
          page.host != 'accounts.google.com') {
        throw const FormatException('Not a sign-in page of Google');
      }
      final opened = await ref.read(pageOpenerProvider)(page);
      if (!opened) throw const BrowserFailure();
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(signInPage: page);
      final started = DateTime.now();
      _signIn?.cancel();
      _signIn = Timer.periodic(
        _signInPause,
        (timer) => _awaitSignIn(api, started, timer),
      );
    } on Exception catch (error) {
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(activity: MailActivity.none, error: () => error);
    }
  }

  Future<void> _awaitSignIn(
    ApiClient api,
    DateTime started,
    Timer timer,
  ) async {
    MailStatus? status;
    try {
      status = MailStatus(await api.getMap('/api/v1/mail/status'));
    } on Exception {
      // The connection may return while the person is still in the browser.
    }
    if (!timer.isActive) return;
    if (status != null && status.connected && status.active) {
      timer.cancel();
      state = MailState(status: status);
      await check();
      await _schedule();
    } else if (status != null && status.awaitsCode) {
      timer.cancel();
      state = MailState(status: status);
    } else if (DateTime.now().difference(started) > _signInTime) {
      cancelSignIn();
    }
  }

  /// Sends the number that the browser shows after the sign-in.
  Future<void> confirm(String code) async {
    if (state.busy) return;
    final generation = _generation;
    final api = _api;
    state = state.copyWith(activity: MailActivity.changing, error: () => null);
    MailStatus? status;
    Object? failure;
    try {
      status = MailStatus(
        await api.post('/api/v1/mail/confirm', {'code': code}),
      );
    } on Exception catch (error) {
      failure = error;
      try {
        // After too many wrong numbers the sign-in has to be started again.
        status = MailStatus(await api.getMap('/api/v1/mail/status'));
      } on Exception {
        // The first failure is the one to explain.
      }
    }
    if (!ref.mounted || generation != _generation) return;
    state = MailState(status: status ?? state.status, error: failure);
    if (status?.connected ?? false) {
      await check();
      await _schedule();
    }
  }

  void cancelSignIn() {
    _signIn?.cancel();
    if (state.activity == MailActivity.connecting) {
      state = state.copyWith(activity: MailActivity.none);
    }
  }

  Future<void> change({bool? autoCheck, int? interval, bool? aiConsent}) async {
    await _run(MailActivity.changing, () async {
      final api = _api;
      return _loaded(
        api,
        MailStatus(
          await api.post('/api/v1/mail/settings', {
            'auto_check': ?autoCheck,
            'interval_minutes': ?interval,
            'ai_consent': ?aiConsent,
          }),
        ),
      );
    });
    await _schedule();
  }

  Future<void> explain(String id) => _change(id, () async {
    final item = MailFinding(
      await _api.post(
        '/api/v1/mail/findings/$id/explain',
        const {},
        timeout: mailCheckTimeout,
      ),
    );
    return [
      for (final finding in state.findings) finding.id == id ? item : finding,
    ];
  });

  Future<void> delete(String id) => _change(id, () async {
    await _api.delete('/api/v1/mail/findings/$id');
    return [
      for (final finding in state.findings)
        if (finding.id != id) finding,
    ];
  });

  Future<void> _change(
    String id,
    Future<List<MailFinding>> Function() action,
  ) async {
    if (state.explaining.contains(id)) return;
    state = state.copyWith(
      explaining: {...state.explaining, id},
      error: () => null,
    );
    List<MailFinding>? findings;
    Object? failure;
    try {
      findings = await action();
    } on Exception catch (error) {
      failure = error;
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      findings: findings,
      explaining: {...state.explaining}..remove(id),
      error: () => failure,
    );
  }

  Future<void> clear() => _run(MailActivity.changing, () async {
    final api = _api;
    await api.delete('/api/v1/mail/findings');
    return _loaded(api, MailStatus(await api.getMap('/api/v1/mail/status')));
  });

  /// Returns whether Google confirmed the end of the access, or null after a
  /// failure.
  Future<bool?> disconnect() async {
    bool? revoked;
    await _run(MailActivity.changing, () async {
      final api = _api;
      final answer = await api.post('/api/v1/mail/disconnect', const {});
      revoked = answer['revoked'] == true;
      return MailState(
        status: MailStatus(await api.getMap('/api/v1/mail/status')),
      );
    });
    await _schedule();
    return revoked;
  }

  Future<bool> setNotifications(bool enabled) async {
    final notifier = ref.read(mailNotifierProvider);
    final allowed = !enabled || await notifier.requestPermission();
    await ref
        .read(sharedPreferencesProvider)
        .setBool(mailNotificationsKey, enabled && allowed);
    ref.invalidate(mailNotificationsProvider);
    await _schedule();
    return allowed;
  }

  Future<void> _schedule() async {
    final status = state.status;
    if (status == null) return;
    try {
      await ref
          .read(mailNotifierProvider)
          .schedule(
            enabled:
                status.connected &&
                status.autoCheck &&
                ref.read(mailNotificationsProvider),
            minutes: status.interval,
          );
    } on Exception catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'AI Guardian',
          context: ErrorDescription('while planning the mail check'),
        ),
      );
    }
  }
}

/// Why the mailbox does not answer, as exactly as the server knows it.
String mailError(Object error, AppStrings strings) {
  if (error is BrowserFailure) return strings.couldNotOpenLink;
  if (error case DioException(response: Response(data: final Map data))) {
    final reason = strings.mailProblem(data['code']?.toString() ?? '');
    if (reason != null) return reason;
  }
  return assistantError(error, strings);
}

/// The browser did not open.
class BrowserFailure implements Exception {
  const BrowserFailure();
}

final mailProvider = NotifierProvider<MailController, MailState>(
  MailController.new,
);
final mailNotificationsProvider = Provider<bool>(
  (ref) =>
      ref.watch(sharedPreferencesProvider).getBool(mailNotificationsKey) ??
      false,
);
