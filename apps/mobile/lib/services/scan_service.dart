import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'device_history.dart';
import 'scan_report.dart';
import 'security_engine.dart';

/// Runs a check with the configured server and falls back to the device.
///
/// The offline rules always run first: they validate the input, and their
/// verdict is ready when the server cannot be reached.
class ScanService {
  const ScanService({
    required this.engine,
    required this.api,
    required this.history,
  });

  final SecurityEngine engine;
  final ApiClient api;
  final DeviceHistory history;

  Future<ScanReport> scanUrl(String url) => _run(
    ScanKind.url,
    '/api/v1/scanner/url',
    {'url': url.trim()},
    (problem) => ScanReport.fromVerdict(
      ScanKind.url,
      engine.analyzeUrl(url),
      estimate: engine.estimate(url),
      serverProblem: problem,
    ),
  );

  Future<ScanReport> scanEmail({
    required String sender,
    required String subject,
    required String body,
    Map<String, String> headers = const {},
  }) => _run(
    ScanKind.email,
    '/api/v1/scanner/email',
    {
      'sender': sender,
      'subject': subject,
      'body': body,
      if (headers.isNotEmpty) 'headers': headers,
    },
    (problem) => ScanReport.fromVerdict(
      ScanKind.email,
      engine.analyzeEmail(
        sender: sender,
        subject: subject,
        body: body,
        headers: headers,
      ),
      serverProblem: problem,
    ),
  );

  Future<ScanReport> scanQr(String content) => _run(
    ScanKind.qr,
    '/api/v1/scanner/qr',
    {'content': content},
    (problem) => ScanReport.fromVerdict(
      ScanKind.qr,
      engine.analyzeQr(content),
      serverProblem: problem,
    ),
  );

  Future<ScanReport> _run(
    ScanKind kind,
    String path,
    Map<String, dynamic> body,
    ScanReport Function(Object? problem) analyzeOnDevice,
  ) async {
    var report = analyzeOnDevice(null);
    if (api.isConfigured) {
      try {
        report = ScanReport.fromServer(kind, await api.post(path, body));
      } on DioException catch (error) {
        final data = error.response?.data;
        if (error.response?.statusCode == 422 && data is Map) {
          final code = data['code'];
          if (code is String) throw UrlValidationException(code);
        }
        report = analyzeOnDevice(error);
      } on FormatException catch (error) {
        report = analyzeOnDevice(error);
      }
    }
    try {
      await history.add(report);
    } on Object catch (error, stack) {
      // A failure to save must not hide the verdict from the person.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'AI Guardian',
          context: ErrorDescription('while saving the history'),
        ),
      );
    }
    return report;
  }
}
