import 'dart:convert';
import 'dart:io';

/// Repairs the settings file of Windows and Linux before the settings are read.
///
/// The settings plugin writes its file in place, so a power loss can cut the file
/// off, and then every later start would fail. A damaged file is kept for
/// inspection, and the settings of the last successful start take its place.
Future<void> repairSettings(Directory folder) async {
  final file = File(
    '${folder.path}${Platform.pathSeparator}shared_preferences.json',
  );
  if (!await file.exists()) return;
  final backup = File('${file.path}.backup');
  if (await _isReadable(file)) {
    await file.copy(backup.path);
    return;
  }
  await file.rename('${file.path}.damaged');
  if (await backup.exists() && await _isReadable(backup)) {
    await backup.copy(file.path);
  }
}

Future<bool> _isReadable(File file) async {
  try {
    final settings = jsonDecode(utf8.decode(await file.readAsBytes()));
    return settings is Map<String, dynamic> && !settings.containsValue(null);
  } on FormatException {
    return false;
  }
}
