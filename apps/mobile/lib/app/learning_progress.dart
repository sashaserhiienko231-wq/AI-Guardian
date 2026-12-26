import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/lessons.dart';
import 'providers.dart';

/// Right answers in one test.
typedef LessonResult = ({int correct, int total});

double _share(LessonResult? result) =>
    result == null || result.total == 0 ? 0 : result.correct / result.total;

/// What the person has done in one lesson.
class LessonProgress {
  const LessonProgress({
    this.done = false,
    this.best,
    this.last,
    this.attempts = 0,
    this.practiced = false,
    this.step = 0,
  });

  /// The share of right answers that finishes a lesson.
  static const passShare = 0.6;
  static bool passes(LessonResult result) => _share(result) >= passShare;

  final bool done;
  final LessonResult? best;
  final LessonResult? last;
  final int attempts;

  /// Whether the practical task was solved.
  final bool practiced;

  /// Where reading goes on.
  final int step;

  LessonProgress copyWith({bool? practiced, int? step}) => LessonProgress(
    done: done,
    best: best,
    last: last,
    attempts: attempts,
    practiced: practiced ?? this.practiced,
    step: step ?? this.step,
  );

  LessonProgress withResult(LessonResult result) => LessonProgress(
    done: done || passes(result),
    best: _share(result) >= _share(best) ? result : best,
    last: result,
    attempts: attempts + 1,
    practiced: practiced,
    step: step,
  );

  /// Adds what another device knows about the lesson.
  LessonProgress joined(LessonProgress other) => LessonProgress(
    done: done || other.done,
    best: _share(other.best) > _share(best) ? other.best : best,
    last: last,
    attempts: attempts,
    practiced: practiced,
    step: step,
  );

  Map<String, Object?> toJson() => {
    'done': done,
    'practice': practiced,
    'step': step,
    'attempts': attempts,
    if (best case final best?) ...{
      'correct': best.correct,
      'total': best.total,
    },
    if (last case final last?) ...{
      'last_correct': last.correct,
      'last_total': last.total,
    },
  };

  static LessonProgress fromJson(Map<dynamic, dynamic> json) {
    int number(String key) => switch (json[key]) {
      final num value => value.round(),
      _ => 0,
    };
    LessonResult? result(String correct, String total) => number(total) == 0
        ? null
        : (correct: number(correct), total: number(total));
    final best = result('correct', 'total');
    return LessonProgress(
      // Version 2 stored a lesson only when it was finished.
      done: json['done'] as bool? ?? true,
      best: best,
      last: result('last_correct', 'last_total') ?? best,
      attempts: json['attempts'] == null && best != null
          ? 1
          : number('attempts'),
      practiced: json['practice'] == true,
      step: number('step'),
    );
  }
}

/// Progress in the lessons, saved on this device. Results are copied to the
/// server when one is configured.
class LearningProgress extends Notifier<Map<String, LessonProgress>> {
  static const _key = 'learning_progress';
  static const _lastKey = 'learning_last';
  static const _path = '/api/v1/learning/progress';

  @override
  Map<String, LessonProgress> build() {
    final saved = ref.watch(sharedPreferencesProvider).getString(_key);
    if (saved == null) return const {};
    try {
      return {
        if (jsonDecode(saved) case final Map json)
          for (final MapEntry(:key, :value) in json.entries)
            if (key is String && value is Map)
              key: LessonProgress.fromJson(value),
      };
    } on FormatException {
      return const {};
    }
  }

  /// The lesson that was opened last.
  String? get lastLesson =>
      ref.read(sharedPreferencesProvider).getString(_lastKey);

  LessonProgress _of(String lessonId) =>
      state[lessonId] ?? const LessonProgress();

  Future<void> visit(String lessonId, int step) async {
    await ref.read(sharedPreferencesProvider).setString(_lastKey, lessonId);
    await _store({...state, lessonId: _of(lessonId).copyWith(step: step)});
  }

  Future<void> solvePractice(String lessonId) =>
      _store({...state, lessonId: _of(lessonId).copyWith(practiced: true)});

  /// Returns the server error when only the local copy could be saved.
  Future<Object?> complete(String lessonId, LessonResult result) async {
    await _store({...state, lessonId: _of(lessonId).withResult(result)});
    return ref.read(apiProvider).isConfigured ? _attempt(_send) : null;
  }

  /// Joins the lessons finished on other devices with the ones finished here.
  Future<Object?> synchronize() async {
    final api = ref.read(apiProvider);
    if (!api.isConfigured) return null;
    return _attempt(() async {
      final remote = await api.getMap(_path);
      if (!ref.mounted) return;
      final known = <String, LessonProgress>{
        for (final id in remote['completed_lessons'] as List? ?? const [])
          if (id is String) id: const LessonProgress(done: true),
      };
      for (final item in remote['quiz_results'] as List? ?? const []) {
        if (item case {'lesson_id': final String id}) {
          known[id] = LessonProgress.fromJson({
            ...item,
            'done': known.containsKey(id),
          });
        }
      }
      if (known.isNotEmpty) {
        await _store({
          ...state,
          for (final MapEntry(:key, :value) in known.entries)
            key: _of(key).joined(value),
        });
      }
      final news = state.entries.any(
        (entry) =>
            (entry.value.done && !(known[entry.key]?.done ?? false)) ||
            _share(entry.value.best) > _share(known[entry.key]?.best),
      );
      if (news) await _send();
    });
  }

  Future<Object?> _attempt(Future<void> Function() action) async {
    try {
      await action();
      return null;
    } on DioException catch (error) {
      return error;
    } on FormatException catch (error) {
      return error;
    }
  }

  Future<void> _store(Map<String, LessonProgress> value) async {
    state = value;
    await ref
        .read(sharedPreferencesProvider)
        .setString(
          _key,
          jsonEncode({
            for (final MapEntry(:key, :value) in value.entries)
              key: value.toJson(),
          }),
        );
  }

  Future<void> _send() => ref.read(apiProvider).post(_path, {
    'completed_lessons': [
      for (final MapEntry(:key, :value) in state.entries)
        if (value.done) key,
    ],
    'quiz_results': [
      for (final MapEntry(:key, :value) in state.entries)
        if (value.best case final best?)
          {'lesson_id': key, 'correct': best.correct, 'total': best.total},
    ],
  });
}

final learningProgressProvider =
    NotifierProvider<LearningProgress, Map<String, LessonProgress>>(
      LearningProgress.new,
    );

/// The figures of the learning center and of the overview.
class LearningOverview {
  LearningOverview(this.lessons, this._progress, String? last) {
    final open = lessons.where((lesson) => !isDone(lesson));
    level = open.isEmpty ? Lesson.levels.last : open.first.level;
    final unfinished = open.where(
      (lesson) => lesson.id == last && (_progress[last]?.step ?? 0) > 0,
    );
    isStarted = unfinished.isNotEmpty;
    next = isStarted ? unfinished.first : open.firstOrNull;
  }

  final List<Lesson> lessons;
  final Map<String, LessonProgress> _progress;

  /// The first level with an unfinished lesson.
  late final String level;

  /// The lesson to go on with, or null when all are finished.
  late final Lesson? next;

  /// Whether [next] has been begun.
  late final bool isStarted;

  bool isDone(Lesson lesson) => _progress[lesson.id]?.done ?? false;

  int doneIn([String? level]) => lessons
      .where((item) => (level == null || item.level == level) && isDone(item))
      .length;
  int countIn(String level) =>
      lessons.where((lesson) => lesson.level == level).length;

  int get done => doneIn();
  int get percent => (done * 100 / lessons.length).floor();
  int get practiced => lessons
      .where((lesson) => _progress[lesson.id]?.practiced ?? false)
      .length;

  /// The average of the best results, or null without a test.
  int? get averageResult {
    final results = [for (final lesson in lessons) ?_progress[lesson.id]?.best];
    if (results.isEmpty) return null;
    return (results.map(_share).reduce((a, b) => a + b) * 100 / results.length)
        .round();
  }
}

final learningOverviewProvider = Provider<LearningOverview>(
  (ref) => LearningOverview(
    ref.watch(lessonsProvider),
    ref.watch(learningProgressProvider),
    ref.read(learningProgressProvider.notifier).lastLesson,
  ),
);
