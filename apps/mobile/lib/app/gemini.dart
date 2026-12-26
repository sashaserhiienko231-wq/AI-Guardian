import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// The answer of the server to one real test of the Gemini connection.
class GeminiReport {
  GeminiReport(Map<String, dynamic> json)
    : ok = json['ok'] == true,
      model = json['model']?.toString() ?? '',
      activeProvider = json['active_provider']?.toString() ?? '',
      tokens = _number(json['input_tokens']) + _number(json['output_tokens']),
      checks = [
        for (final item in _maps(json['checks']))
          (
            id: item['id']?.toString() ?? '',
            ok: item['ok'] == true,
            latency: item['latency_ms'] as int?,
          ),
      ],
      answers = [
        for (final item in _maps(json['answers']))
          (
            question: item['question']?.toString() ?? '',
            answer: item['answer']?.toString() ?? '',
            latency: _number(item['latency_ms']),
          ),
      ],
      errorCode = switch (json['error']) {
        final Map error => error['code']?.toString(),
        _ => null,
      },
      providerMessage = switch (json['error']) {
        final Map error => error['provider_message']?.toString() ?? '',
        _ => '',
      } {
    if (json['ok'] is! bool || json['checks'] is! List) {
      throw const FormatException('Not a Gemini report');
    }
  }

  final bool ok;
  final String model;
  final String activeProvider;
  final int tokens;
  final List<({String id, bool ok, int? latency})> checks;
  final List<({String question, String answer, int latency})> answers;
  final String? errorCode;
  final String providerMessage;

  /// The slowest of the real answers.
  int get latency => answers.fold(
    0,
    (most, item) => item.latency > most ? item.latency : most,
  );

  static int _number(Object? value) => value is num ? value.round() : 0;
  static Iterable<Map<dynamic, dynamic>> _maps(Object? value) =>
      value is List ? value.whereType<Map>() : const [];
}

class GeminiState {
  const GeminiState({
    this.checking = false,
    this.report,
    this.error,
    this.lastSuccess,
  });

  final bool checking;
  final GeminiReport? report;

  /// Why there is no report at all, for example a server without a connection.
  final Object? error;
  final DateTime? lastSuccess;
}

class GeminiController extends Notifier<GeminiState> {
  static const _key = 'gemini_last_success';
  // Several generated answers, and repeated requests when Google is busy.
  static const _timeout = Duration(minutes: 4);

  int _generation = 0;

  @override
  GeminiState build() {
    ref.watch(serverProvider);
    _generation++;
    final saved = ref.watch(sharedPreferencesProvider).getInt(_key);
    return GeminiState(
      lastSuccess: saved == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(saved),
    );
  }

  Future<void> check() async {
    if (state.checking) return;
    final generation = _generation;
    var lastSuccess = state.lastSuccess;
    state = GeminiState(checking: true, lastSuccess: lastSuccess);
    GeminiReport? report;
    Object? failure;
    try {
      report = GeminiReport(
        await ref
            .read(apiProvider)
            .post(
              '/api/v1/assistant/diagnostics'
              '?language=${ref.read(localeProvider) ? 'uk' : 'en'}',
              const {},
              timeout: _timeout,
            ),
      );
      if (report.ok) lastSuccess = DateTime.now();
    } on Exception catch (error) {
      failure = error;
    }
    if (!ref.mounted || generation != _generation) return;
    state = GeminiState(
      report: report,
      error: failure,
      lastSuccess: lastSuccess,
    );
    if (report?.ok ?? false) {
      await ref
          .read(sharedPreferencesProvider)
          .setInt(_key, lastSuccess!.millisecondsSinceEpoch);
    }
  }
}

final geminiProvider = NotifierProvider<GeminiController, GeminiState>(
  GeminiController.new,
);
