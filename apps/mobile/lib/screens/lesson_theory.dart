import 'package:flutter/material.dart';

import '../app/design_system.dart';
import '../app/strings.dart';
import '../services/lessons.dart';

/// A quiet remark above the content of a step.
class LessonLead extends StatelessWidget {
  const LessonLead(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: GuardianSpace.lg),
    child: Text(
      text,
      style: context.text.bodyMedium?.copyWith(color: context.palette.muted),
    ),
  );
}

/// Long texts are read here, so the lines are further apart than elsewhere.
class LessonText extends StatelessWidget {
  const LessonText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: context.text.bodyLarge?.copyWith(height: 1.6));
}

class LessonHeading extends StatelessWidget {
  const LessonHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: GuardianSpace.md),
    child: Semantics(
      header: true,
      child: Text(text, style: context.text.titleLarge),
    ),
  );
}

class LessonPoint extends StatelessWidget {
  const LessonPoint({
    super.key,
    required this.icon,
    required this.text,
    this.tone = Tone.accent,
  });

  final IconData icon;
  final String text;
  final Tone tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(icon, size: 18, color: tone.of(context)),
        ),
        const SizedBox(width: GuardianSpace.md),
        Expanded(child: LessonText(text)),
      ],
    ),
  );
}

class LessonIntroduction extends StatelessWidget {
  const LessonIntroduction({
    super.key,
    required this.lesson,
    required this.strings,
  });

  final Lesson lesson;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LessonText(lesson.summary.of(ukrainian: strings.uk)),
      const SizedBox(height: GuardianSpace.xl),
      LessonHeading(strings.youWillLearn),
      for (final goal in lesson.goals)
        LessonPoint(
          icon: AppIcons.target,
          text: goal.of(ukrainian: strings.uk),
        ),
      const SizedBox(height: GuardianSpace.lg),
      LessonHeading(strings.diagramTitle),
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
    Widget node(int index) => Reveal(
      order: index,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: palette.raised,
          border: Border.all(color: palette.outlineStrong),
          borderRadius: BorderRadius.circular(GuardianRadius.medium),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${index + 1}  ',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: palette.accent,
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
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Icon(
                        AppIcons.arrowDown,
                        size: 16,
                        color: palette.faint,
                      ),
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
                            AppIcons.arrowRight,
                            size: 16,
                            color: palette.faint,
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

class LessonTheory extends StatelessWidget {
  const LessonTheory({super.key, required this.section, required this.strings});

  final LessonSection section;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LessonHeading(section.title.of(ukrainian: strings.uk)),
      LessonText(section.text.of(ukrainian: strings.uk)),
      if (section.example case final example?)
        Padding(
          padding: const EdgeInsets.only(top: GuardianSpace.xl),
          child: NotificationCard(
            icon: AppIcons.lightbulb,
            tone: Tone.warning,
            title: strings.fromLife,
            message: example.of(ukrainian: strings.uk),
          ),
        ),
    ],
  );
}

/// An example done together, as a line of numbered steps.
class LessonWalkthrough extends StatelessWidget {
  const LessonWalkthrough({
    super.key,
    required this.lesson,
    required this.strings,
  });

  final Lesson lesson;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final steps = lesson.walkthrough.steps;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LessonHeading(lesson.walkthrough.title.of(ukrainian: strings.uk)),
        for (final (index, step) in steps.indexed)
          Reveal(
            order: index,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: palette.accent.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 1}',
                          textScaler: TextScaler.noScaling,
                          style: context.text.labelLarge?.digits.copyWith(
                            color: palette.accent,
                          ),
                        ),
                      ),
                      if (index < steps.length - 1)
                        Expanded(
                          child: Container(
                            width: 1.5,
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            color: palette.outlineStrong,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: GuardianSpace.lg),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(
                        top: 2,
                        bottom: GuardianSpace.lg,
                      ),
                      child: LessonText(step.of(ukrainian: strings.uk)),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
