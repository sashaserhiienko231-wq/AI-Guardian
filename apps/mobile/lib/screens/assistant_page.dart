import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:markdown/markdown.dart' as md;

import '../app/conversation.dart';
import '../app/design_system.dart';
import '../app/emblem.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import 'shared_widgets.dart';

class AssistantPage extends ConsumerStatefulWidget {
  const AssistantPage({super.key});

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

/// Answers that have been typed out once and are now shown at once.
final _typed = Expando<bool>();

class _AssistantPageState extends ConsumerState<AssistantPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final _focus = FocusNode(onKeyEvent: _onKey);

  @override
  void initState() {
    super.initState();
    _showLatest();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Enter sends, Shift + Enter starts a new line.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.enter ||
        HardwareKeyboard.instance.isShiftPressed ||
        _input.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    _send(_input.text);
    return KeyEventResult.handled;
  }

  void _send(String text) {
    if (text.trim().isEmpty || ref.read(conversationProvider).waiting) return;
    _input.clear();
    ref.read(conversationProvider.notifier).send(text);
  }

  void _showLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (Motion.reduced(context)) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(end, duration: Motion.normal, curve: Motion.curve);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final configured = ref.watch(serverProvider).isConfigured;
    // The server may be connected and still have no AI behind it.
    final guideOnly =
        !configured ||
        ref.watch(serverStatusProvider).value?.assistant == 'local';
    final controller = ref.read(conversationProvider.notifier);
    final conversation = ref.watch(conversationProvider);
    ref.listen(conversationProvider, (_, _) => _showLatest());
    final messages = conversation.messages;

    return PageScaffold(
      title: strings.assistant,
      subtitle: strings.assistantSubtitle,
      maxWidth: 920,
      fill: true,
      actions: [
        if (conversation.earlier.isNotEmpty)
          PopupMenuButton<int>(
            tooltip: strings.earlierConversations,
            icon: const Icon(Icons.history_rounded),
            onSelected: controller.reopen,
            itemBuilder: (context) => [
              for (final (index, earlier) in conversation.earlier.indexed)
                PopupMenuItem(
                  value: index,
                  child: Text(
                    earlier.first.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        if (messages.isNotEmpty) ...[
          IconButton(
            tooltip: strings.clearConversation,
            onPressed: controller.clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
          TextButton.icon(
            onPressed: controller.startNew,
            icon: const Icon(Icons.add_comment_outlined, size: 19),
            label: Text(strings.newConversation),
          ),
        ],
      ],
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: messages.isEmpty
                  ? _EmptyConversation(strings: strings, onPrompt: _send)
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.only(bottom: GuardianSpace.md),
                      itemCount:
                          messages.length + (conversation.waiting ? 1 : 0),
                      itemBuilder: (context, index) => index == messages.length
                          ? _Waiting(strings: strings)
                          : Reveal(
                              key: ObjectKey(messages[index]),
                              child: _Bubble(
                                message: messages[index],
                                strings: strings,
                              ),
                            ),
                    ),
            ),
            if (constraints.maxHeight >= 320)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      guideOnly
                          ? strings.assistantLocal
                          : strings.assistantServer,
                      style: context.text.bodySmall?.copyWith(
                        color: context.palette.muted,
                      ),
                    ),
                    if (guideOnly)
                      TextButton(
                        onPressed: () => context.go('/settings'),
                        child: Text(strings.connectGemini),
                      ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('assistant-input'),
                    controller: _input,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 5,
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(
                        ConversationController.maximumLength,
                      ),
                    ],
                    decoration: InputDecoration(
                      hintText: strings.assistantHint,
                    ),
                  ),
                ),
                const SizedBox(width: GuardianSpace.sm),
                PressScale(
                  child: IconButton.filled(
                    tooltip: strings.send,
                    style: IconButton.styleFrom(
                      backgroundColor: context.palette.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(54, 54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          GuardianRadius.small,
                        ),
                      ),
                    ),
                    onPressed: conversation.waiting
                        ? null
                        : () => _send(_input.text),
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyConversation extends StatelessWidget {
  const _EmptyConversation({required this.strings, required this.onPrompt});

  final AppStrings strings;
  final ValueChanged<String> onPrompt;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: Column(
        children: [
          const ShieldEmblem(state: ShieldState.idle, size: 110),
          const SizedBox(height: GuardianSpace.sm),
          Text(
            strings.assistantEmptyTitle,
            textAlign: TextAlign.center,
            style: context.text.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: GuardianSpace.xs),
          Text(
            strings.assistantEmpty,
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(
              color: context.palette.muted,
            ),
          ),
          const SizedBox(height: GuardianSpace.lg),
          CardGrid(
            minimumWidth: 300,
            maximumColumns: 2,
            children: [
              for (final prompt in strings.examplePrompts)
                InteractiveSurfaceCard(
                  onTap: () => onPrompt(prompt),
                  child: Row(
                    children: [
                      Expanded(child: Text(prompt)),
                      const SizedBox(width: GuardianSpace.sm),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: context.palette.blue,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Row(
      children: [
        const ShieldEmblem(state: ShieldState.scanning, size: 52),
        const SizedBox(width: GuardianSpace.sm),
        Expanded(child: Text(strings.assistantThinking)),
      ],
    ),
  );
}

class _Bubble extends ConsumerWidget {
  const _Bubble({required this.message, required this.strings});

  final ChatMessage message;
  final AppStrings strings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final error = message.error;
    if (error != null) {
      final controller = ref.read(conversationProvider.notifier);
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: NoticePanel(
          icon: Icons.error_outline_rounded,
          color: palette.warning,
          message: assistantError(error, strings),
          action: Wrap(
            children: [
              TextButton(
                onPressed: () => controller.send(message.text),
                child: Text(strings.retryMessage),
              ),
              TextButton(
                onPressed: () => controller.send(message.text, useGuide: true),
                child: Text(strings.answerFromGuide),
              ),
            ],
          ),
        ),
      );
    }
    final fromUser = message.fromUser;
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: constraints.maxWidth * (fromUser ? 0.82 : 0.94),
          ),
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: fromUser
                ? palette.primary.withValues(alpha: 0.22)
                : palette.surface,
            borderRadius: BorderRadius.circular(GuardianRadius.medium),
            border: Border.all(
              color: fromUser
                  ? palette.primary.withValues(alpha: 0.4)
                  : palette.outline,
            ),
          ),
          child: fromUser
              ? Semantics(
                  label: strings.userIdentity,
                  child: SelectableText(message.text),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _TypedAnswer(message: message, strings: strings),
                    if (message.truncated)
                      Padding(
                        padding: const EdgeInsets.only(top: GuardianSpace.sm),
                        child: Text(
                          strings.answerTruncated,
                          style: context.text.bodySmall?.copyWith(
                            color: palette.warning,
                          ),
                        ),
                      ),
                    const SizedBox(height: GuardianSpace.sm),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.answerSource(
                              message.provider,
                              message.generated,
                            ),
                            style: context.text.labelSmall?.copyWith(
                              color: palette.muted,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: strings.copy,
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              copyText(context, message.text, strings.copied),
                          icon: const Icon(Icons.copy_rounded, size: 17),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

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
  Widget build(BuildContext context) {
    final code = context.text.bodyMedium?.copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Consolas', 'Courier New'],
      fontSize: 13,
      color: context.palette.cyan,
      backgroundColor: Colors.transparent,
    );
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: context.text.bodyMedium,
      code: code,
      codeblockPadding: EdgeInsets.zero,
      codeblockDecoration: const BoxDecoration(),
    );
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final step = (_controller.value * _steps).floor() / _steps;
        final end = step >= 1 || _words.isEmpty
            ? widget.message.text.length
            : _words[(step * (_words.length - 1)).floor()];
        // Links in generated text are shown but never opened.
        return MarkdownBody(
          key: ValueKey(step >= 1),
          data: widget.message.text.substring(0, end),
          selectable: step >= 1,
          imageBuilder: (_, _, _) => const SizedBox.shrink(),
          builders: {'pre': _CodeBlock(widget.strings, code)},
          styleSheet: sheet,
        );
      },
    );
  }
}

class _CodeBlock extends MarkdownElementBuilder {
  _CodeBlock(this.strings, this.style);

  final AppStrings strings;
  final TextStyle? style;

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
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(GuardianRadius.small),
        border: Border.all(color: palette.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(12),
              child: Text(code, style: style),
            ),
          ),
          IconButton(
            tooltip: strings.copyCode,
            visualDensity: VisualDensity.compact,
            onPressed: () => copyText(context, code, strings.copied),
            icon: const Icon(Icons.copy_rounded, size: 16),
          ),
        ],
      ),
    );
  }
}
