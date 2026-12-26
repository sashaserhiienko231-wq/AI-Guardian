import 'package:ai_guardian/services/idna.dart';
import 'package:ai_guardian/services/security_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Expected verdicts are produced by the backend. Refresh them with
/// `python tests/test_shared_data.py` in the `backend` directory.
void main() {
  final fixture = readJson('test/fixtures/engine_verdicts.json');

  Map<String, dynamic> outcome(Verdict Function() analyze) {
    try {
      final verdict = analyze();
      return {
        'score': verdict.score,
        'category': verdict.category,
        'codes': verdict.codes,
        'actions': verdict.actions,
        'target': verdict.target,
        'reason': ?verdict.reasonCode,
      };
    } on UrlValidationException catch (error) {
      return {'error': error.code};
    } on FormatException {
      return {'error': 'INVALID'};
    }
  }

  group('verdicts match the backend', () {
    for (final item in fixture['urls'] as List) {
      final input = item['input'] as String;
      test('link "$input"', () {
        expect(outcome(() => engine.analyzeUrl(input)), item['expected']);
        final estimate = engine.estimate(input);
        final model = item['model'];
        expect(estimate?.evaluated, model?['evaluated']);
        if (model != null) {
          expect(
            estimate!.phishingProbability,
            closeTo(model['phishing'] as num, 0.00001),
          );
        }
      });
    }
    for (final (index, item) in (fixture['emails'] as List).indexed) {
      test('message $index "${item['subject']}"', () {
        expect(engine.extractLinks(item['body'] as String), item['links']);
        expect(
          outcome(
            () => engine.analyzeEmail(
              subject: item['subject'] as String,
              body: item['body'] as String,
              sender: item['sender'] as String,
              headers: (item['headers'] as Map).cast<String, String>(),
            ),
          ),
          item['expected'],
        );
      });
    }
    for (final item in fixture['qr'] as List) {
      test('QR "${item['input']}"', () {
        expect(
          outcome(() => engine.analyzeQr(item['input'] as String)),
          item['expected'],
        );
      });
    }
  });

  test('the largest message is checked in reasonable time', () {
    for (final body in [
      [for (var i = 0; i < 13000; i++) '${i.toRadixString(16)}.com'].join(' '),
      for (final part in ['a', 'a.', 'a-', 'a..a', 'a@a.', 'a.b@', '-'])
        part * (100000 ~/ part.length),
    ]) {
      final watch = Stopwatch()..start();
      engine.analyzeEmail(body: '$body paypa1.com', sender: 'a@example.com');
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    }
  });

  test('every rule text is available in both languages', () {
    for (final code in ['NO_TLS', 'BRAND_IMPERSONATION', 'NON_URL_CONTENT']) {
      for (final ukrainian in [true, false]) {
        expect(engine.indicatorTitle(code, ukrainian: ukrainian), isNotEmpty);
        expect(
          engine.indicatorExplanation(code, ukrainian: ukrainian),
          isNotEmpty,
        );
      }
    }
    expect(engine.indicatorTitle('NOT_A_CODE', ukrainian: true), isNull);
  });

  test('raw headers are parsed with folded lines', () {
    final headers = SecurityEngine.parseHeaders(
      'Authentication-Results: mx.example.com;\n spf=pass;\n\tdmarc=fail\n'
      'Reply-To: x@one.com\nReceived: from private-host\nnot a header\n',
    );
    expect(headers, isNot(contains('Received')));
    expect(headers['Authentication-Results'], contains('dmarc=fail'));
    expect(headers['Reply-To'], 'x@one.com');
    expect(
      engine.analyzeEmail(body: 'Hi', headers: headers).codes,
      contains('DMARC_FAIL'),
    );
  });

  test('international names survive a round trip', () {
    for (final host in ['приклад.укр', 'münchen.de', 'раураl.com', '例え.テスト']) {
      final ascii = Idna.toAscii(host)!;
      expect(ascii, contains('xn--'));
      expect(Idna.toUnicode(ascii), host);
    }
    expect(Idna.toUnicode('xn--99999999999.com'), isNull);
  });
}
