import 'package:flutter/widgets.dart';

import '../services/process_scanner.dart';
import 'design_system.dart';
import 'strings.dart';

enum DestinationGroup {
  protection,
  knowledge,
  system;

  String title(AppStrings strings) => switch (this) {
    protection => strings.protection,
    knowledge => strings.knowledge,
    system => strings.system,
  };
}

/// A page of the application with its place in the navigation.
class Destination {
  const Destination(
    this.path,
    this.icon,
    this.group,
    this.label, {
    this.shortLabel,
  });

  final String path;
  final IconData icon;
  final DestinationGroup group;
  final String Function(AppStrings strings) label;

  /// Used in the bottom bar of a phone; null for pages behind "More".
  final String Function(AppStrings strings)? shortLabel;
}

/// In the order of the sidebar.
List<Destination> get destinations => [
  Destination(
    '/dashboard',
    AppIcons.layoutDashboard,
    DestinationGroup.protection,
    (strings) => strings.overview,
    shortLabel: (strings) => strings.overview,
  ),
  Destination(
    '/link',
    AppIcons.link2,
    DestinationGroup.protection,
    (strings) => strings.linkScanner,
    shortLabel: (strings) => strings.linkShort,
  ),
  Destination(
    '/qr',
    AppIcons.scanQrCode,
    DestinationGroup.protection,
    (strings) => strings.qrScanner,
    shortLabel: (strings) => strings.qrScanner,
  ),
  Destination(
    '/email',
    AppIcons.mail,
    DestinationGroup.protection,
    (strings) => strings.emailProtection,
  ),
  Destination(
    '/password',
    AppIcons.keyRound,
    DestinationGroup.protection,
    (strings) => strings.passwordCenter,
  ),
  if (ProcessScanner.isSupported)
    Destination(
      '/processes',
      AppIcons.cpu,
      DestinationGroup.protection,
      (strings) => strings.processSafety,
    ),
  Destination(
    '/assistant',
    AppIcons.sparkles,
    DestinationGroup.knowledge,
    (strings) => strings.assistant,
  ),
  Destination(
    '/learning',
    AppIcons.graduationCap,
    DestinationGroup.knowledge,
    (strings) => strings.learningCenter,
  ),
  Destination(
    '/history',
    AppIcons.history,
    DestinationGroup.knowledge,
    (strings) => strings.threatHistory,
    shortLabel: (strings) => strings.historyShort,
  ),
  Destination(
    '/settings',
    AppIcons.settings,
    DestinationGroup.system,
    (strings) => strings.settings,
  ),
];
