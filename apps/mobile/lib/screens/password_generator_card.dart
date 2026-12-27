import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/password_tools.dart';

/// Shows or hides a password.
class VisibilityButton extends StatelessWidget {
  const VisibilityButton({
    super.key,
    required this.hidden,
    required this.strings,
    required this.onPressed,
  });

  final bool hidden;
  final AppStrings strings;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AppIconButton(
    tooltip: hidden ? strings.showPassword : strings.hidePassword,
    onPressed: onPressed,
    icon: hidden ? AppIcons.eye : AppIcons.eyeOff,
  );
}

/// Makes a random password. It stays hidden until the person asks for it:
/// copying does not need it on the screen.
class PasswordGeneratorCard extends ConsumerStatefulWidget {
  const PasswordGeneratorCard({super.key, required this.strings});

  final AppStrings strings;

  @override
  ConsumerState<PasswordGeneratorCard> createState() =>
      _PasswordGeneratorCardState();
}

class _PasswordGeneratorCardState extends ConsumerState<PasswordGeneratorCard> {
  int _length = 20;
  bool _symbols = true;
  bool _hidden = true;
  late String _password = _create();

  String _create() =>
      PasswordGenerator.generate(length: _length, symbols: _symbols);

  void _regenerate() => setState(() => _password = _create());

  Future<void> _copy() async {
    await ref.read(passwordClipboardProvider).copy(_password);
    if (!mounted) return;
    final strings = widget.strings;
    showNotice(
      context,
      kIsWeb
          ? strings.passwordCopiedInBrowser
          : defaultTargetPlatform == TargetPlatform.android
          ? strings.passwordCopiedOnPhone
          : strings.passwordCopied,
      icon: AppIcons.check,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final style = context.text.titleMedium?.mono.copyWith(
      fontWeight: FontWeight.w500,
      letterSpacing: 0.4,
    );
    return SecurityCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            strings.generatorTitle,
            icon: AppIcons.wandSparkles,
            subtitle: strings.generatorText,
          ),
          const SizedBox(height: GuardianSpace.lg),
          InsetPanel(
            padding: const EdgeInsets.fromLTRB(
              GuardianSpace.lg,
              GuardianSpace.sm,
              GuardianSpace.sm,
              GuardianSpace.sm,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: Motion.of(context, Motion.fast),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: _hidden
                          ? Text(
                              '•' * _length,
                              key: ValueKey(_password),
                              semanticsLabel: strings.passwordHidden,
                              style: style,
                            )
                          : SelectableText(
                              _password,
                              key: ValueKey(_password),
                              style: style,
                            ),
                    ),
                  ),
                  VisibilityButton(
                    hidden: _hidden,
                    strings: strings,
                    onPressed: () => setState(() => _hidden = !_hidden),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: GuardianSpace.lg),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.passwordLength,
                  style: context.text.titleSmall,
                ),
              ),
              Text(
                strings.characters(_length),
                style: context.text.labelLarge?.digits,
              ),
            ],
          ),
          Slider(
            value: _length.toDouble(),
            min: PasswordGenerator.minimumLength.toDouble(),
            max: PasswordGenerator.maximumLength.toDouble(),
            divisions:
                PasswordGenerator.maximumLength -
                PasswordGenerator.minimumLength,
            semanticFormatterCallback: (value) =>
                strings.characters(value.round()),
            onChanged: (value) {
              if (value.round() == _length) return;
              _length = value.round();
              _regenerate();
            },
          ),
          AppSwitchRow(
            title: strings.includeSymbols,
            subtitle: PasswordGenerator.symbols,
            value: _symbols,
            onChanged: (value) {
              _symbols = value;
              _regenerate();
            },
          ),
          const SizedBox(height: GuardianSpace.md),
          Wrap(
            spacing: GuardianSpace.sm,
            runSpacing: GuardianSpace.sm,
            children: [
              PrimaryButton(
                label: strings.copy,
                icon: AppIcons.copy,
                onPressed: _copy,
              ),
              SecondaryButton(
                onPressed: _regenerate,
                icon: AppIcons.refreshCw,
                label: strings.generate,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
