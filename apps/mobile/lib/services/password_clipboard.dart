import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Copies a password and removes it from the clipboard a minute later.
///
/// Since Android 10 only the application in front can read the clipboard. In the
/// background it cannot tell the password from something the person has copied
/// since, so it waits until it is opened again instead of erasing blindly.
class PasswordClipboard with WidgetsBindingObserver {
  static const delay = Duration(seconds: 60);
  static const _retry = Duration(seconds: 5);
  static const _channel = MethodChannel('ai_guardian/clipboard');

  String? _password;
  Timer? _timer;

  Future<void> copy(String password) async {
    // Apple asks the person when a program reads what another one has copied,
    // so its own clipboard gets the order to forget the password.
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS)) {
      return _channel.invokeMethod<void>('copySecret', {
        'text': password,
        'seconds': delay.inSeconds,
      });
    }
    await Clipboard.setData(ClipboardData(text: password));
    // A browser asks too, and lets a page write only after a click.
    if (kIsWeb) return;
    if (_password == null) WidgetsBinding.instance.addObserver(this);
    _password = password;
    _timer?.cancel();
    _timer = Timer(delay, _clear);
  }

  void dispose() {
    _timer?.cancel();
    _password = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !(_timer?.isActive ?? false)) {
      unawaited(_clear());
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await _clear();
    return AppExitResponse.exit;
  }

  Future<void> _clear() async {
    final password = _password;
    if (password == null) return;
    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      final inFront =
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      // Nothing readable: empty in front, but unknown in the background.
      if (current == null && !inFront) return;
      if (current?.text == password) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } on PlatformException {
      // On Windows another program can hold the clipboard for a moment.
      _timer?.cancel();
      _timer = Timer(_retry, _clear);
      return;
    }
    if (_password == password) dispose();
  }
}
