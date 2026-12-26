import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/design_system.dart';
import '../app/strings.dart';
import '../services/lessons.dart';
import 'lesson_theory.dart';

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
      _Mark.none => selected ? palette.accent : null,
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
            padding: const EdgeInsets.symmetric(
              horizontal: GuardianSpace.lg,
              vertical: GuardianSpace.md,
            ),
            textStyle: context.text.bodyLarge,
            backgroundColor: color?.withValues(alpha: 0.08) ?? palette.surface,
            disabledForegroundColor: mark == _Mark.none
                ? palette.muted
                : palette.text,
            side: BorderSide(
              color: color?.withValues(alpha: 0.6) ?? palette.outlineStrong,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null)
                Padding(
                  padding: const EdgeInsets.only(
                    top: 2,
                    right: GuardianSpace.md,
                  ),
                  child: Icon(icon, size: 18, color: color ?? palette.faint),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(text),
                    if (why != null)
                      Padding(
                        padding: const EdgeInsets.only(top: GuardianSpace.xs),
                        child: Text(why!, style: context.text.bodySmall),
                      ),
                  ],
                ),
              ),
              if (mark != _Mark.none)
                Padding(
                  padding: const EdgeInsets.only(
                    top: 2,
                    left: GuardianSpace.sm,
                  ),
                  child: Icon(
                    switch (mark) {
                      _Mark.right => AppIcons.circleCheck,
                      _Mark.missed => AppIcons.circleAlert,
                      _ => AppIcons.circleX,
                    },
                    size: 18,
                    color: color,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A practical task: something to examine and the answers to choose from.
class PracticeTask extends StatefulWidget {
  const PracticeTask({
    super.key,
    required this.practice,
    required this.strings,
    required this.onSolved,
  });

  final Practice practice;
  final AppStrings strings;
  final VoidCallback onSolved;

  @override
  State<PracticeTask> createState() => _PracticeTaskState();
}

class _PracticeTaskState extends State<PracticeTask> {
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
    final uk = strings.uk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LessonHeading(practice.prompt.of(ukrainian: uk)),
        LessonLead(
          practice.isSingle ? strings.chooseOne : strings.chooseSeveral,
        ),
        if (practice.artifact case final artifact?)
          Padding(
            padding: const EdgeInsets.only(bottom: GuardianSpace.lg),
            child: InsetPanel(
              padding: const EdgeInsets.all(GuardianSpace.lg),
              child: Text(
                artifact.of(ukrainian: uk),
                style: context.text.bodyMedium?.mono.copyWith(height: 1.55),
              ),
            ),
          ),
        for (final (index, option) in practice.options.indexed)
          _Choice(
            text: option.text.of(ukrainian: uk),
            selected: _chosen.contains(index),
            icon: switch ((practice.isSingle, _chosen.contains(index))) {
              (true, true) => AppIcons.circleDot,
              (true, false) => AppIcons.circle,
              (false, true) => AppIcons.squareCheck,
              (false, false) => AppIcons.square,
            },
            mark: _mark(index, option),
            why: _checked ? option.why.of(ukrainian: uk) : null,
            onTap: _checked ? null : () => _choose(index),
          ),
        const SizedBox(height: GuardianSpace.sm),
        if (!_checked)
          Align(
            alignment: Alignment.centerLeft,
            child: SecondaryButton(
              onPressed: _chosen.isEmpty ? null : _check,
              icon: AppIcons.listChecks,
              label: strings.checkAnswer,
            ),
          )
        else
          Reveal(
            child: NotificationCard(
              icon: _solved ? AppIcons.badgeCheck : AppIcons.lightbulb,
              tone: _solved ? Tone.success : Tone.warning,
              message: _solved ? strings.practiceRight : strings.practiceWrong,
              action: _solved
                  ? null
                  : SecondaryButton(
                      icon: AppIcons.rotateCcw,
                      label: strings.retry,
                      onPressed: () => setState(() {
                        _chosen.clear();
                        _checked = false;
                      }),
                    ),
            ),
          ),
      ],
    );
  }
}

/// A question to answer for oneself before looking at the answer.
class ControlQuestion extends StatefulWidget {
  const ControlQuestion({
    super.key,
    required this.question,
    required this.answer,
    required this.strings,
  });

  final String question;
  final String answer;
  final AppStrings strings;

  @override
  State<ControlQuestion> createState() => _ControlQuestionState();
}

class _ControlQuestionState extends State<ControlQuestion> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: GuardianSpace.md),
    child: InsetPanel(
      padding: const EdgeInsets.all(GuardianSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.question, style: context.text.titleMedium),
          const SizedBox(height: GuardianSpace.sm),
          SwitchReveal(
            child: _open
                ? LessonText(widget.answer)
                : TextButton.icon(
                    onPressed: () => setState(() => _open = true),
                    icon: const Icon(AppIcons.eye),
                    label: Text(widget.strings.showAnswer),
                  ),
          ),
        ],
      ),
    ),
  );
}

/// One question of the test; the answer is final.
class TestQuestion extends StatelessWidget {
  const TestQuestion({
    super.key,
    required this.number,
    required this.question,
    required this.ukrainian,
    required this.answer,
    required this.onAnswer,
  });

  final int number;
  final QuizQuestion question;
  final bool ukrainian;
  final int? answer;
  final ValueChanged<int> onAnswer;

  @override
  Widget build(BuildContext context) {
    final answered = answer != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: GuardianSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$number.',
                style: context.text.titleMedium?.digits.copyWith(
                  color: context.palette.accent,
                ),
              ),
              const SizedBox(width: GuardianSpace.sm),
              Expanded(
                child: Text(
                  question.question.of(ukrainian: ukrainian),
                  style: context.text.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: GuardianSpace.md),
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
                ? LessonLead(question.why.of(ukrainian: ukrainian))
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
