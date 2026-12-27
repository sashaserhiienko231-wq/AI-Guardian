import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:zxing2/qrcode.dart';

/// Finds a QR code in a picture, on every platform and without a plugin.
abstract final class QrImage {
  static const _channel = MethodChannel('ai_guardian/clipboard');
  static const _maximumSide = 1600;

  /// Returns the text of the code or null when there is none. Throws when the
  /// data is not a picture.
  static Future<String?> decode(Uint8List data) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(data);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    // Large photos are scaled down: decoding stays fast and the code is still
    // many pixels wide.
    final largest = math.max(descriptor.width, descriptor.height);
    final scale = math.min(1.0, _maximumSide / largest);
    final codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (descriptor.width * scale).round()),
      targetHeight: math.max(1, (descriptor.height * scale).round()),
    );
    final image = (await codec.getNextFrame()).image;
    final pixels = await image.toByteData();
    final request = (
      width: image.width,
      height: image.height,
      rgba: pixels!.buffer.asUint8List(),
    );
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    return compute(_read, request);
  }

  /// The picture in the clipboard of a computer as a file, or null.
  static Future<Uint8List?> fromClipboard() =>
      _channel.invokeMethod<Uint8List>('readImage');

  static String? _read(({int width, int height, Uint8List rgba}) request) {
    final (:width, :height, :rgba) = request;
    // Colours are premultiplied; transparent areas count as white paper.
    final pixels = Int32List(width * height);
    for (var i = 0; i < pixels.length; i++) {
      final alpha = rgba[i * 4 + 3];
      int blend(int offset) =>
          math.min(255, rgba[i * 4 + offset] + 255 - alpha);
      pixels[i] = blend(0) << 16 | blend(1) << 8 | blend(2);
    }
    // Every isolate has its own state of the package; a browser has only one.
    for (final charset in CharacterSetECI.all) {
      if (charset.encoding is _UnsignedBytes) break;
      charset.encoding = _UnsignedBytes(charset.encoding);
    }
    final source = RGBLuminanceSource(width, height, pixels);
    final hints = DecodeHints()..put(DecodeHintType.tryHarder);
    for (final candidate in [source, source.invert()]) {
      for (final binarizer in [
        HybridBinarizer(candidate),
        GlobalHistogramBinarizer(candidate),
      ]) {
        try {
          final text = QRCodeReader()
              .decode(BinaryBitmap(binarizer), hints: hints)
              .text;
          if (text.trim().isNotEmpty) return text;
        } on ReaderException {
          continue;
        }
      }
    }
    return null;
  }
}

/// zxing2 hands signed bytes to the text decoders, which turns every letter
/// outside of ASCII into a replacement character. A look-alike letter in an
/// address must reach the checks unchanged.
class _UnsignedBytes extends Encoding {
  _UnsignedBytes(this._inner);

  final Encoding _inner;

  @override
  String decode(List<int> encoded) =>
      _inner.decode(Uint8List.fromList(encoded));

  @override
  Converter<List<int>, String> get decoder => _inner.decoder;

  @override
  Converter<String, List<int>> get encoder => _inner.encoder;

  @override
  String get name => _inner.name;
}
