import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';
import '../services/qr_image.dart';
import '../services/scan_report.dart';
import '../services/security_engine.dart';
import 'qr_camera.dart';
import 'scan_result.dart';
import 'shared_widgets.dart';

/// A phone is held in front of a code. On a computer and in a browser the
/// camera starts only when the person asks for it.
bool get _isPhone =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// The camera plugin has no implementation for Windows and Linux.
bool get _hasCamera =>
    kIsWeb || _isPhone || defaultTargetPlatform == TargetPlatform.macOS;

/// Only the programs for computers can read a picture from the clipboard.
bool get _canPaste => !kIsWeb && !_isPhone;

class QrScannerPage extends ConsumerStatefulWidget {
  const QrScannerPage({super.key});

  @override
  ConsumerState<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends ConsumerState<QrScannerPage> {
  static const _maximumImageBytes = 25 * 1024 * 1024;

  final _content = TextEditingController();
  bool _useCamera = _isPhone;
  ScanReport? _report;
  String? _checkedContent;
  String? _error;

  /// The picture that the content was read from, for the preview.
  Uint8List? _picture;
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
      _picture = null;
    });
    String? content;
    String? error;
    try {
      final data = await load();
      // Null means that the person closed the file dialog.
      if (data != null) {
        content = await QrImage.decode(data);
        // Only a real picture gets this far.
        if (mounted) setState(() => _picture = data);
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
    _picture = null;
    _content.clear();
  });

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final configured = ref.watch(serverProvider).isConfigured;
    const gap = SizedBox(height: GuardianSpace.lg);
    return PageScaffold(
      title: strings.qrScanner,
      subtitle: strings.qrSubtitle,
      child: SplitLayout(
        primaryFlex: 1,
        secondaryFlex: 1,
        primary: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_hasCamera) ...[
              AppSegments<bool>(
                expanded: true,
                value: _useCamera,
                items: {
                  true: (strings.cameraTab, AppIcons.camera),
                  false: (strings.imageTab, AppIcons.image),
                },
                onChanged: (value) => setState(() => _useCamera = value),
              ),
              gap,
            ],
            SwitchReveal(
              child: _useCamera
                  ? _camera(strings, configured)
                  : _ImagePanel(
                      key: const ValueKey('image'),
                      strings: strings,
                      decoding: _decoding,
                      picture: _picture,
                      onPick: _pickImage,
                      onPaste: _canPaste ? _pasteImage : null,
                      onDrop: (file) => _decode(() => _read(file)),
                    ),
            ),
            if (!_useCamera) ...[gap, _contentCard(strings)],
            const SizedBox(height: GuardianSpace.md),
            PrivacyNote(
              _hasCamera
                  ? strings.qrNeverOpens
                  : '${strings.qrNeverOpens} ${strings.noCameraHere}',
            ),
          ],
        ),
        secondary: SwitchReveal(child: _result(strings, configured)),
      ),
    );
  }

  Widget _camera(AppStrings strings, bool configured) =>
      _report != null || (_busy && configured) || _error != null
      ? _PausedCamera(
          key: const ValueKey('paused'),
          strings: strings,
          content: _content.text,
          onScanAgain: _busy ? null : _reset,
        )
      : QrCamera(
          key: const ValueKey('camera'),
          strings: strings,
          onDetected: _check,
          onUnreadable: () => setState(() => _error = strings.qrTextUnreadable),
        );

  Widget _contentCard(AppStrings strings) => SecurityCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          fieldKey: const Key('qr-content'),
          controller: _content,
          enabled: !_busy,
          label: strings.decodedContent,
          hint: strings.qrContentHint,
          mono: true,
          minLines: 2,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          onChanged: (_) {
            // The preview must always belong to the content below it.
            if (_picture != null) setState(() => _picture = null);
          },
        ),
        const SizedBox(height: GuardianSpace.md),
        Align(
          alignment: Alignment.centerLeft,
          child: PrimaryButton(
            label: strings.analyzeQr,
            icon: AppIcons.searchCheck,
            busy: _busy,
            onPressed: () => _check(_content.text),
          ),
        ),
      ],
    ),
  );

  Widget _result(AppStrings strings, bool configured) => _error != null
      ? Semantics(
          key: ValueKey(_error),
          liveRegion: true,
          child: NotificationCard(tone: Tone.warning, message: _error!),
        )
      : _busy && configured
      ? ScanProgressCard(key: const ValueKey('progress'), strings: strings)
      : _report != null
      ? ScanResultCard(
          key: ObjectKey(_report),
          report: _report!,
          link: ref.read(securityEngineProvider).qrLink(_checkedContent ?? ''),
        )
      : _useCamera
      ? const SizedBox(width: double.infinity)
      : Column(
          key: const ValueKey('empty'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SecurityCard(
              child: EmptyState(
                icon: AppIcons.scanQrCode,
                title: strings.scanResult,
                message: strings.resultWaiting,
              ),
            ),
            const SizedBox(height: GuardianSpace.lg),
            WhatIsChecked(
              strings: strings,
              texts: strings.qrChecks,
              icons: const [
                AppIcons.link2,
                AppIcons.code,
                AppIcons.banknote,
                AppIcons.smartphone,
              ],
            ),
          ],
        );
}

class _ImageProblem implements Exception {
  const _ImageProblem(this.message);

  final String message;
}

/// The place for a picture with a code: dropped, chosen or pasted.
class _ImagePanel extends StatefulWidget {
  const _ImagePanel({
    super.key,
    required this.strings,
    required this.decoding,
    required this.picture,
    required this.onPick,
    required this.onPaste,
    required this.onDrop,
  });

  final AppStrings strings;
  final bool decoding;
  final Uint8List? picture;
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
    final panel = SecurityCard(
      padding: const EdgeInsets.all(GuardianSpace.md),
      child: CustomPaint(
        painter: _DashedBorder(
          color: _dragging ? palette.accent : palette.outlineStrong,
          fill: _dragging
              ? palette.accent.withValues(alpha: 0.08)
              : palette.background,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: GuardianSpace.lg,
            vertical: GuardianSpace.xxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchReveal(child: _content(context)),
              const SizedBox(height: GuardianSpace.lg),
              Wrap(
                spacing: GuardianSpace.sm,
                runSpacing: GuardianSpace.sm,
                alignment: WrapAlignment.center,
                children: [
                  SecondaryButton(
                    onPressed: widget.decoding ? null : widget.onPick,
                    icon: AppIcons.folderOpen,
                    label: strings.chooseQrImage,
                  ),
                  if (widget.onPaste != null)
                    SecondaryButton(
                      onPressed: widget.decoding ? null : widget.onPaste,
                      icon: AppIcons.clipboardPaste,
                      label: strings.pasteQrImage,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (_isPhone) return panel;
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

  Widget _content(BuildContext context) {
    final strings = widget.strings;
    if (widget.picture case final picture? when !widget.decoding) {
      const height = 190.0;
      return Center(
        key: ObjectKey(picture),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(GuardianRadius.medium),
          child: Image.memory(
            picture,
            height: height,
            fit: BoxFit.contain,
            cacheHeight: (height * MediaQuery.devicePixelRatioOf(context))
                .round(),
            semanticLabel: strings.qrPreview,
          ),
        ),
      );
    }
    return Column(
      key: ValueKey(widget.decoding),
      children: [
        if (widget.decoding)
          const SizedBox(
            height: 52,
            child: Center(child: BusyIndicator(size: 26)),
          )
        else
          AnimatedScale(
            scale: _dragging ? 1.1 : 1,
            duration: Motion.of(context, Motion.fast),
            child: const IconTile(AppIcons.imageUp, size: 52),
          ),
        const SizedBox(height: GuardianSpace.lg),
        Text(
          widget.decoding
              ? strings.decodingImage
              : _hasCamera
              ? strings.qrFromGallery
              : strings.dropQrImage,
          textAlign: TextAlign.center,
          style: context.text.titleMedium,
        ),
        if (widget.onPaste != null)
          Padding(
            padding: const EdgeInsets.only(top: GuardianSpace.xs),
            child: Text(
              strings.pasteQrImageHint(defaultTargetPlatform),
              textAlign: TextAlign.center,
              style: context.text.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// Shows that something can be dropped here.
class _DashedBorder extends CustomPainter {
  const _DashedBorder({required this.color, required this.fill});

  final Color color;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(0.75),
      const Radius.circular(GuardianRadius.medium),
    );
    canvas.drawRRect(shape, Paint()..color = fill);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final line in (Path()..addRRect(shape)).computeMetrics()) {
      for (var start = 0.0; start < line.length; start += 11) {
        canvas.drawPath(line.extractPath(start, start + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.fill != fill;
}

/// What the camera has read, while it is switched off.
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
  Widget build(BuildContext context) => SecurityCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (content.isNotEmpty) ...[
          Text(strings.decodedContent, style: context.text.labelMedium),
          const SizedBox(height: GuardianSpace.sm),
          InsetPanel(
            child: SelectableText(
              content,
              minLines: 1,
              maxLines: 4,
              style: context.text.bodyMedium?.mono,
            ),
          ),
          const SizedBox(height: GuardianSpace.lg),
        ],
        SecondaryButton(
          onPressed: onScanAgain,
          icon: AppIcons.scanQrCode,
          label: strings.scanAnother,
        ),
      ],
    ),
  );
}
