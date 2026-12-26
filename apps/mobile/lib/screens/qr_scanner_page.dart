import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../app/design_system.dart';
import '../app/motion.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/qr_image.dart';
import '../services/scan_report.dart';
import '../services/security_engine.dart';
import 'scanner_pages.dart';
import 'shared_widgets.dart';

/// Platforms where the camera plugin works. Windows has no implementation.
bool get _hasCamera =>
    !kIsWeb &&
    const {
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }.contains(defaultTargetPlatform);

bool get _isWindows =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

class QrScannerPage extends ConsumerStatefulWidget {
  const QrScannerPage({super.key});

  @override
  ConsumerState<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends ConsumerState<QrScannerPage> {
  static const _maximumImageBytes = 25 * 1024 * 1024;

  final _content = TextEditingController();
  late bool _useCamera = _hasCamera;
  ScanReport? _report;
  String? _checkedContent;
  String? _error;
  bool _busy = false;
  bool _decoding = false;

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  Future<void> _check(String content) async {
    if (_busy) return;
    final strings = ref.read(stringsProvider);
    final text = content.trim();
    if (text.isEmpty || text.length > 10000) {
      setState(
        () => _error = text.isEmpty ? strings.qrEmpty : strings.qrTooLong,
      );
      return;
    }
    _content.text = text;
    setState(() {
      _busy = true;
      _error = null;
      _report = null;
    });
    try {
      final report = await ref.read(scanServiceProvider).scanQr(text);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _report = report;
        _checkedContent = text;
      });
    } on UrlValidationException catch (error) {
      if (!mounted) return;
      setState(
        () => _error =
            ref
                .read(securityEngineProvider)
                .errorText(error.code, ukrainian: strings.uk) ??
            strings.invalidInput,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decode(Future<Uint8List?> Function() load) async {
    if (_busy || _decoding) return;
    final strings = ref.read(stringsProvider);
    setState(() {
      _decoding = true;
      _error = null;
      _report = null;
    });
    String? content;
    String? error;
    try {
      final data = await load();
      // Null means that the person closed the file dialog.
      if (data != null) {
        content = await QrImage.decode(data);
        if (content == null) error = strings.qrImageNotFound;
      }
    } on _ImageProblem catch (problem) {
      error = problem.message;
    } on Exception catch (failure) {
      debugPrint('QR image: $failure');
      error = strings.qrImageReadError;
    }
    if (!mounted) return;
    setState(() {
      _decoding = false;
      _error = error;
    });
    if (content != null) await _check(content);
  }

  Future<Uint8List> _read(XFile file) async {
    if (await file.length() > _maximumImageBytes) {
      throw _ImageProblem(ref.read(stringsProvider).qrImageTooLarge);
    }
    return file.readAsBytes();
  }

  Future<void> _pickImage() => _decode(() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    return file == null ? null : _read(file);
  });

  Future<void> _pasteImage() => _decode(() async {
    final data = await QrImage.fromClipboard();
    if (data == null) {
      throw _ImageProblem(ref.read(stringsProvider).noClipboardImage);
    }
    return data;
  });

  void _reset() => setState(() {
    _report = null;
    _checkedContent = null;
    _error = null;
    _content.clear();
  });

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final configured = ref.watch(serverProvider).isConfigured;
    final showResult = _report != null || (_busy && configured);
    return PageScaffold(
      title: strings.qrScanner,
      subtitle: strings.qrSubtitle,
      child: SplitLayout(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_hasCamera) ...[
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: true,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(strings.cameraTab),
                  ),
                  ButtonSegment(
                    value: false,
                    icon: const Icon(Icons.image_outlined),
                    label: Text(strings.imageTab),
                  ),
                ],
                selected: {_useCamera},
                onSelectionChanged: (value) =>
                    setState(() => _useCamera = value.single),
              ),
              const SizedBox(height: GuardianSpace.md),
            ],
            SwitchReveal(
              child: _useCamera
                  ? showResult || _error != null
                        ? _PausedCamera(
                            key: const ValueKey('paused'),
                            strings: strings,
                            content: _content.text,
                            onScanAgain: _busy ? null : _reset,
                          )
                        : _CameraPanel(
                            key: const ValueKey('camera'),
                            strings: strings,
                            onDetected: _check,
                            onUnreadable: () => setState(
                              () => _error = strings.qrTextUnreadable,
                            ),
                          )
                  : _ImagePanel(
                      key: const ValueKey('image'),
                      strings: strings,
                      decoding: _decoding,
                      onPick: _pickImage,
                      onPaste: _isWindows ? _pasteImage : null,
                      onDrop: (file) => _decode(() => _read(file)),
                    ),
            ),
            if (!_useCamera) ...[
              const SizedBox(height: GuardianSpace.md),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const Key('qr-content'),
                      controller: _content,
                      enabled: !_busy,
                      minLines: 1,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: strings.decodedContent,
                        hintText: strings.qrContentHint,
                        prefixIcon: const Icon(Icons.notes_rounded),
                      ),
                    ),
                    const SizedBox(height: GuardianSpace.md),
                    PrimaryButton(
                      label: strings.analyzeQr,
                      icon: Icons.search_rounded,
                      busy: _busy,
                      onPressed: () => _check(_content.text),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            PrivacyNote(
              _isWindows
                  ? '${strings.qrNeverOpens} ${strings.noCameraOnWindows}'
                  : strings.qrNeverOpens,
            ),
          ],
        ),
        side: SwitchReveal(
          child: _error != null
              ? NoticePanel(
                  key: ValueKey(_error),
                  icon: Icons.error_outline_rounded,
                  color: context.palette.warning,
                  message: _error!,
                )
              : _busy && configured
              ? ScanProgressCard(
                  key: const ValueKey('progress'),
                  strings: strings,
                )
              : _report != null
              ? ScanResultCard(
                  key: ObjectKey(_report),
                  report: _report!,
                  link: ref
                      .read(securityEngineProvider)
                      .qrLink(_checkedContent ?? ''),
                )
              : _useCamera
              ? const SizedBox(width: double.infinity)
              : SurfaceCard(
                  key: const ValueKey('empty'),
                  child: EmptyState(
                    icon: Icons.qr_code_2_rounded,
                    title: strings.scanResult,
                    message: strings.qrSubtitle,
                  ),
                ),
        ),
      ),
    );
  }
}

class _ImageProblem implements Exception {
  const _ImageProblem(this.message);

  final String message;
}

class _ImagePanel extends StatefulWidget {
  const _ImagePanel({
    super.key,
    required this.strings,
    required this.decoding,
    required this.onPick,
    required this.onPaste,
    required this.onDrop,
  });

  final AppStrings strings;
  final bool decoding;
  final VoidCallback onPick;
  final VoidCallback? onPaste;
  final ValueChanged<XFile> onDrop;

  @override
  State<_ImagePanel> createState() => _ImagePanelState();
}

class _ImagePanelState extends State<_ImagePanel> {
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final palette = context.palette;
    final panel = SurfaceCard(
      accent: _dragging ? palette.cyan : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedScale(
            scale: _dragging ? 1.12 : 1,
            duration: Motion.of(context, Motion.fast),
            child: Center(
              child: IconTile(
                Icons.qr_code_2_rounded,
                color: palette.cyan,
                size: 64,
              ),
            ),
          ),
          const SizedBox(height: GuardianSpace.md),
          Text(
            widget.decoding
                ? strings.decodingImage
                : _hasCamera
                ? strings.qrFromGallery
                : strings.dropQrImage,
            textAlign: TextAlign.center,
            style: context.text.titleSmall,
          ),
          if (widget.onPaste != null)
            Padding(
              padding: const EdgeInsets.only(top: GuardianSpace.xs),
              child: Text(
                strings.pasteQrImageHint,
                textAlign: TextAlign.center,
                style: context.text.bodySmall?.copyWith(color: palette.muted),
              ),
            ),
          const SizedBox(height: GuardianSpace.md),
          if (widget.decoding)
            const SizedBox(height: 48, child: Center(child: BusyIndicator()))
          else
            Wrap(
              spacing: GuardianSpace.sm,
              runSpacing: GuardianSpace.sm,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: widget.onPick,
                  icon: const Icon(Icons.image_outlined, size: 19),
                  label: Text(strings.chooseQrImage),
                ),
                if (widget.onPaste != null)
                  OutlinedButton.icon(
                    onPressed: widget.onPaste,
                    icon: const Icon(Icons.content_paste_rounded, size: 19),
                    label: Text(strings.pasteQrImage),
                  ),
              ],
            ),
        ],
      ),
    );
    if (_hasCamera && defaultTargetPlatform != TargetPlatform.macOS) {
      return panel;
    }
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) {
        setState(() => _dragging = false);
        if (details.files.isNotEmpty) widget.onDrop(details.files.first);
      },
      child: panel,
    );
  }
}

class _PausedCamera extends StatelessWidget {
  const _PausedCamera({
    super.key,
    required this.strings,
    required this.content,
    required this.onScanAgain,
  });

  final AppStrings strings;
  final String content;
  final VoidCallback? onScanAgain;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (content.isNotEmpty) ...[
          Text(
            strings.decodedContent,
            style: context.text.labelLarge?.copyWith(
              color: context.palette.muted,
            ),
          ),
          const SizedBox(height: GuardianSpace.xs),
          SelectableText(content, minLines: 1, maxLines: 4),
          const SizedBox(height: GuardianSpace.md),
        ],
        OutlinedButton.icon(
          onPressed: onScanAgain,
          icon: const Icon(Icons.qr_code_scanner_rounded, size: 19),
          label: Text(strings.scanAnother),
        ),
      ],
    ),
  );
}

/// Live camera. Exists only while a code is being looked for, so the camera is
/// released as soon as something is found or the screen is left.
class _CameraPanel extends StatefulWidget {
  const _CameraPanel({
    super.key,
    required this.strings,
    required this.onDetected,
    required this.onUnreadable,
  });

  final AppStrings strings;
  final ValueChanged<String> onDetected;
  final VoidCallback onUnreadable;

  @override
  State<_CameraPanel> createState() => _CameraPanelState();
}

class _CameraPanelState extends State<_CameraPanel>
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
      await _system.invokeMethod<void>('openAppSettings');
    } on Exception catch (error) {
      debugPrint('App settings: $error');
      if (mounted) showNotice(context, widget.strings.cameraDeniedText);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    return ClipRRect(
      borderRadius: BorderRadius.circular(GuardianRadius.medium),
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
                      icon: denied
                          ? Icons.no_photography_outlined
                          : Icons.videocam_off_outlined,
                      title: denied
                          ? strings.cameraDenied
                          : strings.cameraFailed,
                      message: denied
                          ? strings.cameraDeniedText
                          : strings.cameraFailedText,
                      action: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: GuardianSpace.sm,
                        children: [
                          if (denied)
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
                    color: GuardianPalette.dark.cyan,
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
                                  icon: const Icon(
                                    Icons.flashlight_on_outlined,
                                  ),
                                  selectedIcon: const Icon(
                                    Icons.flashlight_off_outlined,
                                  ),
                                ),
                              if ((state.availableCameras ?? 0) > 1)
                                IconButton(
                                  tooltip: strings.switchCamera,
                                  color: Colors.white,
                                  onPressed: _camera.switchCamera,
                                  icon: const Icon(Icons.cameraswitch_outlined),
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
