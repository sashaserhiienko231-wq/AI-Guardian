import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_shell.dart';
import 'destinations.dart';
import 'providers.dart';

/// The menu at the top of the screen of a Mac. The one in MainMenu.xib is made for
/// text fields of the system: nothing in its Edit menu reaches a field of Flutter.
/// What only the system can do is still taken from there, with its translation.
class MacMenu extends ConsumerWidget {
  const MacMenu({super.key, required this.open, required this.child});

  /// Shows the page with this address.
  final ValueChanged<String> open;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return child;
    final strings = ref.watch(stringsProvider);
    const cause = SelectionChangedCause.keyboard;
    return PlatformMenuBar(
      menus: [
        PlatformMenu(
          label: strings.appName,
          menus: [
            _system([PlatformProvidedMenuItemType.about]),
            PlatformMenuItemGroup(
              members: [
                PlatformMenuItem(
                  label: '${strings.settings}…',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.comma,
                    meta: true,
                  ),
                  onSelected: () => open('/settings'),
                ),
              ],
            ),
            _system([PlatformProvidedMenuItemType.servicesSubmenu]),
            _system([
              PlatformProvidedMenuItemType.hide,
              PlatformProvidedMenuItemType.hideOtherApplications,
              PlatformProvidedMenuItemType.showAllApplications,
            ]),
            _system([PlatformProvidedMenuItemType.quit]),
          ],
        ),
        PlatformMenu(
          label: strings.editMenu,
          menus: [
            PlatformMenuItemGroup(
              members: [
                _edit(
                  strings.undo,
                  LogicalKeyboardKey.keyZ,
                  const UndoTextIntent(cause),
                ),
                _edit(
                  strings.redo,
                  LogicalKeyboardKey.keyZ,
                  const RedoTextIntent(cause),
                  shift: true,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: [
                _edit(
                  strings.cut,
                  LogicalKeyboardKey.keyX,
                  const CopySelectionTextIntent.cut(cause),
                ),
                _edit(
                  strings.copy,
                  LogicalKeyboardKey.keyC,
                  CopySelectionTextIntent.copy,
                ),
                _edit(
                  strings.paste,
                  LogicalKeyboardKey.keyV,
                  const PasteTextIntent(cause),
                ),
                _edit(
                  strings.selectAll,
                  LogicalKeyboardKey.keyA,
                  const SelectAllTextIntent(cause),
                ),
              ],
            ),
          ],
        ),
        PlatformMenu(
          label: strings.viewMenu,
          menus: [
            PlatformMenuItemGroup(
              members: [
                for (final (index, page) in destinations.indexed)
                  PlatformMenuItem(
                    label: page.label(strings),
                    shortcut: AppShell.shortcut(index),
                    onSelected: () => open(page.path),
                  ),
              ],
            ),
            _system([PlatformProvidedMenuItemType.toggleFullScreen]),
          ],
        ),
        PlatformMenu(
          label: strings.windowMenu,
          menus: [
            _system([
              PlatformProvidedMenuItemType.minimizeWindow,
              PlatformProvidedMenuItemType.zoomWindow,
            ]),
            _system([PlatformProvidedMenuItemType.arrangeWindowsInFront]),
          ],
        ),
      ],
      child: child,
    );
  }

  static PlatformMenuItemGroup _system(
    List<PlatformProvidedMenuItemType> types,
  ) => PlatformMenuItemGroup(
    members: [for (final type in types) PlatformProvidedMenuItem(type: type)],
  );

  static PlatformMenuItem _edit(
    String label,
    LogicalKeyboardKey key,
    Intent intent, {
    bool shift = false,
  }) => PlatformMenuItem(
    label: label,
    shortcut: SingleActivator(key, meta: true, shift: shift),
    onSelectedIntent: intent,
  );
}
