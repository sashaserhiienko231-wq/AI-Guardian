import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/learning_progress.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/lessons.dart';
import 'lesson_card.dart';
import 'lesson_exercises.dart';
import 'lesson_theory.dart';

/// A lesson read step by step: goals, theory, an example done together, a
/// practical task, control questions, the test and its result.
///
/// Closes with the next lesson when the person wants to go on.
class LessonReader extends ConsumerStatefulWidget {
  const LessonReader({super.key, required this.lesson});

  final Lesson lesson;

  @override
  ConsumerState<LessonReader> createState() => _LessonReaderState();
}

class _LessonReaderState extends ConsumerState<LessonReader> {
  late final Lesson _lesson = widget.lesson;
  late final int _quizStep = _lesson.stepsBeforeTest;
  late final int _resultStep = _quizStep + 1;
  late final _progress = ref.read(learningProgressProvider.notifier);
  late int _step = _start();
  final _scroll = ScrollController();
  final _answers = <int, int>{};
  LessonResult? _result;
  bool _notSynced = false;

  /// A finished lesson starts from the beginning when it is opened again.
  int _start() {
    final known = ref.read(learningProgressProvider)[_lesson.id];
    return known == null || known.done ? 0 : known.step.clamp(0, _quizStep);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _progress.visit(_lesson.id, _step);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _go(int step) {
    setState(() => _step = step);
    // The result is not a place to come back to.
    if (step <= _quizStep) _progress.visit(_lesson.id, step);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  int get _correct => _answers.entries
      .where((entry) => _lesson.quiz[entry.key].answer == entry.value)
      .length;

  Future<void> _finish() async {
    final result = (correct: _correct, total: _lesson.quiz.length);
    _result = result;
    _go(_resultStep);
    final problem = await _progress.complete(_lesson.id, result);
    if (LessonProgress.passes(result)) await _progress.visit(_lesson.id, 0);
    if (mounted) setState(() => _notSynced = problem != null);
  }

  void _repeat() {
    _answers.clear();
    _result = null;
    _go(_quizStep);
  }

  Widget _content(AppStrings strings) {
    final uk = strings.uk;
    final sections = _lesson.sections.length;
    if (_step == 0) {
      return LessonIntroduction(lesson: _lesson, strings: strings);
    }
    if (_step <= sections) {
      return LessonTheory(
        section: _lesson.sections[_step - 1],
        strings: strings,
      );
    }
    if (_step == sections + 1) {
      return LessonWalkthrough(lesson: _lesson, strings: strings);
    }
    if (_step == sections + 2) {
      return PracticeTask(
        practice: _lesson.practice,
        strings: strings,
        onSolved: () => _progress.solvePractice(_lesson.id),
      );
    }
    if (_step == sections + 3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LessonLead(strings.controlHint),
          for (final item in _lesson.control)
            ControlQuestion(
              question: item.question.of(ukrainian: uk),
              answer: item.answer.of(ukrainian: uk),
              strings: strings,
            ),
        ],
      );
    }
    if (_step == _quizStep) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, question) in _lesson.quiz.indexed)
            TestQuestion(
              number: index + 1,
              question: question,
              ukrainian: uk,
              answer: _answers[index],
              onAnswer: (answer) => setState(() => _answers[index] = answer),
            ),
          if (_answers.length < _lesson.quiz.length)
            LessonLead(strings.answerToFinish),
        ],
      );
    }
    return _Result(
      lesson: _lesson,
      strings: strings,
      result: _result!,
      notSynced: _notSynced,
      onRepeat: _repeat,
    );
  }

  (IconData, String) _stepName(AppStrings strings) {
    final sections = _lesson.sections.length;
    if (_step == 0) return (AppIcons.flag, strings.stepGoals);
    if (_step <= sections) return (AppIcons.bookOpen, strings.stepTheory);
    if (_step == sections + 1) return (AppIcons.route, strings.stepExample);
    if (_step == sections + 2) return (AppIcons.target, strings.stepPractice);
    if (_step == sections + 3) {
      return (AppIcons.circleQuestionMark, strings.stepControl);
    }
    return _step == _quizStep
        ? (AppIcons.clipboardCheck, strings.stepQuiz)
        : (AppIcons.trophy, strings.stepResult);
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final finished = _step == _resultStep;
    final next = ref.watch(learningOverviewProvider).next;
    final (icon, name) = _stepName(strings);
    final position = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: context.palette.accent),
            const SizedBox(width: GuardianSpace.sm),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '${strings.stepOf(_step + 1, _resultStep + 1)} · $name',
                  style: context.text.labelMedium,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        _StepBar(current: _step, count: _resultStep + 1),
      ],
    );
    final buttons = Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: GuardianSpace.sm,
      runSpacing: GuardianSpace.sm,
      children: [
        if (finished)
          SecondaryButton(
            label: strings.finishLesson,
            onPressed: () => Navigator.of(context).pop(),
          )
        else
          SecondaryButton(
            label: strings.back,
            icon: AppIcons.arrowLeft,
            onPressed: _step == 0 ? null : () => _go(_step - 1),
          ),
        if (!finished)
          PrimaryButton(
            label: _step == _quizStep ? strings.showResult : strings.next,
            icon: _step == _quizStep ? AppIcons.check : AppIcons.arrowRight,
            iconAtEnd: _step != _quizStep,
            onPressed: _step < _quizStep
                ? () => _go(_step + 1)
                : _answers.length == _lesson.quiz.length
                ? _finish
                : null,
          )
        else if (next != null && next.id != _lesson.id)
          PrimaryButton(
            label: strings.nextLesson,
            icon: AppIcons.arrowRight,
            iconAtEnd: true,
            onPressed: () => Navigator.of(context).pop(next),
          ),
      ],
    );
    const side = GuardianSpace.xl;
    return LayoutBuilder(
      builder: (context, constraints) {
        // The position and the buttons stay in place while the text scrolls,
        // except on a phone on its side, which has no height for both.
        final low = constraints.maxHeight < 360;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!low)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  side,
                  GuardianSpace.lg,
                  side,
                  GuardianSpace.sm,
                ),
                child: position,
              ),
            Expanded(
              // The key keeps an answer when the phone is turned.
              key: const ValueKey('content'),
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(
                  side,
                  GuardianSpace.md,
                  side,
                  side,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (low) ...[
                      position,
                      const SizedBox(height: GuardianSpace.lg),
                    ],
                    SwitchReveal(
                      key: const ValueKey('step'),
                      child: KeyedSubtree(
                        key: ValueKey(_step),
                        child: _content(strings),
                      ),
                    ),
                    if (low) ...[
                      const SizedBox(height: GuardianSpace.lg),
                      buttons,
                    ],
                  ],
                ),
              ),
            ),
            if (!low) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: side,
                  vertical: GuardianSpace.md,
                ),
                child: buttons,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// One segment for every step, so that the length of the lesson is visible.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.current, required this.count});

  final int current;
  final int count;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var step = 0; step < count; step++) ...[
        if (step > 0) const SizedBox(width: 4),
        Expanded(
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.normal),
            height: 4,
            decoration: BoxDecoration(
              color: step < current
                  ? context.palette.accent.withValues(alpha: 0.55)
                  : step == current
                  ? context.palette.accent
                  : context.palette.outlineStrong,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ],
    ],
  );
}

class _Result extends ConsumerWidget {
  const _Result({
    required this.lesson,
    required this.strings,
    required this.result,
    required this.notSynced,
    required this.onRepeat,
  });

  final Lesson lesson;
  final AppStrings strings;
  final LessonResult result;
  final bool notSynced;
  final VoidCallback onRepeat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final passed = LessonProgress.passes(result);
    final progress = ref.watch(learningProgressProvider)[lesson.id];
    final best = progress?.best;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Reveal(
          child: Column(
            children: [
              ShieldEmblem(
                state: passed ? ShieldState.safe : ShieldState.warning,
                size: 84,
              ),
              const SizedBox(height: GuardianSpace.md),
              Text(
                passed ? strings.lessonDone : strings.lessonNotPassed,
                textAlign: TextAlign.center,
                style: context.text.headlineSmall,
              ),
              const SizedBox(height: GuardianSpace.xs),
              Text(
                strings.quizResult(result.correct, result.total),
                textAlign: TextAlign.center,
                style: context.text.bodyLarge,
              ),
              if (best != null && (progress?.attempts ?? 0) > 1)
                Text(
                  '${strings.bestResult}: ${best.correct}/${best.total}',
                  style: context.text.bodySmall,
                ),
            ],
          ),
        ),
        const SizedBox(height: GuardianSpace.xl),
        if (notSynced)
          Padding(
            padding: const EdgeInsets.only(bottom: GuardianSpace.lg),
            child: NotificationCard(
              icon: AppIcons.cloudOff,
              tone: Tone.warning,
              message: strings.progressNotSynced,
            ),
          ),
        if (!passed) LessonLead(strings.lessonNotPassedText),
        LessonHeading(strings.rememberThis),
        for (final item in lesson.takeaways)
          LessonPoint(
            icon: AppIcons.circleCheck,
            tone: Tone.success,
            text: item.of(ukrainian: strings.uk),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onRepeat,
            icon: const Icon(AppIcons.rotateCcw),
            label: Text(strings.repeatQuiz),
          ),
        ),
      ],
    );
  }
}
