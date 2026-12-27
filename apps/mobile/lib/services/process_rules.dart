import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'process_scanner.dart';

/// What is unusual about the place and the name of a program on macOS and
/// Linux. The Windows runner has the same three rules in process_scan.cpp.
class ProcessRules {
  const ProcessRules({
    required this.mac,
    required this.writable,
    this.readOnly = const [],
  });

  /// The folders of this person. Links are followed, because the systems report
  /// the real place of a program: `/tmp` of macOS is `/private/tmp`.
  static Future<ProcessRules> ofThisDevice() async {
    final downloads = await getDownloadsDirectory();
    final folders = {
      '/tmp',
      '/var/tmp',
      if (Platform.isLinux) '/dev/shm',
      Directory.systemTemp.path,
      ?downloads?.path,
    };
    return ProcessRules(
      mac: Platform.isMacOS,
      writable: {
        for (final folder in folders) ...[folder, ?await _followed(folder)],
      },
      readOnly: Platform.isLinux
          ? readOnlyMounts(await File('/proc/self/mounts').readAsString())
          : const [],
    );
  }

  static Future<String?> _followed(String folder) async {
    try {
      return await Directory(folder).resolveSymbolicLinks();
    } on FileSystemException {
      return null;
    }
  }

  /// An AppImage runs from `/tmp/.mount_…`, where nobody can write: that is no
  /// temporary folder in the sense of these rules.
  static List<String> readOnlyMounts(String table) => [
    for (final line in table.split('\n'))
      if (line.split(' ') case [
        _,
        final folder,
        _,
        final options,
        ...,
      ] when folder != '/' && options.split(',').contains('ro'))
        folder.replaceAll(r'\040', ' '),
  ];

  final bool mac;

  /// Folders where any program may leave another one.
  final Iterable<String> writable;
  final Iterable<String> readOnly;

  // Names that malware borrows most often. These programs come with the system.
  static const _macNames = {
    'cfprefsd', 'coreaudiod', 'distnoted', 'Dock', 'Finder', 'kernel_task', //
    'launchd', 'loginwindow', 'mds', 'mds_stores', 'NotificationCenter',
    'opendirectoryd', 'securityd', 'softwareupdated', 'Spotlight',
    'syspolicyd', 'SystemUIServer', 'trustd', 'WindowServer',
  };
  static const _linuxNames = {
    'agetty', 'cron', 'crond', 'dbus-broker', 'dbus-daemon', 'init', 'login', //
    'NetworkManager', 'polkitd', 'sshd', 'sudo', 'systemd', 'systemd-journald',
    'systemd-logind', 'systemd-udevd', 'Xorg',
  };
  static const _macFolders = [
    '/System', '/Library/Apple', '/bin', '/sbin', '/usr/bin', '/usr/lib', //
    '/usr/libexec', '/usr/sbin',
  ];
  static const _linuxFolders = [
    '/usr', '/bin', '/sbin', '/lib', '/lib64', '/opt', '/snap', '/app', //
    '/nix/store', '/gnu/store', '/var/lib/flatpak',
  ];

  /// Threads of the Linux kernel. They have no file, so a program with such a
  /// name only pretends to be one.
  static final _kernelThread = RegExp(
    r'^\[?(kworker|kthreadd|ksoftirqd|kdevtmpfs|kswapd|kthrotld|kauditd)',
  );
  static final _twoExtensions = RegExp(
    r'\.(docx?|gif|jpe?g|mp[34]|pdf|png|pptx?|rar|rtf|txt|xlsx?|zip) *\.[^.]+$',
    caseSensitive: false,
  );

  /// The [title] is the name that a process of Linux gives itself.
  List<ProcessReason> check(String path, {String title = ''}) {
    bool inside(Iterable<String> folders) =>
        folders.any((folder) => path.startsWith('$folder/'));
    final parts = path.split('/');
    final name = parts.last;
    return [
      if (inside(writable) && !inside(readOnly) ||
          // Where macOS runs a downloaded program that was never moved.
          mac && parts.contains('AppTranslocation'))
        ProcessReason.writableLocation,
      if (mac
          ? _macNames.contains(name) && !inside(_macFolders)
          : _linuxNames.contains(name) && !inside(_linuxFolders) ||
                _kernelThread.hasMatch(name) ||
                _kernelThread.hasMatch(title))
        ProcessReason.systemNameElsewhere,
      if (parts.any(
        (part) =>
            (part == name || part.endsWith('.app')) &&
            _twoExtensions.hasMatch(part),
      ))
        ProcessReason.doubleExtension,
    ];
  }
}

/// The running programs of Linux, from the files where the kernel shows them.
Future<ProcessScanReport> scanLinux(ProcessRules rules) async {
  const deleted = ' (deleted)';
  const noAccess = 13;
  final processes = <RunningProcess>[];
  var unreadable = 0;
  await for (final entry in Directory('/proc').list(followLinks: false)) {
    final id = int.tryParse(entry.path.substring('/proc/'.length));
    if (id == null || id == pid) continue;
    final String path;
    try {
      final target = await Link('${entry.path}/exe').target();
      // An update replaces the file of a program that goes on running.
      path = target.endsWith(deleted)
          ? target.substring(0, target.length - deleted.length)
          : target;
    } on FileSystemException catch (error) {
      // Otherwise it is a thread of the kernel, or it has just ended.
      if (error.osError?.errorCode == noAccess) unreadable++;
      continue;
    }
    var title = '';
    try {
      title = await File('${entry.path}/comm').readAsString();
    } on FileSystemException {
      // It has ended meanwhile; its place is still worth a look.
    }
    processes.add(
      RunningProcess(
        processId: id,
        name: path.substring(path.lastIndexOf('/') + 1),
        path: path,
        reasons: rules.check(path, title: title),
      ),
    );
  }
  return ProcessScanReport(
    processes: processes,
    unreadable: unreadable,
    finishedAt: DateTime.now(),
  );
}
