import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/learning_progress.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/lessons.dart';
import 'lesson_reader.dart';

const _levelIcons = {
  'beginner': Icons.shield_outlined,
  'intermediate': Icons.policy_outlined,
  'advanced': Icons.biotech_outlined,
};

Color _levelColor(BuildContext context, String level) => switch (level) {
  'beginner' => context.palette.cyan,
  'intermediate' => context.palette.blue,
  _ => context.palette.purple,
};

class LearningPage extends ConsumerStatefulWidget {
  const LearningPage({super.key});

  @override
  ConsumerState<LearningPage> createState() => _LearningPageState();
}

class _LearningPageState extends ConsumerState<LearningPage> {
  final _search = TextEditingController();
  String _level = '';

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
                if (lesson.level == level && lesson.matches(search)) lesson,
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
          const SizedBox(height: GuardianSpace.md),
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
          const SizedBox(height: GuardianSpace.md),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: strings.searchLessons,
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.md),
              child: SurfaceCard(
                child: EmptyState(
                  icon: Icons.search_off_rounded,
                  title: strings.noLessonsMatching,
                  message: strings.noLessonsMatchingText,
                ),
              ),
            ),
          for (final group in groups) ...[
            const SizedBox(height: GuardianSpace.lg),
            SectionHeading(strings.lessonLevel(group.level)),
            const SizedBox(height: GuardianSpace.sm),
            CardGrid(
              minimumWidth: 290,
              maximumColumns: 3,
              children: [
                for (final lesson in group.lessons)
                  _LessonCard(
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
    final palette = context.palette;
    final next = overview.next;
    final average = overview.averageResult;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${strings.yourLevel}: ${strings.lessonLevel(overview.level)}',
          style: context.text.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: GuardianSpace.sm),
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            StatusBadge(
              label: strings.lessonsDone(
                overview.done,
                overview.lessons.length,
              ),
              color: palette.success,
              icon: Icons.menu_book_outlined,
            ),
            StatusBadge(
              label: strings.practiceDone(
                overview.practiced,
                overview.lessons.length,
              ),
              color: palette.cyan,
              icon: Icons.fact_check_outlined,
            ),
            if (average != null)
              StatusBadge(
                label: '${strings.averageResult}: $average%',
                color: palette.purple,
                icon: Icons.insights_rounded,
              ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        if (next == null)
          Text(strings.allLessonsDone, style: context.text.bodyLarge)
        else ...[
          Text(
            '${overview.isStarted ? strings.continueWith : strings.recommended}: '
            '${next.title.of(ukrainian: strings.uk)}',
            style: context.text.bodyLarge,
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: overview.isStarted
                ? strings.continueLesson
                : strings.startLesson,
            icon: Icons.play_arrow_rounded,
            onPressed: () => onOpen(next),
          ),
        ],
      ],
    );
    return SurfaceCard(
      accent: next == null ? palette.success : palette.primary,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final ring = _PercentRing(
            percent: overview.percent,
            label: strings.learned,
          );
          return constraints.maxWidth < 460
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: ring),
                    const SizedBox(height: GuardianSpace.md),
                    details,
                  ],
                )
              : Row(
                  children: [
                    ring,
                    const SizedBox(width: GuardianSpace.lg),
                    Expanded(child: details),
                  ],
                );
        },
      ),
    );
  }
}

class _PercentRing extends StatelessWidget {
  const _PercentRing({required this.percent, required this.label});

  final int percent;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$label: $percent%',
    excludeSemantics: true,
    child: SizedBox.square(
      dimension: 128,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: percent / 100),
        duration: Motion.of(context, const Duration(milliseconds: 900)),
        curve: Motion.curve,
        builder: (context, value, _) => Stack(
          fit: StackFit.expand,
          children: [
            CircularProgressIndicator(
              value: value,
              strokeWidth: 10,
              strokeCap: StrokeCap.round,
              color: context.palette.primary,
              backgroundColor: context.palette.outline.withValues(alpha: 0.5),
            ),
            Center(
              child: Text(
                '${(value * 100).round()}%',
                textScaler: TextScaler.noScaling,
                style: context.text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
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
    final color = _levelColor(context, level);
    final done = overview.doneIn(level);
    final count = overview.countIn(level);
    return Semantics(
      selected: selected,
      child: InteractiveSurfaceCard(
        onTap: onTap,
        padding: const EdgeInsets.all(18),
        accent: color,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconTile(_levelIcons[level]!, color: color),
                const Spacer(),
                Icon(
                  selected
                      ? Icons.filter_alt_rounded
                      : Icons.filter_alt_outlined,
                  size: 20,
                  color: selected ? color : context.palette.muted,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              strings.lessonLevel(level),
              style: context.text.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              strings.levelAbout(level),
              style: context.text.bodySmall?.copyWith(
                color: context.palette.muted,
              ),
            ),
            const SizedBox(height: 12),
            AnimatedBar(value: done / count, color: color),
            const SizedBox(height: 6),
            Text('$done / $count', style: context.text.labelMedium),
          ],
        ),
      ),
    );
  }
}

class _LessonCard extends StatelessWidget {
  const _LessonCard({
    super.key,
    required this.lesson,
    required this.strings,
    required this.progress,
    required this.onOpen,
  });

  static const _icons = {
    'cyber-basics': Icons.health_and_safety_outlined,
    'phishing': Icons.phishing_rounded,
    'scam-sites': Icons.storefront_outlined,
    'passwords': Icons.key_outlined,
    'two-factor': Icons.phonelink_lock_rounded,
    'mail-safety': Icons.attach_email_outlined,
    'social-media': Icons.groups_outlined,
    'phone-basics': Icons.phone_android_rounded,
    'safe-browsing': Icons.travel_explore_rounded,
    'url-analysis': Icons.link_rounded,
    'qr-safety': Icons.qr_code_2_rounded,
    'mail-headers': Icons.mark_email_read_outlined,
    'phone-scams': Icons.phone_in_talk_outlined,
    'public-networks': Icons.wifi_rounded,
    'malware': Icons.bug_report_outlined,
    'windows-safety': Icons.desktop_windows_outlined,
    'android-permissions': Icons.tune_rounded,
    'password-managers': Icons.fingerprint_rounded,
    'oauth-safety': Icons.login_rounded,
    'phishing-domains': Icons.manage_search_rounded,
    'http-tls': Icons.https_outlined,
    'forensics': Icons.biotech_outlined,
    'windows-processes': Icons.memory_rounded,
    'traffic-analysis': Icons.lan_outlined,
    'siem-detection': Icons.radar_rounded,
    'ransomware': Icons.lock_reset_rounded,
    'threat-intelligence': Icons.hub_outlined,
    'api-oauth': Icons.api_rounded,
    'threat-modeling': Icons.account_tree_outlined,
    'incident-response': Icons.emergency_outlined,
    'cloud-security': Icons.cloud_done_outlined,
  };

  final Lesson lesson;
  final AppStrings strings;
  final LessonProgress? progress;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final completed = progress?.done ?? false;
    final started = !completed && (progress?.step ?? 0) > 0;
    final color = completed
        ? palette.success
        : _levelColor(context, lesson.level);
    final best = progress?.best;
    return InteractiveSurfaceCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(20),
      accent: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(
                _icons[lesson.id] ?? Icons.school_outlined,
                color: color,
              ),
              const SizedBox(width: GuardianSpace.sm),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: completed
                      ? StatusBadge(
                          label: strings.lessonCompleted,
                          color: palette.success,
                          icon: Icons.check_rounded,
                        )
                      : started
                      ? StatusBadge(
                          label: strings.lessonStarted,
                          color: palette.warning,
                          icon: Icons.timelapse_rounded,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            lesson.title.of(ukrainian: strings.uk),
            style: context.text.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: GuardianSpace.xs),
          Text(
            lesson.summary.of(ukrainian: strings.uk),
            style: context.text.bodyMedium?.copyWith(color: palette.muted),
          ),
          const SizedBox(height: 14),
          Text(
            [
              strings.minutes(lesson.minutes),
              if (best != null)
                '${strings.bestResult}: ${best.correct}/${best.total}',
              if (progress?.practiced ?? false) strings.practiceSolved,
            ].join(' · '),
            style: context.text.labelMedium?.copyWith(color: palette.muted),
          ),
        ],
      ),
    );
  }
}
