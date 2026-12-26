import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import 'gemini_card.dart';
import 'server_card.dart';
import 'settings_sections.dart';

/// The sections in the order of the page. A name is also what an address such
/// as `/settings?part=server` opens.
enum SettingsPart {
  appearance(AppIcons.palette),
  language(AppIcons.languages),
  server(AppIcons.server),
  gemini(AppIcons.sparkles),
  gmail(AppIcons.mail),
  privacy(AppIcons.lock),
  notifications(AppIcons.bell),
  storage(AppIcons.hardDrive),
  about(AppIcons.info);

  const SettingsPart(this.icon);

  final IconData icon;

  String title(AppStrings strings) => switch (this) {
    appearance => strings.appearance,
    language => strings.language,
    server => strings.server,
    gemini => strings.geminiTitle,
    gmail => 'Gmail',
    notifications => strings.notifications,
    storage => strings.localStorage,
    privacy => strings.privacy,
    about => strings.aboutTitle,
  };
}

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.part});

  /// The section to show first.
  final SettingsPart? part;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _scroll = ScrollController();
  // Keeps typed text when the window becomes narrow or wide.
  final _content = GlobalKey();
  final _sections = {for (final part in SettingsPart.values) part: GlobalKey()};
  SettingsPart _current = SettingsPart.appearance;
  bool _jumping = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_follow);
    _showRequested();
  }

  @override
  void didUpdateWidget(SettingsPage old) {
    super.didUpdateWidget(old);
    if (widget.part != old.part) _showRequested();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showRequested() {
    final part = widget.part;
    if (part == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _show(part);
    });
  }

  Future<void> _show(SettingsPart part) async {
    final section = _sections[part]!.currentContext;
    if (section == null) return;
    setState(() => _current = part);
    _jumping = true;
    await Scrollable.ensureVisible(
      section,
      duration: Motion.of(context, Motion.slow),
      curve: Motion.curve,
    );
    _jumping = false;
  }

  /// Marks the section that is read now.
  void _follow() {
    if (_jumping || !_scroll.hasClients) return;
    final position = _scroll.position;
    var current = SettingsPart.values.first;
    for (final MapEntry(key: part, value: key) in _sections.entries) {
      final section = key.currentContext?.findRenderObject();
      if (section == null) continue;
      final top = RenderAbstractViewport.of(
        section,
      ).getOffsetToReveal(section, 0).offset;
      if (top <= position.pixels + 80) current = part;
    }
    if (position.pixels >= position.maxScrollExtent) {
      current = SettingsPart.values.last;
    }
    if (current != _current) setState(() => _current = current);
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    Widget sections({required bool wide}) => Column(
      key: _content,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final part in SettingsPart.values)
          Padding(
            key: _sections[part],
            // Above the card, so that a chosen section keeps its distance.
            padding: EdgeInsets.only(
              top: wide ? GuardianSpace.lg : 0,
              bottom: wide ? 0 : GuardianSpace.lg,
            ),
            child: switch (part) {
              SettingsPart.appearance => AppearanceSection(strings: strings),
              SettingsPart.language => LanguageSection(strings: strings),
              SettingsPart.server => ServerCard(strings: strings),
              SettingsPart.gemini => GeminiCard(strings: strings),
              SettingsPart.gmail => GmailSection(strings: strings),
              SettingsPart.notifications => NotificationsSection(
                strings: strings,
              ),
              SettingsPart.storage => StorageSection(strings: strings),
              SettingsPart.privacy => PrivacySection(strings: strings),
              SettingsPart.about => AboutSection(strings: strings),
            },
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        return PageScaffold(
          title: strings.settings,
          subtitle: strings.settingsSubtitle,
          maxWidth: 1040,
          fill: wide,
          toTheEdge: true,
          controller: _scroll,
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 220,
                      child: _Contents(
                        current: _current,
                        strings: strings,
                        onOpen: _show,
                      ),
                    ),
                    const SizedBox(width: GuardianSpace.xxl),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _scroll,
                        padding: const EdgeInsets.only(
                          bottom: GuardianSpace.xxl,
                        ),
                        child: sections(wide: true),
                      ),
                    ),
                  ],
                )
              : sections(wide: false),
        );
      },
    );
  }
}

/// The list of sections beside them.
class _Contents extends StatelessWidget {
  const _Contents({
    required this.current,
    required this.strings,
    required this.onOpen,
  });

  final SettingsPart current;
  final AppStrings strings;
  final ValueChanged<SettingsPart> onOpen;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(vertical: GuardianSpace.lg),
    child: Column(
      children: [
        for (final part in SettingsPart.values)
          NavigationItem(
            icon: part.icon,
            label: part.title(strings),
            selected: part == current,
            wide: true,
            onTap: () => onOpen(part),
          ),
      ],
    ),
  );
}
