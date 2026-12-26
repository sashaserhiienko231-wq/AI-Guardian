import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'scan_report.dart';

/// Filters shared by the device history and the server history.
class HistoryQuery {
  const HistoryQuery({
    this.page = 1,
    this.kind,
    this.level,
    this.period,
    this.sort = 'newest',
    this.search = '',
  });

  static const pageSize = 20;
  static const periods = {'day': 1, 'week': 7, 'month': 30};

  final int page;
  final ScanKind? kind;
  final RiskLevel? level;
  final String? period;
  final String sort;
  final String search;

  bool get isFiltered =>
      kind != null || level != null || period != null || search.isNotEmpty;

  Map<String, String> toParameters() => {
    'page': '$page',
    'limit': '$pageSize',
    'sort': sort,
    'scan_type': ?kind?.name,
    'level': ?level?.name,
    'period': ?period,
    if (search.isNotEmpty) 'q': search,
  };
}

class HistoryPageData {
  const HistoryPageData(this.items, this.total);

  factory HistoryPageData.fromServer(Map<String, dynamic> json) {
    final items = json['items'];
    final total = json['total'];
    if (items is! List || total is! num) {
      throw const FormatException('The server returned no history');
    }
    return HistoryPageData([
      for (final item in items)
        HistoryEntry.fromJson(Map<String, dynamic>.from(item as Map)),
    ], total.round());
  }

  final List<HistoryEntry> items;
  final int total;
}

/// Checks made on this device, stored in one JSON file.
///
/// The file is replaced through a temporary copy, so a crash or a power loss
/// while saving cannot leave a half-written history behind.
class DeviceHistory extends ChangeNotifier {
  DeviceHistory._(this._file, this._entries);

  /// History that lives only as long as the application, for tests and web.
  DeviceHistory.inMemory([List<HistoryEntry> entries = const []])
    : this._(null, [...entries]);

  static const maximumEntries = 1000;

  static Future<DeviceHistory> open(Directory directory) async {
    final file = File('${directory.path}${Platform.pathSeparator}history.json');
    final entries = <HistoryEntry>[];
    if (await file.exists()) {
      try {
        final json = jsonDecode(await file.readAsString());
        for (final item in (json as Map<String, dynamic>)['scans'] as List) {
          entries.add(HistoryEntry.fromJson(item as Map<String, dynamic>));
        }
      } on Object catch (error, stack) {
        // Keep the unreadable file for inspection and start a new history.
        await file.rename('${file.path}.damaged');
        entries.clear();
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'AI Guardian',
            context: ErrorDescription('while reading the device history'),
          ),
        );
      }
    }
    entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return DeviceHistory._(file, entries);
  }

  final File? _file;
  final List<HistoryEntry> _entries;
  Future<void> _writing = Future.value();

  int get length => _entries.length;

  /// Everything that is saved, the newest first.
  List<HistoryEntry> get entries => List.unmodifiable(_entries);
  ScanStatistics get statistics => ScanStatistics.of(_entries);
  List<HistoryEntry> recent(int count, {ScanKind? kind, RiskLevel? level}) =>
      _entries
          .where(
            (entry) =>
                (kind == null || entry.kind == kind) &&
                (level == null || entry.level == level),
          )
          .take(count)
          .toList(growable: false);

  Future<void> add(ScanReport report) {
    _entries.insert(
      0,
      HistoryEntry(
        id: _newId(),
        kind: report.kind,
        score: report.score,
        category: report.category,
        findings: report.findings,
        target: report.target,
        createdAt: DateTime.now(),
      ),
    );
    if (_entries.length > maximumEntries) {
      _entries.removeRange(maximumEntries, _entries.length);
    }
    return _changed();
  }

  Future<void> remove(String id) {
    _entries.removeWhere((entry) => entry.id == id);
    return _changed();
  }

  Future<void> clear() {
    _entries.clear();
    return _changed();
  }

  /// Deletes checks older than [days]; `0` keeps everything.
  Future<void> deleteOlderThan(int days) {
    if (days <= 0) return Future.value();
    final limit = DateTime.now().subtract(Duration(days: days));
    final before = _entries.length;
    _entries.removeWhere((entry) => entry.createdAt.isBefore(limit));
    return _entries.length == before ? Future.value() : _changed();
  }

  HistoryPageData find(HistoryQuery query) {
    final days = HistoryQuery.periods[query.period];
    final since = days == null
        ? null
        : DateTime.now().subtract(Duration(days: days));
    final needle = query.search.toLowerCase();
    final matches = _entries
        .where(
          (entry) =>
              (query.kind == null || entry.kind == query.kind) &&
              (query.level == null || entry.level == query.level) &&
              (since == null || entry.createdAt.isAfter(since)) &&
              (needle.isEmpty || entry.target.toLowerCase().contains(needle)),
        )
        .toList();
    int newest(HistoryEntry a, HistoryEntry b) =>
        b.createdAt.compareTo(a.createdAt);
    matches.sort(
      (a, b) => switch (query.sort) {
        'oldest' => newest(b, a),
        'risk_high' when a.score != b.score => b.score.compareTo(a.score),
        'risk_low' when a.score != b.score => a.score.compareTo(b.score),
        _ => newest(a, b),
      },
    );
    return HistoryPageData(
      matches
          .skip((query.page - 1) * HistoryQuery.pageSize)
          .take(HistoryQuery.pageSize)
          .toList(growable: false),
      matches.length,
    );
  }

  String toCsv() {
    String cell(Object value) {
      var text = value.toString();
      // A leading formula character would run in a spreadsheet.
      if (text.startsWith(RegExp(r'[=+\-@\t\r]'))) text = "'$text";
      return '"${text.replaceAll('"', '""')}"';
    }

    return [
      'created_at,scan_type,target,risk_score,risk_category,indicators',
      for (final entry in _entries)
        [
          entry.createdAt.toUtc().toIso8601String(),
          entry.kind.name,
          entry.target,
          entry.score,
          entry.category,
          entry.findings.map((finding) => finding.code).join(' '),
        ].map(cell).join(','),
    ].join('\r\n');
  }

  Future<void> _changed() {
    notifyListeners();
    final file = _file;
    if (file == null) return Future.value();
    // Writes are queued so that two quick checks cannot overlap.
    return _writing = _writing.catchError((_) {}).then((_) async {
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          'version': 1,
          'scans': [for (final entry in _entries) entry.toJson()],
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    });
  }

  static String _newId() {
    final random = Random.secure();
    return [
      DateTime.now().microsecondsSinceEpoch.toRadixString(16),
      for (var i = 0; i < 2; i++)
        // Not 1 << 32: in a browser that is 0.
        random.nextInt(0x100000000).toRadixString(16).padLeft(8, '0'),
    ].join('-');
  }
}
