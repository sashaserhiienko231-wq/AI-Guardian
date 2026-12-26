import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/password_tools.dart';
import 'password_generator_card.dart';
import 'shared_widgets.dart';

class PasswordPage extends ConsumerWidget {
  const PasswordPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    return PageScaffold(
      title: strings.passwordCenter,
      subtitle: strings.passwordSubtitle,
      child: SplitLayout(
        primary: _PasswordCheck(strings: strings),
        secondary: PasswordGeneratorCard(strings: strings),
      ),
    );
  }
}

/// What is known about the password in the lists of leaked ones.
sealed class _Leaks {}

class _NotChecked extends _Leaks {}

class _Checking extends _Leaks {}

class _Checked extends _Leaks {
  _Checked(this.count);

  final int count;
}

class _Failed extends _Leaks {}

class _PasswordCheck extends ConsumerStatefulWidget {
  const _PasswordCheck({required this.strings});

  final AppStrings strings;

  @override
  ConsumerState<_PasswordCheck> createState() => _PasswordCheckState();
}

class _PasswordCheckState extends ConsumerState<_PasswordCheck> {
  final _password = TextEditingController();
  final _service = TextEditingController();
  bool _hidden = true;
  PasswordReview? _review;
  _Leaks _leaks = _NotChecked();

  @override
  void dispose() {
    _password.dispose();
    _service.dispose();
    super.dispose();
  }

  void _update({bool passwordChanged = true}) => setState(() {
    final text = _password.text;
    _review = text.isEmpty
        ? null
        : PasswordReview.of(text, service: _service.text);
    // An answer about the previous text must not be shown for this one.
    if (passwordChanged) _leaks = _NotChecked();
  });

  void _clear() {
    _password.clear();
    _service.clear();
    _update();
  }

  Future<void> _checkLeaks() async {
    final password = _password.text;
    final started = _Checking();
    setState(() => _leaks = started);
    _Leaks result;
    try {
      result = _Checked(await ref.read(breachCheckProvider).count(password));
    } on DioException {
      result = _Failed();
    } on FormatException {
      result = _Failed();
    }
    if (!mounted || !identical(_leaks, started)) return;
    ref.read(passwordChecksProvider.notifier).increase();
    setState(() => _leaks = result);
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final review = _review;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SecurityCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardGrid(
                minimumWidth: 230,
                maximumColumns: 2,
                children: [
                  AppTextField(
                    fieldKey: const Key('password-input'),
                    controller: _password,
                    label: strings.passwordLabel,
                    icon: AppIcons.keyRound,
                    mono: true,
                    secret: true,
                    obscure: _hidden,
                    keyboardType: TextInputType.visiblePassword,
                    inputFormatters: [LengthLimitingTextInputFormatter(128)],
                    onChanged: (_) => _update(),
                    trailing: VisibilityButton(
                      hidden: _hidden,
                      strings: strings,
                      onPressed: () => setState(() => _hidden = !_hidden),
                    ),
                  ),
                  AppTextField(
                    fieldKey: const Key('password-service'),
                    controller: _service,
                    label: strings.passwordService,
                    hint: 'Instagram',
                    icon: AppIcons.globe,
                    inputFormatters: [LengthLimitingTextInputFormatter(80)],
                    onChanged: (_) => _update(passwordChanged: false),
                  ),
                ],
              ),
              const SizedBox(height: GuardianSpace.md),
              PrivacyNote(strings.passwordPrivacy),
            ],
          ),
        ),
        const SizedBox(height: GuardianSpace.lg),
        SwitchReveal(
          child: review == null
              ? Column(
                  key: const ValueKey('empty'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SecurityCard(
                      child: EmptyState(
                        icon: AppIcons.shieldEllipsis,
                        title: strings.passwordReview,
                        message: strings.passwordWaiting,
                      ),
                    ),
                    const SizedBox(height: GuardianSpace.lg),
                    WhatIsChecked(
                      strings: strings,
                      texts: strings.passwordFacts,
                      icons: const [
                        AppIcons.ruler,
                        AppIcons.bookOpen,
                        AppIcons.store,
                        AppIcons.database,
                      ],
                    ),
                  ],
                )
              : _result(strings, review),
        ),
      ],
    );
  }

  Widget _result(AppStrings strings, PasswordReview review) {
    final leaked = switch (_leaks) {
      _Checked(:final count) => count > 0,
      _ => false,
    };
    return SecurityCard(
      key: const ValueKey('review'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ReviewView(
            review: review,
            leaked: leaked,
            hidden: _hidden,
            strings: strings,
          ),
          const _Line(),
          _LeakSection(leaks: _leaks, strings: strings, onCheck: _checkLeaks),
          const _Line(),
          _Comparison(password: _password, strings: strings),
          const _Line(),
          Align(
            alignment: Alignment.centerLeft,
            child: SecondaryButton(
              onPressed: _clear,
              icon: AppIcons.trash2,
              label: strings.clearPassword,
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: GuardianSpace.lg),
    child: Divider(),
  );
}

class _ReviewView extends StatelessWidget {
  const _ReviewView({
    required this.review,
    required this.leaked,
    required this.hidden,
    required this.strings,
  });

  final PasswordReview review;

  /// Attackers try leaked passwords first, whatever they look like.
  final bool leaked;

  /// While the password is hidden, its fragments are not shown either.
  final bool hidden;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final score = leaked ? 0 : review.score;
    final strength = PasswordReview.strengthOf(score);
    final tone = switch (strength) {
      PasswordStrength.veryWeak || PasswordStrength.weak => Tone.danger,
      PasswordStrength.moderate => Tone.warning,
      PasswordStrength.strong || PasswordStrength.veryStrong => Tone.success,
    };
    final issues = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(strings.weakSpots),
        const SizedBox(height: GuardianSpace.xs),
        if (review.findings.isEmpty)
          ExplainedLine(
            icon: AppIcons.circleCheck,
            tone: Tone.success,
            title: strings.noIssues,
          )
        else
          for (final finding in review.findings)
            ExplainedLine(
              icon: AppIcons.triangleAlert,
              tone: Tone.warning,
              title: strings.finding(finding, showFragment: !hidden),
            ),
      ],
    );
    final advice = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(strings.recommendedActions),
        const SizedBox(height: GuardianSpace.xs),
        for (final text in strings.passwordAdvice(strength))
          ExplainedLine(
            icon: AppIcons.lightbulb,
            tone: Tone.accent,
            title: text,
          ),
      ],
    );
    final estimate = Text(
      leaked
          ? strings.crackLeaked
          : strings.crackEstimate(
              bits: review.bits,
              fast: review.secondsToGuess(1e10),
              slow: review.secondsToGuess(1e4),
            ),
      style: context.text.bodySmall,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final beside = constraints.maxWidth >= 420;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Semantics(
                      label: strings.securityScore,
                      child: ScoreRing(value: score, tone: tone, size: 104),
                    ),
                    const SizedBox(width: GuardianSpace.xl),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              strings.strength(strength),
                              style: context.text.headlineSmall?.copyWith(
                                color: tone.of(context),
                              ),
                            ),
                          ),
                          if (beside) ...[
                            const SizedBox(height: GuardianSpace.xs),
                            estimate,
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (!beside) ...[
                  const SizedBox(height: GuardianSpace.md),
                  estimate,
                ],
              ],
            );
          },
        ),
        const SizedBox(height: GuardianSpace.lg),
        _Scale(score: score, color: tone.of(context)),
        const SizedBox(height: GuardianSpace.lg),
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            StatusBadge(
              label: strings.characters(review.length),
              tone: review.length >= 12 ? Tone.success : Tone.warning,
              icon: AppIcons.ruler,
            ),
            for (final (present, label) in [
              (review.lowercase, strings.lowercase),
              (review.uppercase, strings.uppercase),
              (review.digits, strings.digits),
              (review.symbols, strings.symbols),
            ])
              StatusBadge(
                label: label,
                tone: present ? Tone.success : Tone.neutral,
                icon: present ? AppIcons.check : AppIcons.minus,
              ),
          ],
        ),
        const SizedBox(height: GuardianSpace.xl),
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 560
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    issues,
                    const SizedBox(height: GuardianSpace.lg),
                    advice,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: issues),
                    const SizedBox(width: GuardianSpace.xxl),
                    Expanded(child: advice),
                  ],
                ),
        ),
        const SizedBox(height: GuardianSpace.md),
        Text(strings.heuristicDisclosure, style: context.text.labelSmall),
      ],
    );
  }
}

/// Five steps, one for every level, that fill up smoothly.
class _Scale extends StatelessWidget {
  const _Scale({required this.score, required this.color});

  final int score;
  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: score / 20),
    duration: Motion.of(context, Motion.slow),
    curve: Motion.curve,
    builder: (context, filled, _) => Row(
      children: [
        for (var step = 0; step < 5; step++) ...[
          if (step > 0) const SizedBox(width: 4),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: ColoredBox(
                color: context.palette.raised,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: (filled - step).clamp(0, 1).toDouble(),
                    child: AnimatedContainer(
                      duration: Motion.of(context, Motion.normal),
                      height: 6,
                      color: color,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class _LeakSection extends StatelessWidget {
  const _LeakSection({
    required this.leaks,
    required this.strings,
    required this.onCheck,
  });

  final _Leaks leaks;
  final AppStrings strings;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    Widget notice(IconData icon, Tone tone, String title, String message) =>
        Reveal(
          key: ValueKey(title),
          child: Semantics(
            liveRegion: true,
            child: NotificationCard(
              icon: icon,
              tone: tone,
              title: title,
              message: message,
            ),
          ),
        );
    final result = switch (leaks) {
      _Checked(count: 0) => notice(
        AppIcons.shieldCheck,
        Tone.success,
        strings.leakNotFound,
        strings.leakNotFoundText,
      ),
      _Checked(:final count) => notice(
        AppIcons.shieldX,
        Tone.danger,
        strings.leakFound(count),
        strings.leakFoundText,
      ),
      _Failed() => notice(
        AppIcons.cloudOff,
        Tone.warning,
        strings.leakUnknown,
        strings.leakUnknownText,
      ),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          strings.leaksTitle,
          icon: AppIcons.database,
          subtitle: strings.leakPrivacy,
        ),
        const SizedBox(height: GuardianSpace.md),
        if (result != null) ...[
          result,
          if (leaks is! _Checked) const SizedBox(height: GuardianSpace.md),
        ],
        if (leaks is! _Checked)
          Align(
            alignment: Alignment.centerLeft,
            child: PrimaryButton(
              label: leaks is _Failed
                  ? strings.repeatCheck
                  : strings.checkLeaks,
              icon: AppIcons.searchCheck,
              busy: leaks is _Checking,
              onPressed: onCheck,
            ),
          ),
      ],
    );
  }
}

/// Compares with another password only when the person types it in here.
class _Comparison extends StatefulWidget {
  const _Comparison({required this.password, required this.strings});

  final TextEditingController password;
  final AppStrings strings;

  @override
  State<_Comparison> createState() => _ComparisonState();
}

class _ComparisonState extends State<_Comparison> {
  final _other = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return Disclosure(
      title: strings.comparePasswords,
      icon: AppIcons.copyCheck,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            fieldKey: const Key('password-other'),
            controller: _other,
            label: strings.otherPassword,
            helper: strings.otherPasswordHint,
            mono: true,
            secret: true,
            obscure: _hidden,
            keyboardType: TextInputType.visiblePassword,
            inputFormatters: [LengthLimitingTextInputFormatter(128)],
            trailing: VisibilityButton(
              hidden: _hidden,
              strings: strings,
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
          ListenableBuilder(
            listenable: Listenable.merge([_other, widget.password]),
            builder: (context, _) {
              if (_other.text.isEmpty) return const SizedBox.shrink();
              final likeness = comparePasswords(
                widget.password.text,
                _other.text,
              );
              return Padding(
                padding: const EdgeInsets.only(top: GuardianSpace.sm),
                child: ExplainedLine(
                  icon: likeness == PasswordLikeness.different
                      ? AppIcons.circleCheck
                      : AppIcons.triangleAlert,
                  tone: switch (likeness) {
                    PasswordLikeness.same => Tone.danger,
                    PasswordLikeness.variant => Tone.warning,
                    PasswordLikeness.different => Tone.success,
                  },
                  title: strings.likeness(likeness),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
