import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'icons.dart';
import 'motion.dart';
import 'theme.dart';
import 'tokens.dart';

/// Text that a person can select and copy. After [maxLines] it scrolls.
class CopyableText extends StatelessWidget {
  const CopyableText(this.text, {super.key, this.style, this.maxLines});

  final String text;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final field = SelectableText(
      text,
      style: style,
      minLines: maxLines == null ? null : 1,
      maxLines: maxLines,
    );
    // Flutter hands it to a browser as an empty field, so a screen reader would
    // not say what was checked.
    return kIsWeb
        ? Semantics(label: text, excludeSemantics: true, child: field)
        : field;
  }
}

/// The main action of a screen, with a built-in busy state.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.busy = false,
    this.large = false,
    this.iconAtEnd = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;

  /// For an arrow that leads to the next step.
  final bool iconAtEnd;

  /// As high as a large [AppTextField].
  final bool large;

  @override
  Widget build(BuildContext context) => PressScale(
    enabled: onPressed != null && !busy,
    child: FilledButton.icon(
      style: large
          ? FilledButton.styleFrom(
              minimumSize: Size(0, GuardianTheme.largeControlHeight),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
            )
          : null,
      onPressed: busy ? null : onPressed,
      iconAlignment: iconAtEnd ? IconAlignment.end : IconAlignment.start,
      icon: busy ? const BusyIndicator() : _icon(icon),
      label: Text(label),
    ),
  );
}

/// Every other action that deserves a visible edge.
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.busy = false,
    this.tone,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;

  /// Colours the text of an action with consequences, such as deleting.
  final Tone? tone;

  @override
  Widget build(BuildContext context) => PressScale(
    enabled: onPressed != null && !busy,
    child: OutlinedButton.icon(
      onPressed: busy ? null : onPressed,
      style: switch (tone) {
        final tone? => OutlinedButton.styleFrom(
          foregroundColor: tone.of(context),
          iconColor: tone.of(context),
        ),
        _ => null,
      },
      icon: busy ? const BusyIndicator() : _icon(icon),
      label: Text(label),
    ),
  );
}

Widget? _icon(IconData? icon) => icon == null ? null : Icon(icon);

/// A square button without a text; its name is shown as a tooltip.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.tone,
    this.selected,
    this.quiet = false,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Tone? tone;
  final bool? selected;

  /// For a button that repeats in every row of a list.
  final bool quiet;
  final bool busy;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    isSelected: selected,
    onPressed: busy ? null : onPressed,
    color: onPressed == null || busy
        ? null
        : tone?.of(context) ?? (quiet ? context.palette.faint : null),
    icon: busy ? const BusyIndicator() : Icon(icon),
  );
}

class BusyIndicator extends StatelessWidget {
  const BusyIndicator({super.key, this.size = 16});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(
      strokeWidth: 2,
      strokeCap: StrokeCap.round,
      color: IconTheme.of(context).color,
    ),
  );
}

/// A field with its name above it, so that the name stays visible.
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.fieldKey,
    required this.controller,
    this.label,
    this.hint,
    this.helper,
    this.error,
    this.icon,
    this.trailing,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.obscure = false,
    this.secret = false,
    this.enabled = true,
    this.mono = false,
    this.large = false,
    this.autocorrect = false,
    this.inputFormatters,
  });

  /// Belongs to the inner field, which is what a test types into.
  final Key? fieldKey;
  final TextEditingController controller;
  final String? label;
  final String? hint;
  final String? helper;
  final String? error;
  final IconData? icon;
  final Widget? trailing;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscure;

  /// The keyboard must not learn what is typed here, also while it is visible.
  final bool secret;
  final bool enabled;

  /// For addresses, passwords and keys.
  final bool mono;

  /// The one field a page is about.
  final bool large;
  final bool autocorrect;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    final style = large ? context.text.bodyLarge! : context.text.bodyMedium!;
    final field = TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      minLines: minLines,
      maxLines: maxLines,
      maxLength: maxLength,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      obscureText: obscure,
      enabled: enabled,
      autocorrect: autocorrect,
      enableSuggestions: autocorrect,
      enableIMEPersonalizedLearning: !secret,
      inputFormatters: inputFormatters,
      style: mono ? style.mono : style,
      buildCounter:
          (_, {required currentLength, required isFocused, maxLength}) => null,
      decoration: InputDecoration(
        hintText: hint,
        helperText: helper,
        errorText: error,
        prefixIcon: icon == null ? null : Icon(icon, size: 18),
        suffixIcon: trailing,
        contentPadding: large
            ? EdgeInsets.symmetric(
                horizontal: 14,
                vertical: (GuardianTheme.largeControlHeight - 25) / 2,
              )
            : null,
      ),
    );
    final name = label;
    if (name == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              name,
              style: context.text.labelMedium?.copyWith(
                color: context.palette.text,
              ),
            ),
          ),
        ),
        // The name is read together with the field, not on its own.
        Semantics(label: name, child: field),
      ],
    );
  }
}

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.clearLabel,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final String clearLabel;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) => AppTextField(
      controller: controller,
      hint: hint,
      icon: AppIcons.search,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      trailing: value.text.isEmpty
          ? null
          : AppIconButton(
              icon: AppIcons.x,
              tooltip: clearLabel,
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            ),
    ),
  );
}

/// A choice from a short list, as high as the buttons beside it.
class AppDropdown<T> extends StatelessWidget {
  const AppDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.label,
    this.expanded = false,
  });

  final T value;
  final Map<T, String> items;
  final ValueChanged<T>? onChanged;

  /// Read by a screen reader and shown as a tooltip.
  final String? label;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = context.text.labelLarge!.copyWith(
      fontWeight: FontWeight.w500,
      color: onChanged == null ? palette.faint : palette.text,
    );
    final field = Container(
      height: GuardianTheme.controlHeight,
      padding: const EdgeInsets.only(left: GuardianSpace.md, right: 8),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(GuardianRadius.medium),
        border: Border.all(color: palette.outlineStrong),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          // A text without enough room ends with dots.
          isExpanded: true,
          isDense: true,
          borderRadius: BorderRadius.circular(GuardianRadius.medium),
          dropdownColor: palette.overlay,
          focusColor: palette.accent.withValues(alpha: 0.16),
          padding: EdgeInsets.zero,
          icon: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Icon(AppIcons.chevronDown, size: 16, color: palette.muted),
          ),
          style: style,
          onChanged: onChanged == null
              ? null
              : (value) {
                  if (value != null) onChanged!(value);
                },
          items: [
            for (final MapEntry(:key, value: text) in items.entries)
              DropdownMenuItem(
                value: key,
                child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
      ),
    );
    final sized = expanded ? field : IntrinsicWidth(child: field);
    return label == null
        ? sized
        : Tooltip(message: label, excludeFromSemantics: true, child: sized);
  }
}

/// A few choices next to each other; exactly one of them is on.
class AppSegments<T> extends StatelessWidget {
  const AppSegments({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.expanded = false,
  });

  final T value;
  final Map<T, (String, IconData?)> items;
  final ValueChanged<T> onChanged;

  /// Shares the whole width between the choices.
  final bool expanded;

  @override
  Widget build(BuildContext context) => expanded
      ? LayoutBuilder(
          builder: (context, constraints) => _control(
            context,
            // Large text on a narrow phone needs the room of the icons.
            icons:
                constraints.maxWidth / items.length >=
                MediaQuery.textScalerOf(context).scale(13) * 11,
          ),
        )
      : FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: _control(context),
        );

  Widget _control(BuildContext context, {bool icons = true}) {
    final palette = context.palette;
    // Without the border the choices are as high as every other control.
    final height = GuardianTheme.controlHeight + (GuardianTheme.touch ? 2 : 0);
    Widget choice(T key, String label, IconData? icon) {
      final selected = key == value;
      final color = selected ? palette.text : palette.muted;
      final radius = BorderRadius.circular(GuardianRadius.small);
      return Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        label: label,
        excludeSemantics: true,
        onTap: () => onChanged(key),
        child: GestureDetector(
          // The gap around the choice reacts too: a finger needs the size.
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(key),
          child: Container(
            constraints: BoxConstraints(minWidth: GuardianTheme.controlHeight),
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radius,
                onTap: () => onChanged(key),
                child: AnimatedContainer(
                  duration: Motion.of(context, Motion.fast),
                  height: height - 8,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: selected
                        ? palette.surface
                        : palette.surface.withAlpha(0),
                    borderRadius: radius,
                    border: Border.all(
                      color: selected
                          ? palette.outlineStrong
                          : palette.outlineStrong.withAlpha(0),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        if (icon != null && icons) ...[
                          Icon(
                            icon,
                            size: 16,
                            color: selected ? palette.accent : palette.muted,
                          ),
                          const SizedBox(width: 7),
                        ],
                        Text(
                          label,
                          style: context.text.labelLarge?.copyWith(
                            fontSize: 13,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: palette.raised,
        borderRadius: BorderRadius.circular(GuardianRadius.medium),
        border: Border.all(color: palette.outline),
      ),
      child: Row(
        children: [
          for (final MapEntry(:key, value: (label, icon)) in items.entries)
            if (expanded)
              Expanded(child: choice(key, label, icon))
            else
              choice(key, label, icon),
        ],
      ),
    );
  }
}

/// A line with a switch; the whole line can be pressed.
class AppSwitchRow extends StatelessWidget {
  const AppSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      leading: icon == null ? null : Icon(icon, size: 18),
      title: Text(title, style: context.text.titleSmall),
      subtitle: subtitle == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(subtitle!, style: context.text.bodySmall),
            ),
      // The switch of Flutter has one size, too large beside these texts. The
      // whole row is the target, and the row has the focus.
      trailing: SizedBox(
        width: 42,
        child: FittedBox(
          child: ExcludeFocus(
            child: Switch(value: value, onChanged: onChanged),
          ),
        ),
      ),
    ),
  );
}
