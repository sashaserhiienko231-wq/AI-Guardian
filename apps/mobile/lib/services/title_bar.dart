import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';

const _channel = MethodChannel('ai_guardian/window');

/// Gives the title bar of the Windows window the colours of the application,
/// which has its own theme switch. Only Windows 11 shows the exact colours;
/// Windows 10 chooses between a light and a dark bar.
void paintTitleBar(GuardianPalette palette) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
  _channel.invokeMethod<void>('paintTitleBar', {
    'background': palette.canvas.toARGB32(),
    'text': palette.muted.toARGB32(),
  }).ignore();
}
