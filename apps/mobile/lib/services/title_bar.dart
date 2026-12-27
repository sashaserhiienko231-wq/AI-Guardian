import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';

const _channel = MethodChannel('ai_guardian/window');

/// Gives the title bar of the window the colours of the application, which has
/// its own theme switch. Windows 11 and macOS show the exact colours; Windows 10
/// and Linux choose between a light and a dark bar.
void paintTitleBar(GuardianPalette palette) {
  if (kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    return;
  }
  _channel.invokeMethod<void>('paintTitleBar', {
    'background': palette.canvas.toARGB32(),
    'text': palette.muted.toARGB32(),
  }).ignore();
}
