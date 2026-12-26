import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/password_tools.dart';
import 'scanner_pages.dart';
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
        main: _PasswordCheck(strings: strings),
        side: _PasswordGenerator(strings: strings),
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
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('password-input'),
            controller: _password,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            // The keyboard must not learn the password.
            enableIMEPersonalizedLearning: false,
            keyboardType: TextInputType.visiblePassword,
            inputFormatters: [LengthLimitingTextInputFormatter(128)],
            onChanged: (_) => _update(),
            decoration: InputDecoration(
              labelText: strings.passwordLabel,
              prefixIcon: const Icon(Icons.key_outlined),
              suffixIcon: _VisibilityButton(
                hidden: _hidden,
                strings: strings,
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('password-service'),
            controller: _service,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: [LengthLimitingTextInputFormatter(80)],
            onChanged: (_) => _update(passwordChanged: false),
            decoration: InputDecoration(
              labelText: strings.passwordService,
              hintText: 'Instagram',
              prefixIcon: const Icon(Icons.language_rounded),
            ),
          ),
          const SizedBox(height: 12),
          PrivacyNote(strings.passwordPrivacy),
          const SizedBox(height: GuardianSpace.md),
          SwitchReveal(
            child: review == null
                ? EmptyState(
                    key: const ValueKey('empty'),
                    icon: Icons.password_rounded,
                    title: strings.passwordReview,
                    message: strings.passwordWaiting,
                  )
                : Column(
                    key: const ValueKey('review'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ReviewView(
                        review: review,
                        leaked: switch (_leaks) {
                          _Checked(:final count) => count > 0,
                          _ => false,
                        },
                        hidden: _hidden,
                        strings: strings,
                      ),
                      const SizedBox(height: GuardianSpace.md),
                      _LeakSection(
                        leaks: _leaks,
                        strings: strings,
                        onCheck: _checkLeaks,
                      ),
                      const SizedBox(height: GuardianSpace.sm),
                      _Comparison(password: _password, strings: strings),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _clear,
                          icon: const Icon(Icons.backspace_outlined, size: 18),
                          label: Text(strings.clearPassword),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _VisibilityButton extends StatelessWidget {
  const _VisibilityButton({
    required this.hidden,
    required this.strings,
    required this.onPressed,
  });

  final bool hidden;
  final AppStrings strings;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: hidden ? strings.showPassword : strings.hidePassword,
    onPressed: onPressed,
    icon: Icon(
      hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
    ),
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
    final palette = context.palette;
    final score = leaked ? 0 : review.score;
    final strength = PasswordReview.strengthOf(score);
    final color = switch (strength) {
      PasswordStrength.veryWeak || PasswordStrength.weak => palette.danger,
      PasswordStrength.moderate => palette.warning,
      PasswordStrength.strong || PasswordStrength.veryStrong => palette.success,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AnimatedDefaultTextStyle(
                duration: Motion.of(context, Motion.normal),
                style: context.text.titleLarge!.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(strings.strength(strength)),
                ),
              ),
            ),
            Text(strings.securityScore, style: context.text.bodySmall),
            const SizedBox(width: GuardianSpace.sm),
            AnimatedCount(
              score,
              suffix: '/100',
              style: context.text.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _Scale(score: score, color: color),
        const SizedBox(height: GuardianSpace.md),
        Wrap(
          spacing: GuardianSpace.sm,
          runSpacing: GuardianSpace.sm,
          children: [
            StatusBadge(
              label: strings.characters(review.length),
              color: review.length >= 12 ? palette.success : palette.warning,
              icon: Icons.straighten_rounded,
            ),
            for (final (present, label) in [
              (review.lowercase, strings.lowercase),
              (review.uppercase, strings.uppercase),
              (review.digits, strings.digits),
              (review.symbols, strings.symbols),
            ])
              StatusBadge(
                label: label,
                color: present ? palette.success : palette.muted,
                icon: present ? Icons.check_rounded : Icons.remove_rounded,
              ),
          ],
        ),
        const SizedBox(height: GuardianSpace.md),
        Text(
          leaked
              ? strings.crackLeaked
              : strings.crackEstimate(
                  bits: review.bits,
                  fast: review.secondsToGuess(1e10),
                  slow: review.secondsToGuess(1e4),
                ),
          style: context.text.bodyMedium?.copyWith(color: palette.muted),
        ),
        const SizedBox(height: GuardianSpace.sm),
        if (review.findings.isEmpty)
          _Remark(
            icon: Icons.check_circle_outline_rounded,
            color: palette.success,
            text: strings.noIssues,
          )
        else
          for (final finding in review.findings)
            _Remark(
              icon: Icons.error_outline_rounded,
              color: palette.warning,
              text: strings.finding(finding, showFragment: !hidden),
            ),
        for (final advice in strings.passwordAdvice(strength))
          _Remark(
            icon: Icons.lightbulb_outline_rounded,
            color: palette.blue,
            text: advice,
          ),
        const SizedBox(height: GuardianSpace.sm),
        Text(
          strings.heuristicDisclosure,
          style: context.text.bodySmall?.copyWith(color: palette.muted),
        ),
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
          if (step > 0) const SizedBox(width: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: Stack(
                children: [
                  Container(
                    height: 10,
                    color: context.palette.outline.withValues(alpha: 0.6),
                  ),
                  FractionallySizedBox(
                    widthFactor: (filled - step).clamp(0, 1).toDouble(),
                    child: AnimatedContainer(
                      duration: Motion.of(context, Motion.normal),
                      height: 10,
                      color: color,
                    ),
                  ),
                ],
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
    final palette = context.palette;
    Widget notice(IconData icon, Color color, String title, String message) =>
        Reveal(
          key: ValueKey(title),
          scale: 0.96,
          child: Semantics(
            liveRegion: true,
            child: NoticePanel(
              icon: icon,
              color: color,
              title: title,
              message: message,
            ),
          ),
        );
    final result = switch (leaks) {
      _Checked(count: 0) => notice(
        Icons.verified_user_outlined,
        palette.success,
        strings.leakNotFound,
        strings.leakNotFoundText,
      ),
      _Checked(:final count) => notice(
        Icons.gpp_bad_outlined,
        palette.danger,
        strings.leakFound(count),
        strings.leakFoundText,
      ),
      _Failed() => notice(
        Icons.cloud_off_outlined,
        palette.warning,
        strings.leakUnknown,
        strings.leakUnknownText,
      ),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (result != null) ...[
          result,
          const SizedBox(height: GuardianSpace.sm),
        ],
        if (leaks is! _Checked)
          Align(
            alignment: Alignment.centerLeft,
            child: PrimaryButton(
              label: leaks is _Failed
                  ? strings.repeatCheck
                  : strings.checkLeaks,
              icon: Icons.travel_explore_rounded,
              busy: leaks is _Checking,
              onPressed: onCheck,
            ),
          ),
        const SizedBox(height: GuardianSpace.xs),
        Text(
          strings.leakPrivacy,
          style: context.text.bodySmall?.copyWith(color: palette.muted),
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
    final palette = context.palette;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 6, bottom: 12),
        title: Text(strings.comparePasswords),
        children: [
          TextField(
            key: const Key('password-other'),
            controller: _other,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            keyboardType: TextInputType.visiblePassword,
            inputFormatters: [LengthLimitingTextInputFormatter(128)],
            decoration: InputDecoration(
              labelText: strings.otherPassword,
              helperText: strings.otherPasswordHint,
              helperMaxLines: 3,
              suffixIcon: _VisibilityButton(
                hidden: _hidden,
                strings: strings,
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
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
                padding: const EdgeInsets.only(top: 10),
                child: _Remark(
                  icon: likeness == PasswordLikeness.different
                      ? Icons.check_circle_outline_rounded
                      : Icons.error_outline_rounded,
                  color: switch (likeness) {
                    PasswordLikeness.same => palette.danger,
                    PasswordLikeness.variant => palette.warning,
                    PasswordLikeness.different => palette.success,
                  },
                  text: strings.likeness(likeness),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Remark extends StatelessWidget {
  const _Remark({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: context.text.bodyMedium)),
      ],
    ),
  );
}

class _PasswordGenerator extends ConsumerStatefulWidget {
  const _PasswordGenerator({required this.strings});

  final AppStrings strings;

  @override
  ConsumerState<_PasswordGenerator> createState() => _PasswordGeneratorState();
}

class _PasswordGeneratorState extends ConsumerState<_PasswordGenerator> {
  int _length = 20;
  bool _symbols = true;
  late String _password = _create();

  String _create() =>
      PasswordGenerator.generate(length: _length, symbols: _symbols);

  void _regenerate() => setState(() => _password = _create());

  Future<void> _copy() async {
    await ref.read(passwordClipboardProvider).copy(_password);
    if (!mounted) return;
    final strings = widget.strings;
    showNotice(context, switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS => strings.passwordCopiedOnPhone,
      _ => strings.passwordCopied,
    }, icon: Icons.check_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final palette = context.palette;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(strings.generatorTitle),
          Text(
            strings.generatorText,
            style: context.text.bodyMedium?.copyWith(color: palette.muted),
          ),
          const SizedBox(height: GuardianSpace.md),
          Container(
            constraints: const BoxConstraints(minHeight: 76),
            alignment: Alignment.center,
            padding: const EdgeInsets.all(GuardianSpace.md),
            decoration: BoxDecoration(
              color: palette.background.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(GuardianRadius.small),
              border: Border.all(color: palette.outline),
            ),
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.fast),
              child: SelectableText(
                _password,
                key: ValueKey(_password),
                textAlign: TextAlign.center,
                style: context.text.titleMedium?.copyWith(
                  fontFamily: 'Consolas',
                  fontFamilyFallback: const ['monospace'],
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),
          const SizedBox(height: GuardianSpace.sm),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: _length.toDouble(),
                  min: PasswordGenerator.minimumLength.toDouble(),
                  max: PasswordGenerator.maximumLength.toDouble(),
                  divisions:
                      PasswordGenerator.maximumLength -
                      PasswordGenerator.minimumLength,
                  label: '$_length',
                  semanticFormatterCallback: (value) =>
                      strings.characters(value.round()),
                  onChanged: (value) {
                    if (value.round() == _length) return;
                    _length = value.round();
                    _regenerate();
                  },
                ),
              ),
              SizedBox(
                width: 98,
                child: Text(
                  strings.characters(_length),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.includeSymbols),
            value: _symbols,
            onChanged: (value) {
              _symbols = value;
              _regenerate();
            },
          ),
          const SizedBox(height: GuardianSpace.sm),
          Wrap(
            spacing: GuardianSpace.sm,
            runSpacing: GuardianSpace.sm,
            children: [
              PrimaryButton(
                label: strings.copy,
                icon: Icons.copy_rounded,
                onPressed: _copy,
              ),
              OutlinedButton.icon(
                onPressed: _regenerate,
                icon: const Icon(Icons.refresh_rounded, size: 19),
                label: Text(strings.generate),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
