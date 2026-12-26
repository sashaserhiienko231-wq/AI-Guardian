import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/conversation.dart';
import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import 'chat_message.dart';

class AssistantPage extends ConsumerStatefulWidget {
  const AssistantPage({super.key});

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final _focus = FocusNode(onKeyEvent: _onKey);

  /// Until the person scrolls by hand.
  bool _following = true;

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
    _following = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (Motion.reduced(context)) {
        _scroll.jumpTo(end);
        _follow();
      } else {
        _scroll.animateTo(end, duration: Motion.normal, curve: Motion.curve);
      }
    });
  }

  /// Keeps a growing answer in view, but never scrolls its first line away.
  void _follow() {
    final messages = ref.read(conversationProvider).messages;
    if (!mounted || !_following || messages.isEmpty) return;
    final message = GlobalObjectKey(
      messages.last,
    ).currentContext?.findRenderObject();
    if (message == null) return;
    final position = _scroll.position;
    final top = RenderAbstractViewport.of(
      message,
    ).getOffsetToReveal(message, 0).offset;
    final offset = min(position.maxScrollExtent, top);
    if (offset > position.pixels) _scroll.jumpTo(offset);
  }

  bool _onScroll(Notification notification) {
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _following = false;
    } else if (notification is ScrollMetricsNotification) {
      _follow();
    }
    return false;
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
      maxWidth: 900,
      fill: true,
      actions: [
        if (conversation.earlier.isNotEmpty)
          PopupMenuButton<int>(
            tooltip: strings.earlierConversations,
            icon: const Icon(AppIcons.history),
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
          AppIconButton(
            icon: AppIcons.trash2,
            tooltip: strings.clearConversation,
            onPressed: controller.clear,
          ),
          // Large text on a narrow phone leaves no room beside the title.
          if (MediaQuery.widthOf(context) <
              MediaQuery.textScalerOf(context).scale(10) * 38)
            AppIconButton(
              icon: AppIcons.plus,
              tooltip: strings.newConversation,
              onPressed: controller.startNew,
            )
          else
            SecondaryButton(
              icon: AppIcons.plus,
              label: strings.newConversation,
              onPressed: controller.startNew,
            ),
        ],
      ],
      child: LayoutBuilder(
        builder: (context, constraints) {
          // A phone on its side or large text leave no room for the note
          // beside the messages; then it is a part of the first screen.
          final roomy =
              constraints.maxHeight >=
              MediaQuery.textScalerOf(context).scale(15) * 20;
          final note = _Note(guideOnly: guideOnly, strings: strings);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: messages.isEmpty
                    ? _EmptyConversation(
                        strings: strings,
                        onPrompt: _send,
                        note: roomy ? null : note,
                      )
                    : NotificationListener<Notification>(
                        onNotification: _onScroll,
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.symmetric(
                            vertical: GuardianSpace.lg,
                          ),
                          itemCount:
                              messages.length + (conversation.waiting ? 1 : 0),
                          itemBuilder: (context, index) =>
                              index == messages.length
                              ? WaitingMessage(strings: strings)
                              : Reveal(
                                  key: GlobalObjectKey(messages[index]),
                                  child: MessageView(
                                    message: messages[index],
                                    strings: strings,
                                  ),
                                ),
                        ),
                      ),
              ),
              if (roomy) note,
              _Composer(
                input: _input,
                focus: _focus,
                waiting: conversation.waiting,
                strings: strings,
                onSend: () => _send(_input.text),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyConversation extends StatelessWidget {
  const _EmptyConversation({
    required this.strings,
    required this.onPrompt,
    this.note,
  });

  // In the order of `examplePrompts`.
  static const _icons = [
    AppIcons.fishingHook,
    AppIcons.phoneCall,
    AppIcons.keyRound,
    AppIcons.lifeBuoy,
    AppIcons.network,
    AppIcons.messageSquareText,
  ];

  final AppStrings strings;
  final ValueChanged<String> onPrompt;
  final Widget? note;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: GuardianSpace.sm),
      child: Column(
        children: [
          const IconTile(AppIcons.sparkles, size: 52),
          const SizedBox(height: GuardianSpace.lg),
          Text(
            strings.assistantEmptyTitle,
            textAlign: TextAlign.center,
            style: context.text.headlineSmall,
          ),
          const SizedBox(height: GuardianSpace.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(
              strings.assistantEmpty,
              textAlign: TextAlign.center,
              style: context.text.bodyMedium?.copyWith(
                color: context.palette.muted,
              ),
            ),
          ),
          const SizedBox(height: GuardianSpace.xl),
          CardGrid(
            minimumWidth: 280,
            maximumColumns: 2,
            gap: GuardianSpace.sm,
            children: [
              for (final (index, prompt) in strings.examplePrompts.indexed)
                Reveal(
                  order: index,
                  child: SecurityCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: GuardianSpace.lg,
                      vertical: GuardianSpace.md,
                    ),
                    onTap: () => onPrompt(prompt),
                    child: Row(
                      children: [
                        Icon(
                          _icons[index],
                          size: 18,
                          color: context.palette.accent,
                        ),
                        const SizedBox(width: GuardianSpace.md),
                        Expanded(
                          child: Text(prompt, style: context.text.bodyMedium),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          ?note,
        ],
      ),
    ),
  );
}

/// Who answers here, and what this means for the person.
class _Note extends StatelessWidget {
  const _Note({required this.guideOnly, required this.strings});

  final bool guideOnly;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final text = Row(
      children: [
        Icon(
          guideOnly ? AppIcons.bookOpen : AppIcons.info,
          size: 15,
          color: context.palette.faint,
        ),
        const SizedBox(width: GuardianSpace.sm),
        Expanded(
          child: Text(
            guideOnly ? strings.assistantLocal : strings.assistantServer,
            style: context.text.labelSmall,
          ),
        ),
      ],
    );
    final connect = TextButton(
      onPressed: () => context.go('/settings?part=gemini'),
      child: Text(strings.connectGemini),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: !guideOnly
          ? text
          : MediaQuery.sizeOf(context).width < 600
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [text, connect],
            )
          : Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: GuardianSpace.sm),
                connect,
              ],
            ),
    );
  }
}

/// The place to write: grows with the text and keeps the button inside.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.input,
    required this.focus,
    required this.waiting,
    required this.strings,
    required this.onSend,
  });

  final TextEditingController input;
  final FocusNode focus;
  final bool waiting;
  final AppStrings strings;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    const plain = InputBorder.none;
    return ListenableBuilder(
      listenable: focus,
      builder: (context, child) => AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        padding: const EdgeInsets.fromLTRB(GuardianSpace.lg, 4, 6, 6),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(GuardianRadius.large),
          border: Border.all(
            color: focus.hasFocus ? palette.accent : palette.outlineStrong,
          ),
          boxShadow: [
            BoxShadow(
              color: palette.shadow,
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: child,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              key: const Key('assistant-input'),
              controller: input,
              focusNode: focus,
              minLines: 1,
              maxLines: 6,
              style: context.text.bodyLarge,
              inputFormatters: [
                LengthLimitingTextInputFormatter(
                  ConversationController.maximumLength,
                ),
              ],
              decoration: InputDecoration(
                hintText: strings.assistantHint,
                helperText: _hasKeyboard ? strings.enterSends : null,
                helperStyle: context.text.labelSmall?.copyWith(
                  color: palette.faint,
                ),
                filled: false,
                border: plain,
                enabledBorder: plain,
                focusedBorder: plain,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          const SizedBox(width: GuardianSpace.sm),
          PressScale(
            enabled: !waiting,
            child: IconButton.filled(
              tooltip: strings.send,
              style: IconButton.styleFrom(
                backgroundColor: palette.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size.square(44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(GuardianRadius.medium),
                ),
              ),
              onPressed: waiting ? null : onSend,
              icon: waiting
                  ? const BusyIndicator()
                  : const Icon(AppIcons.arrowUp, size: 20),
            ),
          ),
        ],
      ),
    );
  }
}

bool get _hasKeyboard => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS => false,
  _ => true,
};
