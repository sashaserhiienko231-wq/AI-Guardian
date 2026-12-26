import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/learning_progress.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/lessons.dart';
import 'lesson_card.dart';
import 'lesson_reader.dart';

enum _Show { all, open, done }

class LearningPage extends ConsumerStatefulWidget {
  const LearningPage({super.key});

  @override
  ConsumerState<LearningPage> createState() => _LearningPageState();
}

class _LearningPageState extends ConsumerState<LearningPage> {
  final _search = TextEditingController();
  String _level = '';
  _Show _show = _Show.all;

  @override
  void initState() {
    super.initState();
    // The lessons work without the server, so a failed exchange of progress is
    // repeated on the next visit and does not interrupt reading.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(learningProgressProvider.notifier).synchronize(),
    );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _open(Lesson lesson) async {
    Lesson? next = lesson;
    while (next != null && mounted) {
      final strings = ref.read(stringsProvider);
      final current = next;
      next = await showGuardianPanel<Lesson>(
        context,
        title: current.title.of(ukrainian: strings.uk),
        closeLabel: strings.close,
        width: 760,
        tall: true,
        builder: (context) => LessonReader(lesson: current),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final overview = ref.watch(learningOverviewProvider);
    final progress = ref.watch(learningProgressProvider);
    final search = _search.text.trim().toLowerCase();
    final groups = [
      for (final level in Lesson.levels)
        if (_level.isEmpty || _level == level)
          (
            level: level,
            lessons: [
              for (final lesson in overview.lessons)
                if (lesson.level == level &&
                    lesson.matches(search) &&
                    switch (_show) {
                      _Show.all => true,
                      _Show.open => !overview.isDone(lesson),
                      _Show.done => overview.isDone(lesson),
                    })
                  lesson,
            ],
          ),
    ].where((group) => group.lessons.isNotEmpty);

    return PageScaffold(
      title: strings.learningCenter,
      subtitle: strings.learningSubtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Summary(overview: overview, strings: strings, onOpen: _open),
          const SizedBox(height: GuardianSpace.lg),
          CardGrid(
            minimumWidth: 230,
            maximumColumns: 3,
            children: [
              for (final level in Lesson.levels)
                _LevelCard(
                  level: level,
                  overview: overview,
                  strings: strings,
                  selected: _level == level,
                  onTap: () =>
                      setState(() => _level = _level == level ? '' : level),
                ),
            ],
          ),
          const SizedBox(height: GuardianSpace.lg),
          LayoutBuilder(
            builder: (context, constraints) {
              final field = SearchField(
                controller: _search,
                hint: strings.searchLessons,
                clearLabel: strings.clearSearch,
                onChanged: (_) => setState(() {}),
              );
              final show = AppSegments<_Show>(
                value: _show,
                items: {
                  _Show.all: (strings.lessonsAll, null),
                  _Show.open: (strings.lessonsOpen, null),
                  _Show.done: (strings.lessonsFinished, null),
                },
                onChanged: (value) => setState(() => _show = value),
              );
              return constraints.maxWidth < 640
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        field,
                        const SizedBox(height: GuardianSpace.md),
                        show,
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: field),
                        const SizedBox(width: GuardianSpace.lg),
                        show,
                      ],
                    );
            },
          ),
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.lg),
              child: SecurityCard(
                child: _show == _Show.done && search.isEmpty
                    ? EmptyState(
                        icon: AppIcons.bookOpenCheck,
                        title: strings.noLessonsFinished,
                        message: strings.noLessonsFinishedText,
                      )
                    : EmptyState(
                        icon: AppIcons.searchX,
                        title: strings.noLessonsMatching,
                        message: strings.noLessonsMatchingText,
                      ),
              ),
            ),
          for (final group in groups) ...[
            const SizedBox(height: GuardianSpace.xl),
            Row(
              children: [
                DifficultyBars(level: group.level),
                const SizedBox(width: GuardianSpace.sm),
                Expanded(
                  child: SectionHeader(strings.lessonLevel(group.level)),
                ),
              ],
            ),
            const SizedBox(height: GuardianSpace.md),
            CardGrid(
              minimumWidth: 270,
              maximumColumns: 4,
              children: [
                for (final lesson in group.lessons)
                  LessonCard(
                    key: ValueKey(lesson.id),
                    lesson: lesson,
                    strings: strings,
                    progress: progress[lesson.id],
                    onOpen: () => _open(lesson),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Progress as a whole, and the lesson to go on with.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.overview,
    required this.strings,
    required this.onOpen,
  });

  final LearningOverview overview;
  final AppStrings strings;
  final ValueChanged<Lesson> onOpen;

  @override
  Widget build(BuildContext context) {
    final next = overview.next;
    final average = overview.averageResult;
    return SecurityCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(GuardianSpace.xl),
            child: Row(
              children: [
                ScoreRing(
                  value: overview.percent,
                  unit: '%',
                  tone: next == null ? Tone.success : Tone.accent,
                  size: 104,
                  caption: strings.learned,
                ),
                const SizedBox(width: GuardianSpace.xl),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${strings.yourLevel}: '
                        '${strings.lessonLevel(overview.level)}',
                        style: context.text.headlineSmall,
                      ),
                      const SizedBox(height: GuardianSpace.md),
                      Wrap(
                        spacing: GuardianSpace.sm,
                        runSpacing: GuardianSpace.sm,
                        children: [
                          StatusBadge(
                            label: strings.lessonsDone(
                              overview.done,
                              overview.lessons.length,
                            ),
                            tone: overview.done == 0
                                ? Tone.neutral
                                : Tone.success,
                            icon: AppIcons.bookOpenCheck,
                          ),
                          StatusBadge(
                            label: strings.practiceDone(
                              overview.practiced,
                              overview.lessons.length,
                            ),
                            tone: overview.practiced == 0
                                ? Tone.neutral
                                : Tone.success,
                            icon: AppIcons.target,
                          ),
                          if (average != null)
                            StatusBadge(
                              label: '${strings.averageResult}: $average%',
                              tone: Tone.accent,
                              icon: AppIcons.clipboardCheck,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GuardianSpace.xl,
              vertical: GuardianSpace.lg,
            ),
            child: next == null
                ? Row(
                    children: [
                      const IconTile(AppIcons.trophy, tone: Tone.success),
                      const SizedBox(width: GuardianSpace.md),
                      Expanded(child: Text(strings.allLessonsDone)),
                    ],
                  )
                : _Next(
                    lesson: next,
                    started: overview.isStarted,
                    strings: strings,
                    onOpen: () => onOpen(next),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Next extends StatelessWidget {
  const _Next({
    required this.lesson,
    required this.started,
    required this.strings,
    required this.onOpen,
  });

  final Lesson lesson;
  final bool started;
  final AppStrings strings;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final words = Row(
        children: [
          IconTile(lesson.icon),
          const SizedBox(width: GuardianSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${started ? strings.continueWith : strings.recommended}: '
                  '${lesson.title.of(ukrainian: strings.uk)}',
                  style: context.text.titleSmall,
                ),
                Text(
                  strings.minutes(lesson.minutes),
                  style: context.text.labelSmall,
                ),
              ],
            ),
          ),
        ],
      );
      final button = PrimaryButton(
        label: started ? strings.continueLesson : strings.startLesson,
        icon: started ? AppIcons.arrowRight : AppIcons.play,
        iconAtEnd: started,
        onPressed: onOpen,
      );
      return constraints.maxWidth < 560
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                words,
                const SizedBox(height: GuardianSpace.md),
                button,
              ],
            )
          : Row(
              children: [
                Expanded(child: words),
                const SizedBox(width: GuardianSpace.lg),
                button,
              ],
            );
    },
  );
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({
    required this.level,
    required this.overview,
    required this.strings,
    required this.selected,
    required this.onTap,
  });

  final String level;
  final LearningOverview overview;
  final AppStrings strings;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final done = overview.doneIn(level);
    final count = overview.countIn(level);
    final palette = context.palette;
    return Semantics(
      selected: selected,
      child: SecurityCard(
        onTap: onTap,
        padding: const EdgeInsets.all(GuardianSpace.lg),
        tone: selected ? Tone.accent : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DifficultyBars(level: level),
                const SizedBox(width: GuardianSpace.sm),
                Expanded(
                  child: Text(
                    strings.lessonLevel(level),
                    style: context.text.titleMedium,
                  ),
                ),
                Icon(
                  selected ? AppIcons.funnelX : AppIcons.funnel,
                  size: 16,
                  color: selected ? palette.accent : palette.faint,
                ),
              ],
            ),
            const SizedBox(height: GuardianSpace.xs),
            Text(strings.levelAbout(level), style: context.text.bodySmall),
            const SizedBox(height: GuardianSpace.md),
            Row(
              children: [
                Expanded(
                  child: AnimatedBar(
                    value: count == 0 ? 0 : done / count,
                    color: done == count ? palette.success : palette.accent,
                  ),
                ),
                const SizedBox(width: GuardianSpace.md),
                Text('$done / $count', style: context.text.labelMedium?.digits),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
