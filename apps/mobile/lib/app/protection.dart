import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/security_engine.dart';
import 'gemini.dart';
import 'mail.dart';
import 'providers.dart';

/// Everything that can take part in a check.
enum ProtectionSource {
  rules,
  server,
  gemini('gemini'),
  gmail,
  dns('dns'),
  safeBrowsing('safe_browsing'),
  blocklist('blocklist');

  const ProtectionSource([this.component = '']);

  /// The name of the test on the server, empty for the others.
  final String component;
}

/// Works on the device alone, and whether it really does.
final rulesStatusProvider = Provider<SourceStatus>((ref) {
  final engine = ref.watch(securityEngineProvider);
  final now = DateTime.now();
  try {
    final works =
        engine.analyzeUrl('https://paypal-login7.top/').score >= 40 &&
        engine.analyzeUrl('https://example.com/').score == 0;
    return SourceStatus(
      works ? SourceState.ready : SourceState.error,
      code: works ? '' : 'rules_failed',
      checkedAt: now,
    );
  } on UrlValidationException {
    return SourceStatus(
      SourceState.error,
      code: 'rules_failed',
      checkedAt: now,
    );
  }
});

/// The state of every source, as the last real tests have left it.
final protectionProvider =
    Provider.autoDispose<Map<ProtectionSource, SourceStatus>>((ref) {
      final server = _server(ref);
      final answer = ref.watch(serverStatusProvider);
      // Results from before the connection was lost prove nothing any more.
      final components = answer is AsyncData<ServerStatus>
          ? answer.value.components
          : null;
      SourceStatus component(ProtectionSource source) => switch (server) {
        SourceStatus(state: SourceState.notConfigured) => server,
        SourceStatus(state: SourceState.checking) => server,
        _ when components == null => const SourceStatus(
          SourceState.unavailable,
          code: 'server',
        ),
        _ =>
          components[source.component] ??
              const SourceStatus(SourceState.unavailable, code: 'old_server'),
      };
      return {
        for (final source in ProtectionSource.values)
          source: switch (source) {
            ProtectionSource.rules => ref.watch(rulesStatusProvider),
            ProtectionSource.server => server,
            ProtectionSource.gmail
                when components != null &&
                    server.state != SourceState.notConfigured =>
              _gmail(ref),
            _ => component(source),
          },
      };
    });

SourceStatus _server(Ref ref) {
  final settings = ref.watch(serverProvider);
  if (!settings.isConfigured) {
    return const SourceStatus(SourceState.notConfigured, code: 'needs_server');
  }
  final status = ref.watch(serverStatusProvider);
  if (status is AsyncLoading) return const SourceStatus(SourceState.checking);
  if (status.hasError) {
    return switch (status.error) {
      DioException(response: Response(statusCode: 401 || 403)) =>
        const SourceStatus(SourceState.authRequired, code: 'server_token'),
      DioException(response: null) => SourceStatus(
        SourceState.unavailable,
        code: settings.isThisDevice ? 'server_here' : 'server_unreachable',
      ),
      DioException(:final response?) when response.statusCode! >= 500 =>
        const SourceStatus(SourceState.error, code: 'server_failed'),
      _ => const SourceStatus(SourceState.error, code: 'not_a_server'),
    };
  }
  final answer = status.requireValue;
  return SourceStatus(
    answer.components['database']?.state == SourceState.error
        ? SourceState.error
        : SourceState.connected,
    code: answer.components['database']?.code ?? '',
    checkedAt: answer.checkedAt,
    latency: answer.latency,
  );
}

SourceStatus _gmail(Ref ref) {
  final mail = ref.watch(mailProvider);
  final status = mail.status;
  if (status == null) {
    return mail.error == null
        ? const SourceStatus(SourceState.checking)
        : const SourceStatus(SourceState.unavailable, code: 'server');
  }
  if (!status.configured) {
    return const SourceStatus(
      SourceState.notConfigured,
      code: 'not_configured',
    );
  }
  if (!status.connected || !status.active) {
    return SourceStatus(
      SourceState.authRequired,
      code: status.connected ? 'access_expired' : 'mail_not_connected',
    );
  }
  return SourceStatus(
    switch (status.lastError) {
      '' when status.lastCheck == null => SourceState.checking,
      '' => SourceState.connected,
      'google_unreachable' || 'google_limit' => SourceState.unavailable,
      _ => SourceState.error,
    },
    code: status.lastError,
    checkedAt: status.lastCheck,
  );
}

/// Repeats the test of one source and shows which tests are running.
class SourceCheckController extends Notifier<Set<ProtectionSource>> {
  // Two lists of dangerous sites may be downloaded one after the other.
  static const _timeout = Duration(seconds: 90);

  @override
  Set<ProtectionSource> build() => const {};

  /// Returns why the test itself could not be started, or null.
  Future<Object?> check(ProtectionSource source) async {
    if (source == ProtectionSource.rules) {
      ref.invalidate(rulesStatusProvider);
      return null;
    }
    if (state.contains(source)) return null;
    state = {...state, source};
    try {
      final problem = await _test(source);
      // Also after a failure: perhaps the server itself is gone, and then no
      // earlier success may stay on the panel.
      await _reload();
      return problem;
    } finally {
      if (ref.mounted) state = {...state}..remove(source);
    }
  }

  Future<Object?> _test(ProtectionSource source) async {
    try {
      if (source == ProtectionSource.gmail) {
        final mail = ref.read(mailProvider.notifier);
        final active = ref.read(mailProvider).status?.active ?? false;
        await (active ? mail.check() : mail.refresh());
        return ref.read(mailProvider).error;
      }
      // The server is tested by asking it again.
      if (source.component.isNotEmpty) {
        await ref
            .read(apiProvider)
            .post(
              '/api/v1/protection/${source.component}/check',
              const {},
              timeout: _timeout,
            );
      }
      return null;
    } on Exception catch (error) {
      return error;
    }
  }

  /// Asks Gemini five real questions: only an answer proves that it works.
  Future<Object?> askGemini() async {
    if (state.contains(ProtectionSource.gemini)) return null;
    state = {...state, ProtectionSource.gemini};
    try {
      await ref.read(geminiProvider.notifier).check();
      await _reload();
      return ref.read(geminiProvider).error;
    } finally {
      if (ref.mounted) state = {...state}..remove(ProtectionSource.gemini);
    }
  }

  Future<void> _reload() async {
    ref.invalidate(serverStatusProvider);
    try {
      await ref.read(serverStatusProvider.future);
    } on Exception {
      // The panel itself explains why the server does not answer.
    }
  }
}

final sourceCheckProvider =
    NotifierProvider<SourceCheckController, Set<ProtectionSource>>(
      SourceCheckController.new,
    );
