import 'package:flutter/material.dart';

import '../app/design_system.dart';
import '../app/learning_progress.dart';
import '../app/strings.dart';
import '../services/lessons.dart';

const _icons = {
  'cyber-basics': AppIcons.shieldHalf,
  'phishing': AppIcons.fishingHook,
  'scam-sites': AppIcons.store,
  'passwords': AppIcons.keyRound,
  'two-factor': AppIcons.monitorSmartphone,
  'mail-safety': AppIcons.paperclip,
  'social-media': AppIcons.usersRound,
  'phone-basics': AppIcons.smartphone,
  'safe-browsing': AppIcons.globe,
  'url-analysis': AppIcons.link2,
  'qr-safety': AppIcons.qrCode,
  'mail-headers': AppIcons.mailSearch,
  'phone-scams': AppIcons.phoneCall,
  'public-networks': AppIcons.wifi,
  'malware': AppIcons.bug,
  'windows-safety': AppIcons.monitor,
  'android-permissions': AppIcons.slidersHorizontal,
  'password-managers': AppIcons.lockKeyhole,
  'oauth-safety': AppIcons.logIn,
  'phishing-domains': AppIcons.scanSearch,
  'http-tls': AppIcons.globeLock,
  'forensics': AppIcons.fingerprintPattern,
  'windows-processes': AppIcons.cpu,
  'traffic-analysis': AppIcons.network,
  'siem-detection': AppIcons.radar,
  'ransomware': AppIcons.biohazard,
  'threat-intelligence': AppIcons.waypoints,
  'api-oauth': AppIcons.webhook,
  'threat-modeling': AppIcons.gitBranch,
  'incident-response': AppIcons.siren,
  'cloud-security': AppIcons.cloudCheck,
};

extension LessonAppearance on Lesson {
  IconData get icon => _icons[id] ?? AppIcons.graduationCap;

  /// Steps of the reader before the test: goals, theory, example, practice
  /// and control questions.
  int get stepsBeforeTest => sections.length + 4;
}

/// How hard a level is, as one, two or three bars.
class DifficultyBars extends StatelessWidget {
  const DifficultyBars({super.key, required this.level});

  final String level;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final filled = Lesson.levels.indexOf(level) + 1;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var bar = 1; bar <= Lesson.levels.length; bar++)
          Container(
            width: 4,
            height: 4 + bar * 3,
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: bar <= filled ? palette.accent : palette.outlineStrong,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
      ],
    );
  }
}

class LessonCard extends StatelessWidget {
  const LessonCard({
    super.key,
    required this.lesson,
    required this.strings,
    required this.progress,
    required this.onOpen,
  });

  final Lesson lesson;
  final AppStrings strings;
  final LessonProgress? progress;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final completed = progress?.done ?? false;
    final step = progress?.step ?? 0;
    final started = !completed && step > 0;
    final best = progress?.best;
    return SecurityCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(GuardianSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(
                lesson.icon,
                tone: completed ? Tone.success : Tone.accent,
              ),
              const SizedBox(width: GuardianSpace.sm),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: completed
                      ? StatusBadge(
                          label: strings.lessonCompleted,
                          tone: Tone.success,
                          icon: AppIcons.check,
                        )
                      : started
                      ? StatusBadge(
                          label: strings.lessonStarted,
                          tone: Tone.warning,
                          icon: AppIcons.clock,
                        )
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: GuardianSpace.md),
          Text(
            lesson.title.of(ukrainian: strings.uk),
            style: context.text.titleMedium,
          ),
          const SizedBox(height: GuardianSpace.xs),
          Text(
            lesson.summary.of(ukrainian: strings.uk),
            style: context.text.bodySmall,
          ),
          const SizedBox(height: GuardianSpace.md),
          if (started) ...[
            AnimatedBar(
              value: step / lesson.stepsBeforeTest,
              color: palette.warning,
              height: 4,
            ),
            const SizedBox(height: GuardianSpace.md),
          ],
          Wrap(
            spacing: GuardianSpace.lg,
            runSpacing: 6,
            children: [
              _Fact(AppIcons.clock, strings.minutes(lesson.minutes)),
              if (best != null)
                _Fact(
                  AppIcons.clipboardCheck,
                  '${strings.bestResult}: ${best.correct}/${best.total}',
                ),
              if (progress?.practiced ?? false)
                _Fact(AppIcons.target, strings.practiceSolved),
            ],
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: context.palette.faint),
      const SizedBox(width: 5),
      Flexible(child: Text(text, style: context.text.labelSmall)),
    ],
  );
}
