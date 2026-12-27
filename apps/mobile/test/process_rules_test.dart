import 'dart:io';

import 'package:ai_guardian/services/process_rules.dart';
import 'package:ai_guardian/services/process_scanner.dart';
import 'package:ai_guardian/services/scan_report.dart';
import 'package:flutter_test/flutter_test.dart';

const _place = ProcessReason.writableLocation;
const _name = ProcessReason.systemNameElsewhere;
const _document = ProcessReason.doubleExtension;

void main() {
  const linux = ProcessRules(
    mac: false,
    writable: ['/tmp', '/var/tmp', '/dev/shm', '/home/olena/Завантаження'],
    readOnly: ['/tmp/.mount_AI Guard'],
  );
  const mac = ProcessRules(
    mac: true,
    writable: ['/tmp', '/private/tmp', '/Users/olena/Downloads'],
  );

  for (final (rules, path, title, reasons) in [
    (linux, '/usr/lib/systemd/systemd', 'systemd', <ProcessReason>[]),
    (linux, '/usr/sbin/sshd', 'sshd', []),
    (linux, '/usr/bin/kwin_x11', 'kwin_x11', []),
    (linux, '/home/olena/.local/bin/tool', 'tool', []),
    (linux, '/tmporary/tool', 'tool', []),
    (linux, '/tmp/.mount_AI Guard/ai_guardian', 'ai_guardian', []),
    (linux, '/tmp/tool', 'tool', [_place]),
    (linux, '/home/olena/Завантаження/game', 'game', [_place]),
    (linux, '/home/olena/.cache/sshd', 'sshd', [_name]),
    (linux, '/dev/shm/kdevtmpfsi', 'kdevtmpfsi', [_place, _name]),
    (linux, '/usr/bin/perl', 'kworker/0:1', [_name]),
    (linux, '/home/olena/рахунок.pdf.bin', 'x', [_document]),
    (
      mac,
      '/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder',
      '',
      [],
    ),
    (mac, '/Applications/Safari.app/Contents/MacOS/Safari', '', []),
    (mac, '/opt/homebrew/bin/node', '', []),
    (mac, '/Users/olena/Library/Finder', '', [_name]),
    (mac, '/usr/local/bin/launchd', '', [_name]),
    (mac, '/private/tmp/launchd', '', [_place, _name]),
    (
      mac,
      '/private/var/folders/x/d/AppTranslocation/1/d/Tool.app/Contents/MacOS/Tool',
      '',
      [_place],
    ),
    (mac, '/Applications/Invoice.pdf.app/Contents/MacOS/run', '', [_document]),
  ]) {
    test('$path as "$title"', () {
      expect(rules.check(path, title: title), reasons);
    });
  }

  test('only read-only places below the root are left out', () {
    expect(
      ProcessRules.readOnlyMounts(
        '/dev/sda1 / ext4 ro,relatime 0 0\n'
        'tmpfs /tmp tmpfs rw,nosuid 0 0\n'
        r'AI.AppImage /tmp/.mount_AI\040Guard fuse.AI ro,nosuid,nodev 0 0'
        '\n',
      ),
      ['/tmp/.mount_AI Guard'],
    );
  });

  test('a path of every system has a folder', () {
    RunningProcess at(String path) =>
        RunningProcess(processId: 1, name: '', path: path, reasons: const []);
    expect(at('/usr/bin/tool').folder, '/usr/bin');
    expect(at(r'C:\Tools\tool.exe').folder, r'C:\Tools');
    expect(at('/usr/bin/tool').level, RiskLevel.unknown);
  });

  test('the programs of this computer are found', () async {
    final report = await scanLinux(linux);
    final own = await Link('/proc/self/exe').target();
    // The parent of a test is another program of the same person.
    expect(report.checked, greaterThan(0));
    expect(
      report.processes.map((item) => item.processId),
      isNot(contains(pid)),
    );
    expect(own, startsWith('/'));
  }, skip: !Platform.isLinux);
}
