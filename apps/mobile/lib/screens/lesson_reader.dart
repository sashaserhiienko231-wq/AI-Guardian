import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/emblem.dart';
import '../app/learning_progress.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/lessons.dart';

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
  late final int _quizStep = _lesson.sections.length + 4;
  late final int _resultStep = _quizStep + 1;
  late final _progress = ref.read(learningProgressProvider.notifier);
  late int _step = _start();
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

  void _go(int step) {
    setState(() => _step = step);
    // The result is not a place to come back to.
    if (step <= _quizStep) _progress.visit(_lesson.id, step);
    final position = Scrollable.maybeOf(context)?.position;
    if (position != null && position.pixels > 0) position.jumpTo(0);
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
    if (_step == 0) return _Introduction(lesson: _lesson, strings: strings);
    if (_step <= sections) {
      return _Theory(section: _lesson.sections[_step - 1], strings: strings);
    }
    if (_step == sections + 1) {
      return _Walkthrough(lesson: _lesson, strings: strings);
    }
    if (_step == sections + 2) {
      return _PracticeTask(
        practice: _lesson.practice,
        strings: strings,
        onSolved: () => _progress.solvePractice(_lesson.id),
      );
    }
    if (_step == sections + 3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Lead(strings.controlHint),
          for (final item in _lesson.control)
            _ControlQuestion(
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
            _Question(
              question: question,
              ukrainian: uk,
              answer: _answers[index],
              onAnswer: (answer) => setState(() => _answers[index] = answer),
            ),
          if (_answers.length < _lesson.quiz.length)
            _Lead(strings.answerToFinish),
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

  String _stepName(AppStrings strings) {
    final sections = _lesson.sections.length;
    if (_step == 0) return strings.stepGoals;
    if (_step <= sections) return strings.stepTheory;
    if (_step == sections + 1) return strings.stepExample;
    if (_step == sections + 2) return strings.stepPractice;
    if (_step == sections + 3) return strings.stepControl;
    return _step == _quizStep ? strings.stepQuiz : strings.stepResult;
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final finished = _step == _resultStep;
    final next = ref.watch(learningOverviewProvider).next;
    final window = MediaQuery.sizeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            '${strings.stepOf(_step + 1, _resultStep + 1)} · '
            '${_stepName(strings)}',
            style: context.text.labelMedium?.copyWith(
              color: context.palette.muted,
            ),
          ),
        ),
        const SizedBox(height: GuardianSpace.sm),
        AnimatedBar(
          value: (_step + 1) / (_resultStep + 1),
          color: context.palette.primary,
        ),
        const SizedBox(height: GuardianSpace.lg),
        ConstrainedBox(
          // Keeps the buttons in one place while short steps are turned.
          constraints: BoxConstraints(
            minHeight: window.width >= 700
                ? math.min(400, window.height / 2)
                : 0,
          ),
          child: SwitchReveal(
            child: KeyedSubtree(key: ValueKey(_step), child: _content(strings)),
          ),
        ),
        const SizedBox(height: GuardianSpace.lg),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            if (finished)
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(strings.finishLesson),
              )
            else
              OutlinedButton.icon(
                onPressed: _step == 0 ? null : () => _go(_step - 1),
                icon: const Icon(Icons.arrow_back_rounded, size: 19),
                label: Text(strings.back),
              ),
            if (!finished)
              PrimaryButton(
                label: _step == _quizStep ? strings.showResult : strings.next,
                icon: _step == _quizStep
                    ? Icons.check_rounded
                    : Icons.arrow_forward_rounded,
                onPressed: _step < _quizStep
                    ? () => _go(_step + 1)
                    : _answers.length == _lesson.quiz.length
                    ? _finish
                    : null,
              )
            else if (next != null && next.id != _lesson.id)
              PrimaryButton(
                label: strings.nextLesson,
                icon: Icons.arrow_forward_rounded,
                onPressed: () => Navigator.of(context).pop(next),
              ),
          ],
        ),
      ],
    );
  }
}

class _Lead extends StatelessWidget {
  const _Lead(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Text(
      text,
      style: context.text.bodyMedium?.copyWith(color: context.palette.muted),
    ),
  );
}

class _Body extends StatelessWidget {
  const _Body(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: context.text.bodyLarge?.copyWith(fontSize: 15, height: 1.55),
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
  );
}

class _IconLine extends StatelessWidget {
  const _IconLine(this.icon, this.color, this.text);

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(child: _Body(text)),
      ],
    ),
  );
}

class _Introduction extends StatelessWidget {
  const _Introduction({required this.lesson, required this.strings});

  final Lesson lesson;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Body(lesson.summary.of(ukrainian: strings.uk)),
      const SizedBox(height: GuardianSpace.lg),
      _Title(strings.youWillLearn),
      for (final goal in lesson.goals)
        _IconLine(
          Icons.flag_outlined,
          context.palette.cyan,
          goal.of(ukrainian: strings.uk),
        ),
      const SizedBox(height: GuardianSpace.sm),
      _Title(strings.diagramTitle),
      _Diagram([
        for (final step in lesson.diagram) step.of(ukrainian: strings.uk),
      ]),
    ],
  );
}

/// The stages of a subject as a chain, one under the other on a phone.
class _Diagram extends StatelessWidget {
  const _Diagram(this.steps);

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Color color(int index) => Color.lerp(
      palette.cyan,
      palette.purple,
      steps.length < 2 ? 0 : index / (steps.length - 1),
    )!;
    Widget node(int index) => Reveal(
      order: index,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color(index).withValues(alpha: 0.12),
          border: Border.all(color: color(index).withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(GuardianRadius.small),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${index + 1}  ',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: palette.muted,
                ),
              ),
              TextSpan(text: steps[index]),
            ],
          ),
          style: context.text.bodyMedium,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 520
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < steps.length; index++) ...[
                  if (index > 0)
                    Icon(
                      Icons.arrow_downward_rounded,
                      size: 20,
                      color: palette.muted,
                    ),
                  node(index),
                ],
              ],
            )
          : Wrap(
              spacing: 6,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var index = 0; index < steps.length; index++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (index > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 20,
                            color: palette.muted,
                          ),
                        ),
                      Flexible(child: node(index)),
                    ],
                  ),
              ],
            ),
    );
  }
}

class _Theory extends StatelessWidget {
  const _Theory({required this.section, required this.strings});

  final LessonSection section;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Title(section.title.of(ukrainian: strings.uk)),
      _Body(section.text.of(ukrainian: strings.uk)),
      if (section.example case final example?)
        Padding(
          padding: const EdgeInsets.only(top: GuardianSpace.lg),
          child: NoticePanel(
            icon: Icons.auto_stories_outlined,
            color: context.palette.warning,
            title: strings.fromLife,
            message: example.of(ukrainian: strings.uk),
          ),
        ),
    ],
  );
}

class _Walkthrough extends StatelessWidget {
  const _Walkthrough({required this.lesson, required this.strings});

  final Lesson lesson;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(lesson.walkthrough.title.of(ukrainian: strings.uk)),
        for (final (index, step) in lesson.walkthrough.steps.indexed)
          Reveal(
            order: index,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: palette.primary.withValues(alpha: 0.18),
                    child: Text(
                      '${index + 1}',
                      textScaler: TextScaler.noScaling,
                      style: context.text.labelLarge,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _Body(step.of(ukrainian: strings.uk))),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

enum _Mark { none, right, wrong, missed }

/// An answer that can be chosen, and later shows whether it was right.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.text,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.mark = _Mark.none,
    this.why,
  });

  final String text;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;
  final _Mark mark;
  final String? why;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = switch (mark) {
      _Mark.none => selected ? palette.primary : null,
      _Mark.right => palette.success,
      _Mark.wrong => palette.danger,
      _Mark.missed => palette.warning,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: GuardianSpace.sm),
      child: Semantics(
        selected: selected,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            backgroundColor: color?.withValues(alpha: 0.08),
            disabledForegroundColor: mark == _Mark.none
                ? palette.muted
                : palette.text,
            side: BorderSide(color: color ?? palette.outline),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Icon(icon, size: 20, color: color ?? palette.muted),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(text),
                    if (why != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          why!,
                          style: context.text.bodySmall?.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (mark != _Mark.none)
                Icon(
                  switch (mark) {
                    _Mark.right => Icons.check_rounded,
                    _Mark.missed => Icons.priority_high_rounded,
                    _ => Icons.close_rounded,
                  },
                  size: 20,
                  color: color,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PracticeTask extends StatefulWidget {
  const _PracticeTask({
    required this.practice,
    required this.strings,
    required this.onSolved,
  });

  final Practice practice;
  final AppStrings strings;
  final VoidCallback onSolved;

  @override
  State<_PracticeTask> createState() => _PracticeTaskState();
}

class _PracticeTaskState extends State<_PracticeTask> {
  final _chosen = <int>{};
  bool _checked = false;

  bool get _solved => setEquals(_chosen, widget.practice.solution);

  void _choose(int index) => setState(() {
    if (widget.practice.isSingle) {
      _chosen
        ..clear()
        ..add(index);
    } else if (!_chosen.remove(index)) {
      _chosen.add(index);
    }
  });

  void _check() {
    setState(() => _checked = true);
    HapticFeedback.selectionClick();
    if (_solved) widget.onSolved();
  }

  _Mark _mark(int index, PracticeOption option) {
    if (!_checked) return _Mark.none;
    if (_chosen.contains(index)) {
      return option.correct ? _Mark.right : _Mark.wrong;
    }
    return option.correct ? _Mark.missed : _Mark.none;
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final practice = widget.practice;
    final palette = context.palette;
    final uk = strings.uk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(practice.prompt.of(ukrainian: uk)),
        _Lead(practice.isSingle ? strings.chooseOne : strings.chooseSeveral),
        if (practice.artifact case final artifact?)
          Container(
            margin: const EdgeInsets.only(bottom: GuardianSpace.md),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.surfaceHigh,
              border: Border.all(color: palette.outline),
              borderRadius: BorderRadius.circular(GuardianRadius.small),
            ),
            child: Text(
              artifact.of(ukrainian: uk),
              style: context.text.bodyMedium?.copyWith(
                fontFamily: 'monospace',
                fontFamilyFallback: const ['Consolas', 'Courier New'],
                height: 1.5,
              ),
            ),
          ),
        for (final (index, option) in practice.options.indexed)
          _Choice(
            text: option.text.of(ukrainian: uk),
            selected: _chosen.contains(index),
            icon: switch ((practice.isSingle, _chosen.contains(index))) {
              (true, true) => Icons.radio_button_checked_rounded,
              (true, false) => Icons.radio_button_off_rounded,
              (false, true) => Icons.check_box_rounded,
              (false, false) => Icons.check_box_outline_blank_rounded,
            },
            mark: _mark(index, option),
            why: _checked ? option.why.of(ukrainian: uk) : null,
            onTap: _checked ? null : () => _choose(index),
          ),
        const SizedBox(height: GuardianSpace.sm),
        if (!_checked)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _chosen.isEmpty ? null : _check,
              icon: const Icon(Icons.fact_check_outlined, size: 19),
              label: Text(strings.checkAnswer),
            ),
          )
        else
          Reveal(
            scale: 0.95,
            child: NoticePanel(
              icon: _solved
                  ? Icons.verified_outlined
                  : Icons.lightbulb_outline_rounded,
              color: _solved ? palette.success : palette.warning,
              message: _solved ? strings.practiceRight : strings.practiceWrong,
              action: _solved
                  ? null
                  : TextButton(
                      onPressed: () => setState(() {
                        _chosen.clear();
                        _checked = false;
                      }),
                      child: Text(strings.retry),
                    ),
            ),
          ),
      ],
    );
  }
}

class _ControlQuestion extends StatefulWidget {
  const _ControlQuestion({
    required this.question,
    required this.answer,
    required this.strings,
  });

  final String question;
  final String answer;
  final AppStrings strings;

  @override
  State<_ControlQuestion> createState() => _ControlQuestionState();
}

class _ControlQuestionState extends State<_ControlQuestion> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: SurfaceCard(
      padding: const EdgeInsets.all(GuardianSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.question,
            style: context.text.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: GuardianSpace.sm),
          SwitchReveal(
            child: _open
                ? _Body(widget.answer)
                : TextButton.icon(
                    onPressed: () => setState(() => _open = true),
                    icon: const Icon(Icons.visibility_outlined, size: 19),
                    label: Text(widget.strings.showAnswer),
                  ),
          ),
        ],
      ),
    ),
  );
}

class _Question extends StatelessWidget {
  const _Question({
    required this.question,
    required this.ukrainian,
    required this.answer,
    required this.onAnswer,
  });

  final QuizQuestion question;
  final bool ukrainian;
  final int? answer;
  final ValueChanged<int> onAnswer;

  @override
  Widget build(BuildContext context) {
    final answered = answer != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            question.question.of(ukrainian: ukrainian),
            style: context.text.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          for (final (index, option) in question.options.indexed)
            _Choice(
              text: option.of(ukrainian: ukrainian),
              mark: !answered
                  ? _Mark.none
                  : index == question.answer
                  ? _Mark.right
                  : index == answer
                  ? _Mark.wrong
                  : _Mark.none,
              onTap: answered ? null : () => onAnswer(index),
            ),
          SwitchReveal(
            child: answered
                ? _Lead(question.why.of(ukrainian: ukrainian))
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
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
    final palette = context.palette;
    final passed = LessonProgress.passes(result);
    final progress = ref.watch(learningProgressProvider)[lesson.id];
    final best = progress?.best;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Reveal(
          scale: 0.9,
          child: Column(
            children: [
              ShieldEmblem(
                state: passed ? ShieldState.safe : ShieldState.warning,
                size: 104,
              ),
              const SizedBox(height: GuardianSpace.sm),
              Text(
                passed ? strings.lessonDone : strings.lessonNotPassed,
                textAlign: TextAlign.center,
                style: context.text.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                strings.quizResult(result.correct, result.total),
                textAlign: TextAlign.center,
                style: context.text.bodyLarge,
              ),
              if (best != null && (progress?.attempts ?? 0) > 1)
                Text(
                  '${strings.bestResult}: ${best.correct}/${best.total}',
                  style: context.text.bodyMedium?.copyWith(
                    color: palette.muted,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: GuardianSpace.lg),
        if (notSynced)
          Padding(
            padding: const EdgeInsets.only(bottom: GuardianSpace.md),
            child: NoticePanel(
              icon: Icons.cloud_off_rounded,
              color: palette.warning,
              message: strings.progressNotSynced,
            ),
          ),
        if (!passed) _Lead(strings.lessonNotPassedText),
        _Title(strings.rememberThis),
        for (final item in lesson.takeaways)
          _IconLine(
            Icons.bookmark_added_outlined,
            palette.success,
            item.of(ukrainian: strings.uk),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onRepeat,
            icon: const Icon(Icons.replay_rounded, size: 19),
            label: Text(strings.repeatQuiz),
          ),
        ),
      ],
    );
  }
}
