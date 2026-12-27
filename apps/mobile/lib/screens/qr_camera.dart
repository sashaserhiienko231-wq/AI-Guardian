import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/design_system.dart';
import '../app/strings.dart';

/// Live camera. Exists only while a code is being looked for, so the camera is
/// released as soon as something is found or the screen is left.
class QrCamera extends StatefulWidget {
  const QrCamera({
    super.key,
    required this.strings,
    required this.onDetected,
    required this.onUnreadable,
  });

  final AppStrings strings;
  final ValueChanged<String> onDetected;
  final VoidCallback onUnreadable;

  @override
  State<QrCamera> createState() => _QrCameraState();
}

class _QrCameraState extends State<QrCamera>
    with SingleTickerProviderStateMixin {
  static const _system = MethodChannel('ai_guardian/system');

  final _camera = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  late final _line = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  bool _found = false;
  int _withoutText = 0;

  @override
  void initState() {
    super.initState();
    // Browsers without a reader of their own would load one from a foreign
    // server. This copy comes with the application: web/scanner.
    if (kIsWeb) {
      MobileScannerPlatform.instance.setBarcodeLibraryScriptUrl(
        'scanner/zxing.js',
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _line
        ..stop()
        ..value = 0.5;
    } else if (!_line.isAnimating) {
      _line.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _line.dispose();
    unawaited(_camera.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_found) return;
    for (final code in capture.barcodes) {
      final value = code.rawValue?.trim();
      if (value == null || value.isEmpty) continue;
      _found = true;
      widget.onDetected(value);
      return;
    }
    // Android gives no text for a code that is not in UTF-8. A blurred frame
    // can look the same, so only a repeated reading is reported.
    if (capture.barcodes.isNotEmpty && ++_withoutText == 4) {
      _found = true;
      widget.onUnreadable();
    }
  }

  Future<void> _openSettings() async {
    try {
      switch (defaultTargetPlatform) {
        case TargetPlatform.iOS:
          await launchUrl(Uri.parse('app-settings:'));
        case TargetPlatform.macOS:
          await launchUrl(
            Uri.parse(
              'x-apple.systempreferences:com.apple.preference.security?Privacy_Camera',
            ),
          );
        default:
          await _system.invokeMethod<void>('openAppSettings');
      }
    } on Exception catch (error) {
      debugPrint('App settings: $error');
      if (mounted) showNotice(context, widget.strings.cameraDeniedText);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return ClipRRect(
      borderRadius: BorderRadius.circular(GuardianRadius.large),
      child: AspectRatio(
        aspectRatio: 1,
        child: ColoredBox(
          color: Colors.black,
          child: MobileScanner(
            controller: _camera,
            onDetect: _onDetect,
            placeholderBuilder: (context) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BusyIndicator(size: 28),
                  const SizedBox(height: 12),
                  Text(
                    strings.startingCamera,
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
            errorBuilder: (context, error) {
              final denied =
                  error.errorCode == MobileScannerErrorCode.permissionDenied;
              return ColoredBox(
                color: context.palette.surface,
                child: Center(
                  child: SingleChildScrollView(
                    child: EmptyState(
                      icon: denied ? AppIcons.cameraOff : AppIcons.camera,
                      title: denied
                          ? strings.cameraDenied
                          : strings.cameraFailed,
                      message: !denied
                          ? strings.cameraFailedText
                          : kIsWeb
                          ? strings.cameraDeniedInBrowser
                          : strings.cameraDeniedText,
                      action: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: GuardianSpace.sm,
                        children: [
                          // No page may open the settings of the browser.
                          if (denied && !kIsWeb)
                            TextButton(
                              onPressed: _openSettings,
                              child: Text(strings.openSettings),
                            ),
                          TextButton(
                            onPressed: _camera.start,
                            child: Text(strings.retry),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
            overlayBuilder: (context, constraints) => Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _ViewfinderPainter(
                    line: _line,
                    color: GuardianPalette.dark.accent,
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                    color: Colors.black54,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.cameraHint,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        ValueListenableBuilder(
                          valueListenable: _camera,
                          builder: (context, state, _) => Row(
                            children: [
                              if (state.torchState != TorchState.unavailable)
                                IconButton(
                                  tooltip: strings.toggleFlash,
                                  color: Colors.white,
                                  isSelected: state.torchState == TorchState.on,
                                  onPressed: _camera.toggleTorch,
                                  icon: const Icon(AppIcons.flashlight),
                                  selectedIcon: const Icon(
                                    AppIcons.flashlightOff,
                                  ),
                                ),
                              if ((state.availableCameras ?? 0) > 1)
                                IconButton(
                                  tooltip: strings.switchCamera,
                                  color: Colors.white,
                                  onPressed: _camera.switchCamera,
                                  icon: const Icon(AppIcons.switchCamera),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewfinderPainter extends CustomPainter {
  _ViewfinderPainter({required this.line, required this.color})
    : super(repaint: line);

  final Animation<double> line;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.45),
      width: size.shortestSide * 0.62,
      height: size.shortestSide * 0.62,
    );
    final corner = frame.width * 0.16;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final (point, dx, dy) in [
      (frame.topLeft, 1.0, 1.0),
      (frame.topRight, -1.0, 1.0),
      (frame.bottomLeft, 1.0, -1.0),
      (frame.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(point.dx, point.dy + corner * dy)
          ..lineTo(point.dx, point.dy)
          ..lineTo(point.dx + corner * dx, point.dy),
        paint,
      );
    }
    final y = frame.top + frame.height * (0.08 + 0.84 * line.value);
    canvas.drawLine(
      Offset(frame.left + 10, y),
      Offset(frame.right - 10, y),
      paint
        ..strokeWidth = 2
        ..color = color.withValues(alpha: 0.8),
    );
  }

  @override
  bool shouldRepaint(_ViewfinderPainter oldDelegate) => false;
}
