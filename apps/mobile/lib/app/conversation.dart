import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// One message of the assistant screen.
class ChatMessage {
  const ChatMessage.user(this.text)
    : fromUser = true,
      provider = '',
      generated = false,
      truncated = false,
      steps = const [],
      elapsed = null,
      error = null;

  const ChatMessage.answer(
    this.text, {
    required this.provider,
    required this.generated,
    this.truncated = false,
    this.steps = const [],
    this.elapsed,
  }) : fromUser = false,
       error = null;

  /// The question [text] that the server did not answer.
  const ChatMessage.failure(this.text, Object this.error)
    : fromUser = false,
      provider = '',
      generated = false,
      truncated = false,
      elapsed = null,
      steps = const [];

  final String text;
  final bool fromUser;
  final String provider;
  final bool generated;

  /// The model reached its length limit before the end of the answer.
  final bool truncated;

  /// What the model wants back unchanged with the next question.
  final List<dynamic> steps;

  /// From the question to the answer. Prepared answers have none.
  final Duration? elapsed;
  final Object? error;
}

class Conversation {
  const Conversation({
    this.messages = const [],
    this.waiting = false,
    this.earlier = const [],
  });

  final List<ChatMessage> messages;
  final bool waiting;

  /// Other conversations of this session, the newest first.
  final List<List<ChatMessage>> earlier;
}

/// Keeps the conversations while the application runs. They are never saved.
class ConversationController extends Notifier<Conversation> {
  static const maximumLength = 12000;
  static const _historyLength = 10;
  static const _maximumContext = 16000;
  static const _maximumEarlier = 20;
  // Generated answers take far longer than a check.
  static const _timeout = Duration(seconds: 90);

  int _generation = 0;

  @override
  Conversation build() {
    // Another server or language must not receive an answer meant for this one.
    ref.watch(serverProvider);
    _generation++;
    return const Conversation();
  }

  Future<void> send(String question, {bool useGuide = false}) async {
    final text = question.trim();
    if (text.isEmpty || state.waiting) return;
    final previous = [
      for (final message in state.messages)
        if (message.error == null) message,
    ];
    // "Send again" repeats the question that is already on the screen.
    final last = state.messages.lastOrNull;
    final repeated = last?.error != null && last?.text == text;
    final messages = [...previous, if (!repeated) ChatMessage.user(text)];
    final api = ref.read(apiProvider);
    if (useGuide || !api.isConfigured) {
      _show([...messages, _guideAnswer(text)]);
      return;
    }

    final generation = ++_generation;
    _show(messages, waiting: true);
    ChatMessage answer;
    final watch = Stopwatch()..start();
    try {
      final reply = await api.post('/api/v1/assistant/chat', {
        'message': text,
        'language': ref.read(localeProvider) ? 'uk' : 'en',
        'history': [
          for (final message in _tail(
            messages.take(messages.length - 1).toList(),
          ))
            {
              'role': message.fromUser ? 'user' : 'assistant',
              'content': message.text.length <= _maximumContext
                  ? message.text
                  : message.text.substring(0, _maximumContext),
              if (message.steps.isNotEmpty) 'steps': message.steps,
            },
        ],
      }, timeout: _timeout);
      final content = reply['answer'];
      if (content is! String || content.trim().isEmpty) {
        throw const FormatException('The assistant returned no answer');
      }
      answer = ChatMessage.answer(
        content,
        provider: reply['provider']?.toString() ?? '',
        generated: reply['ai_generated'] == true,
        truncated: reply['truncated'] == true,
        steps: switch (reply['steps']) {
          final List<dynamic> steps => steps,
          _ => const [],
        },
        elapsed: watch.elapsed,
      );
    } on Exception catch (error) {
      answer = ChatMessage.failure(text, error);
    }
    // The conversation may have been cleared while the server was answering.
    if (!ref.mounted || generation != _generation) return;
    _show([...messages, answer]);
  }

  void _show(List<ChatMessage> messages, {bool waiting = false}) =>
      state = Conversation(
        messages: messages,
        waiting: waiting,
        earlier: state.earlier,
      );

  /// Deletes only the conversation on the screen.
  void clear() {
    _generation++;
    _show(const []);
  }

  void startNew() => _open(const [], state.earlier);

  void reopen(int index) => _open(state.earlier[index], [
    for (final (other, messages) in state.earlier.indexed)
      if (other != index) messages,
  ]);

  void _open(List<ChatMessage> messages, List<List<ChatMessage>> others) {
    _generation++;
    state = Conversation(
      messages: messages,
      earlier: [
        if (state.messages.isNotEmpty) state.messages,
        ...others,
      ].take(_maximumEarlier).toList(),
    );
  }

  ChatMessage _guideAnswer(String question) => ChatMessage.answer(
    ref
        .read(assistantGuideProvider)
        .answer(question, ukrainian: ref.read(localeProvider)),
    provider: 'local',
    generated: false,
  );

  static List<ChatMessage> _tail(List<ChatMessage> messages) =>
      messages.length <= _historyLength
      ? messages
      : messages.sublist(messages.length - _historyLength);
}

final conversationProvider =
    NotifierProvider<ConversationController, Conversation>(
      ConversationController.new,
    );
