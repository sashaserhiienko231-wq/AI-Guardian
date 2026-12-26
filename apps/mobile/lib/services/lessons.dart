import 'dart:convert';

import 'package:flutter/services.dart';

/// A text in both interface languages.
class LocalizedText {
  LocalizedText(Object? json)
    : uk = (json! as Map)['uk'] as String,
      en = (json as Map)['en'] as String;

  final String uk;
  final String en;

  String of({required bool ukrainian}) => ukrainian ? uk : en;
}

class QuizQuestion {
  QuizQuestion(Map<String, dynamic> json)
    : question = LocalizedText(json['question']),
      options = [
        for (final item in json['options'] as List) LocalizedText(item),
      ],
      answer = json['answer'] as int,
      why = LocalizedText(json['why']);

  final LocalizedText question;
  final List<LocalizedText> options;
  final int answer;
  final LocalizedText why;
}

/// One answer of a practical task, with the reason why it is right or wrong.
class PracticeOption {
  PracticeOption(Map<String, dynamic> json)
    : text = LocalizedText(json['text']),
      correct = json['correct'] as bool,
      why = LocalizedText(json['why']);

  final LocalizedText text;
  final bool correct;
  final LocalizedText why;
}

/// A practical task: look at something and find what matters in it.
class Practice {
  Practice(Map<String, dynamic> json)
    : prompt = LocalizedText(json['prompt']),
      artifact = json['artifact'] == null
          ? null
          : LocalizedText(json['artifact']),
      options = [
        for (final item in json['options'] as List)
          PracticeOption(item as Map<String, dynamic>),
      ];

  final LocalizedText prompt;

  /// The material to examine: a message, headers, a log or settings.
  final LocalizedText? artifact;
  final List<PracticeOption> options;

  Set<int> get solution => {
    for (final (index, option) in options.indexed)
      if (option.correct) index,
  };
  bool get isSingle => solution.length == 1;
}

typedef LessonSection = ({
  LocalizedText title,
  LocalizedText text,
  LocalizedText? example,
});

class Lesson {
  Lesson(Map<String, dynamic> json)
    : id = json['id'] as String,
      level = json['level'] as String,
      minutes = json['minutes'] as int,
      title = LocalizedText(json['title']),
      summary = LocalizedText(json['summary']),
      goals = _texts(json['goals']),
      sections = [
        for (final item in json['sections'] as List)
          (
            title: LocalizedText((item as Map)['title']),
            text: LocalizedText(item['text']),
            example: item['example'] == null
                ? null
                : LocalizedText(item['example']),
          ),
      ],
      diagram = _texts(json['diagram']),
      walkthrough = (
        title: LocalizedText((json['walkthrough'] as Map)['title']),
        steps: _texts((json['walkthrough'] as Map)['steps']),
      ),
      practice = Practice(json['practice'] as Map<String, dynamic>),
      control = [
        for (final item in json['control'] as List)
          (
            question: LocalizedText((item as Map)['question']),
            answer: LocalizedText(item['answer']),
          ),
      ],
      quiz = [
        for (final item in json['quiz'] as List)
          QuizQuestion(item as Map<String, dynamic>),
      ],
      takeaways = _texts(json['takeaways']);

  static List<LocalizedText> _texts(Object? json) => [
    for (final item in json! as List) LocalizedText(item),
  ];

  static Future<List<Lesson>> load(AssetBundle bundle) async {
    final json = jsonDecode(
      await bundle.loadString('assets/data/lessons.json'),
    );
    return [
      for (final item in (json as Map<String, dynamic>)['lessons'] as List)
        Lesson(item as Map<String, dynamic>),
    ];
  }

  static const levels = ['beginner', 'intermediate', 'advanced'];

  final String id;
  final String level;
  final int minutes;
  final LocalizedText title;
  final LocalizedText summary;
  final List<LocalizedText> goals;
  final List<LessonSection> sections;

  /// How the subject develops, step after step.
  final List<LocalizedText> diagram;
  final ({LocalizedText title, List<LocalizedText> steps}) walkthrough;
  final Practice practice;
  final List<({LocalizedText question, LocalizedText answer})> control;
  final List<QuizQuestion> quiz;
  final List<LocalizedText> takeaways;

  bool matches(String search) =>
      search.isEmpty ||
      [
        title,
        summary,
        for (final section in sections) section.title,
      ].any((text) => '${text.uk}\n${text.en}'.toLowerCase().contains(search));
}
