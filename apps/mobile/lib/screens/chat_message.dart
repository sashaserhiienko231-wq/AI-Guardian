import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markdown/markdown.dart' as md;

import '../app/conversation.dart';
import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import 'shared_widgets.dart';

/// One message of the conversation: a question, an answer or a failure.
class MessageView extends ConsumerWidget {
  const MessageView({super.key, required this.message, required this.strings});

  final ChatMessage message;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = message.error;
    if (error != null) {
      final controller = ref.read(conversationProvider.notifier);
      return _Answer(
        icon: AppIcons.circleAlert,
        tone: Tone.warning,
        child: NotificationCard(
          icon: AppIcons.circleAlert,
          tone: Tone.warning,
          message: assistantError(error, strings),
          action: Wrap(
            spacing: GuardianSpace.sm,
            runSpacing: GuardianSpace.sm,
            children: [
              SecondaryButton(
                icon: AppIcons.rotateCcw,
                label: strings.retryMessage,
                onPressed: () => controller.send(message.text),
              ),
              SecondaryButton(
                icon: AppIcons.bookOpen,
                label: strings.answerFromGuide,
                onPressed: () => controller.send(message.text, useGuide: true),
              ),
            ],
          ),
        ),
      );
    }
    if (message.fromUser) return _Question(message: message, strings: strings);
    return _Answer(
      icon: message.generated ? AppIcons.sparkles : AppIcons.bookOpen,
      tone: message.generated ? Tone.accent : Tone.neutral,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TypedAnswer(message: message, strings: strings),
          if (message.truncated)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.sm),
              child: Text(
                strings.answerTruncated,
                style: context.text.bodySmall?.copyWith(
                  color: context.palette.warning,
                ),
              ),
            ),
          const SizedBox(height: GuardianSpace.xs),
          _About(message: message, strings: strings),
        ],
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({required this.message, required this.strings});

  final ChatMessage message;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.8),
        margin: const EdgeInsets.only(bottom: GuardianSpace.xl),
        padding: const EdgeInsets.symmetric(
          horizontal: GuardianSpace.lg,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            context.palette.primary.withValues(alpha: 0.16),
            context.palette.surface,
          ),
          border: Border.all(
            color: context.palette.primary.withValues(alpha: 0.3),
          ),
          borderRadius: const BorderRadius.all(
            Radius.circular(GuardianRadius.large),
          ).copyWith(bottomRight: const Radius.circular(4)),
        ),
        child: Semantics(
          label: strings.userIdentity,
          child: SelectableText(message.text, style: context.text.bodyLarge),
        ),
      ),
    ),
  );
}

/// The left side of the conversation: a sign of who answers and the content.
class _Answer extends StatelessWidget {
  const _Answer({required this.icon, required this.tone, required this.child});

  final IconData icon;
  final Tone tone;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // On a phone the text needs the whole width.
      final narrow = constraints.maxWidth < 520;
      return Padding(
        padding: const EdgeInsets.only(bottom: GuardianSpace.xl),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!narrow) ...[
              IconTile(icon, tone: tone, size: 32),
              const SizedBox(width: GuardianSpace.lg),
            ],
            Expanded(child: child),
          ],
        ),
      );
    },
  );
}

/// The source of an answer, the time it took and a copy button.
class _About extends StatelessWidget {
  const _About({required this.message, required this.strings});

  final ChatMessage message;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          strings.answerSource(message.provider, message.generated),
          style: context.text.labelSmall,
        ),
      ),
      if (message.elapsed case final elapsed?) ...[
        const SizedBox(width: GuardianSpace.md),
        Tooltip(
          message: strings.geminiTime,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.timer, size: 13, color: context.palette.faint),
              const SizedBox(width: 4),
              Text(
                strings.milliseconds(elapsed.inMilliseconds),
                style: context.text.labelSmall?.digits,
              ),
            ],
          ),
        ),
      ],
      const SizedBox(width: GuardianSpace.xs),
      AppIconButton(
        icon: AppIcons.copy,
        tooltip: strings.copy,
        onPressed: () => copyText(context, message.text, strings.copied),
      ),
    ],
  );
}

/// Shown while an answer is being written.
class WaitingMessage extends StatelessWidget {
  const WaitingMessage({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) => _Answer(
    icon: AppIcons.sparkles,
    tone: Tone.accent,
    child: Semantics(
      liveRegion: true,
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            const _Dots(),
            const SizedBox(width: GuardianSpace.md),
            Expanded(
              child: Text(
                strings.assistantThinking,
                style: context.text.bodyMedium?.copyWith(
                  color: context.palette.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Dots extends StatefulWidget {
  const _Dots();

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Row(
        children: [
          for (var dot = 0; dot < 3; dot++)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.palette.accent.withValues(
                    alpha: _strength(_controller.value - dot * 0.18),
                  ),
                ),
                child: const SizedBox.square(dimension: 6),
              ),
            ),
        ],
      ),
    ),
  );

  /// Rises and falls once in every turn; never disappears completely.
  static double _strength(double turn) {
    final phase = (turn % 1) * 2;
    return 0.3 + 0.7 * (phase < 1 ? phase : 2 - phase);
  }
}

/// Answers that have been typed out once and are now shown at once.
final _typed = Expando<bool>();

/// Types a new answer out, a few words at a time.
class _TypedAnswer extends StatefulWidget {
  const _TypedAnswer({required this.message, required this.strings});

  final ChatMessage message;
  final AppStrings strings;

  @override
  State<_TypedAnswer> createState() => _TypedAnswerState();
}

class _TypedAnswerState extends State<_TypedAnswer>
    with SingleTickerProviderStateMixin {
  // Formatting the text again on every frame would be slow for long answers.
  static const _steps = 40;

  late final _words = RegExp(
    r'\S+\s*',
  ).allMatches(widget.message.text).map((match) => match.end).toList();
  late final _controller = AnimationController(
    vsync: this,
    duration: Duration(
      milliseconds: (_words.length * 28).clamp(200, 2200).toInt(),
    ),
  );
  late final _step = _controller.drive(StepTween(begin: 0, end: _steps));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (_typed[widget.message] ?? Motion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
    _typed[widget.message] = true;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _OnChange(
    listenable: _step,
    builder: (context, step) {
      final done = step >= _steps || _words.isEmpty;
      final end = done
          ? widget.message.text.length
          : _words[(step / _steps * (_words.length - 1)).floor()];
      return Semantics(
        container: true,
        // Otherwise a screen reader reads the numbers of a list all at once.
        explicitChildNodes: true,
        // Links in generated text are shown but never opened.
        child: MarkdownBody(
          key: ValueKey(done),
          data: widget.message.text.substring(0, end),
          selectable: done,
          imageBuilder: (_, _, _) => const SizedBox.shrink(),
          builders: {'pre': _CodeBlock(widget.strings)},
          styleSheet: _sheet(context),
        ),
      );
    },
  );

  static MarkdownStyleSheet _sheet(BuildContext context) {
    final palette = context.palette;
    final body = context.text.bodyLarge;
    return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: body,
      h1: context.text.titleLarge,
      h2: context.text.titleLarge,
      h3: context.text.titleMedium,
      h4: context.text.titleSmall,
      listBullet: body?.copyWith(color: palette.accent),
      blockSpacing: 10,
      code: context.text.bodyMedium?.mono.copyWith(
        fontSize: 13,
        color: palette.accent,
        backgroundColor: palette.raised,
      ),
      codeblockPadding: EdgeInsets.zero,
      codeblockDecoration: const BoxDecoration(),
      blockquotePadding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      blockquoteDecoration: BoxDecoration(
        border: Border(left: BorderSide(color: palette.accent, width: 2)),
      ),
      tableHead: context.text.titleSmall,
      tableBody: context.text.bodyMedium,
      tableBorder: TableBorder.all(color: palette.outline),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 7,
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.outline)),
      ),
    );
  }
}

/// Builds again only when the value differs, not on every frame.
class _OnChange extends StatefulWidget {
  const _OnChange({required this.listenable, required this.builder});

  final Animation<int> listenable;
  final Widget Function(BuildContext context, int value) builder;

  @override
  State<_OnChange> createState() => _OnChangeState();
}

class _OnChangeState extends State<_OnChange> {
  late int _value = widget.listenable.value;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_update);
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (widget.listenable.value != _value) {
      setState(() => _value = widget.listenable.value);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

/// Code scrolls sideways instead of breaking, and is copied as a whole.
class _CodeBlock extends MarkdownElementBuilder {
  _CodeBlock(this.strings);

  final AppStrings strings;

  @override
  bool isBlockElement() => true;

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final code = element.textContent.trimRight();
    final palette = context.palette;
    final language = switch (element.children?.firstOrNull) {
      final md.Element child => child.attributes['class']?.replaceFirst(
        'language-',
        '',
      ),
      _ => null,
    };
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(GuardianRadius.medium),
        border: Border.all(color: palette.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    language ?? strings.code,
                    style: context.text.labelSmall,
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.copy,
                  tooltip: strings.copyCode,
                  onPressed: () => copyText(context, code, strings.copied),
                ),
              ],
            ),
          ),
          const Divider(),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(14),
            child: Text(
              code,
              style: context.text.bodyMedium?.mono.copyWith(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
