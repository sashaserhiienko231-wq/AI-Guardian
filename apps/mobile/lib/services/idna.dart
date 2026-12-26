/// Conversion of international domain names (RFC 3490 and RFC 3492).
abstract final class Idna {
  static const _base = 36;
  static const _tMin = 1;
  static const _tMax = 26;
  static const _skew = 38;
  static const _damp = 700;
  static const _initialBias = 72;
  static const _initialN = 128;

  /// The ASCII form of [host], or null when a label is empty or too long.
  static String? toAscii(String host) {
    final labels = _fold(host).split('.');
    final encoded = <String>[];
    for (final label in labels) {
      if (label.isEmpty) return null;
      final ascii = label.runes.every((rune) => rune < 128)
          ? label
          : label.startsWith('xn--')
          ? null
          : 'xn--${_encode(label)}';
      if (ascii == null || ascii.length > 63) return null;
      encoded.add(ascii);
    }
    return encoded.join('.');
  }

  /// The Unicode form of [host], or null when a label is not valid Punycode.
  static String? toUnicode(String host) {
    final labels = <String>[];
    for (final label in host.split('.')) {
      if (!label.startsWith('xn--')) {
        labels.add(label);
        continue;
      }
      final decoded = _decode(label.substring(4));
      if (decoded == null || toAscii(decoded) != label) return null;
      labels.add(decoded);
    }
    return labels.join('.');
  }

  /// Case folding plus the compatibility forms that browsers accept as well.
  static String _fold(String host) => String.fromCharCodes(
    host.toLowerCase().runes.map(
      (rune) => switch (rune) {
        0x3002 || 0xff0e || 0xff61 => 0x2e,
        >= 0xff01 && <= 0xff5e => rune - 0xfee0,
        _ => rune,
      },
    ),
  ).toLowerCase().replaceAll('ß', 'ss').replaceAll('ς', 'σ');

  static int _adapt(int delta, int count, bool first) {
    var value = first ? delta ~/ _damp : delta ~/ 2;
    value += value ~/ count;
    var k = 0;
    while (value > ((_base - _tMin) * _tMax) ~/ 2) {
      value ~/= _base - _tMin;
      k += _base;
    }
    return k + (_base - _tMin + 1) * value ~/ (value + _skew);
  }

  static int _threshold(int k, int bias) => (k - bias).clamp(_tMin, _tMax);

  static String _digit(int value) =>
      String.fromCharCode(value < 26 ? value + 97 : value + 22);

  static String _encode(String label) {
    final input = label.runes.toList();
    final output = StringBuffer(
      String.fromCharCodes(input.where((rune) => rune < 128)),
    );
    final basic = output.length;
    var handled = basic;
    if (basic > 0) output.write('-');
    var n = _initialN;
    var delta = 0;
    var bias = _initialBias;
    while (handled < input.length) {
      final next = input
          .where((rune) => rune >= n)
          .reduce((a, b) => a < b ? a : b);
      delta += (next - n) * (handled + 1);
      n = next;
      for (final rune in input) {
        if (rune < n) delta++;
        if (rune != n) continue;
        var q = delta;
        for (var k = _base; ; k += _base) {
          final t = _threshold(k, bias);
          if (q < t) break;
          output.write(_digit(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
        }
        output.write(_digit(q));
        bias = _adapt(delta, handled + 1, handled == basic);
        delta = 0;
        handled++;
      }
      delta++;
      n++;
    }
    return output.toString();
  }

  static String? _decode(String input) {
    final split = input.lastIndexOf('-');
    final output = split > 0
        ? input.substring(0, split).codeUnits.toList()
        : <int>[];
    var n = _initialN;
    var i = 0;
    var bias = _initialBias;
    var index = split > 0 ? split + 1 : 0;
    while (index < input.length) {
      final previous = i;
      var weight = 1;
      for (var k = _base; ; k += _base) {
        if (index >= input.length) return null;
        final code = input.codeUnitAt(index++);
        final digit = code >= 97 && code <= 122
            ? code - 97
            : code >= 48 && code <= 57
            ? code - 22
            : -1;
        if (digit < 0) return null;
        i += digit * weight;
        if (i > 0x7fffffff) return null;
        final t = _threshold(k, bias);
        if (digit < t) break;
        weight *= _base - t;
      }
      bias = _adapt(i - previous, output.length + 1, previous == 0);
      n += i ~/ (output.length + 1);
      i %= output.length + 1;
      if (n > 0x10ffff) return null;
      output.insert(i++, n);
    }
    return String.fromCharCodes(output);
  }
}
