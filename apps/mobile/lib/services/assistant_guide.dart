import 'dart:convert';

import 'package:flutter/services.dart';

/// Prepared answers about digital safety, available without a server.
///
/// This is a keyword search over a fixed set of texts, not generative AI.
class AssistantGuide {
  AssistantGuide(Map<String, dynamic> json)
    : _topics = [
        for (final topic in json['topics'] as List)
          _Topic(topic as Map<String, dynamic>),
      ],
      _fallback = json['fallback'] as Map<String, dynamic>;

  static Future<AssistantGuide> load(AssetBundle bundle) async =>
      AssistantGuide(
        jsonDecode(await bundle.loadString('assets/data/assistant_topics.json'))
            as Map<String, dynamic>,
      );

  final List<_Topic> _topics;
  final Map<String, dynamic> _fallback;

  String? topicFor(String question) => _find(question)?.id;

  String answer(String question, {required bool ukrainian}) =>
      (_find(question)?.answer ?? _fallback)[ukrainian ? 'uk' : 'en'] as String;

  _Topic? _find(String question) {
    final text = question.toLowerCase();
    _Topic? best;
    var bestScore = 0;
    for (final topic in _topics) {
      final score =
          topic.keywords.where((pattern) => pattern.hasMatch(text)).length *
          topic.weight;
      if (score > bestScore) (best, bestScore) = (topic, score);
    }
    return best;
  }
}

class _Topic {
  _Topic(Map<String, dynamic> json)
    : id = json['id'] as String,
      weight = json['weight'] as int? ?? 1,
      answer = json['answer'] as Map<String, dynamic>,
      keywords = [
        for (final keyword in (json['keywords'] as List).cast<String>())
          _pattern(keyword),
      ];

  static const _word = 'a-z0-9_а-яіїєґё';

  final String id;
  final int weight;
  final Map<String, dynamic> answer;
  final List<RegExp> keywords;

  static RegExp _pattern(String keyword) {
    final parts = keyword
        .split(' ')
        .map(
          (part) => part.endsWith('*')
              ? '${RegExp.escape(part.substring(0, part.length - 1))}[$_word]*'
              : RegExp.escape(part),
        );
    return RegExp('(?<![$_word])${parts.join(r'\s+')}(?![$_word])');
  }
}
