import 'security_engine.dart';

enum ScanKind { url, email, qr }

/// Which engine produced a result.
enum ScanEngine { device, server }

/// Risk level shared by results, history filters and statistics.
///
/// The borders match `level` in the backend history service.
enum RiskLevel {
  unknown,
  low,
  elevated,
  high;

  static RiskLevel of(String category, int score) =>
      switch (category.toUpperCase()) {
        'UNKNOWN' || '' => unknown,
        _ when score >= 40 => high,
        _ when score >= 20 => elevated,
        _ => low,
      };
}

/// One detected sign. [title] and [explanation] come from the server and are
/// only used for codes that this version of the application does not know.
class Finding {
  const Finding(this.code, {this.title, this.explanation});

  final String code;
  final String? title;
  final String? explanation;
}

/// A finished check, from either engine.
class ScanReport {
  const ScanReport({
    required this.kind,
    required this.score,
    required this.category,
    required this.findings,
    required this.actionCodes,
    required this.target,
    required this.engine,
    this.serverActions = const [],
    this.checks = const {},
    this.estimate,
    this.reasonCode,
    this.serverProblem,
  });

  factory ScanReport.fromVerdict(
    ScanKind kind,
    Verdict verdict, {
    ModelEstimate? estimate,
    Object? serverProblem,
  }) => ScanReport(
    kind: kind,
    score: verdict.score,
    category: verdict.category,
    findings: [for (final code in verdict.codes) Finding(code)],
    actionCodes: verdict.actions,
    target: verdict.target,
    engine: ScanEngine.device,
    estimate: estimate,
    reasonCode: verdict.reasonCode,
    serverProblem: serverProblem,
  );

  /// Throws a [FormatException] when the server answer is incomplete, so a
  /// broken answer is never shown as a verdict.
  factory ScanReport.fromServer(ScanKind kind, Map<String, dynamic> json) {
    final score = json['risk_score'];
    final category = json['risk_category'];
    if (score is! num || category is! String) {
      throw const FormatException('The server returned an incomplete verdict');
    }
    final titles = _maps(json['indicators']);
    final explanations = _strings(json['explanations']);
    final prediction = json['ml_prediction'];
    return ScanReport(
      kind: kind,
      score: score.round().clamp(0, 100),
      category: category,
      findings: [
        for (final (index, item) in titles.indexed)
          Finding(
            item['code']?.toString() ?? '',
            title: item['title']?.toString(),
            explanation: explanations.elementAtOrNull(index),
          ),
      ],
      actionCodes: _strings(json['action_codes']),
      serverActions: _strings(json['recommended_actions']),
      target: json['target']?.toString() ?? '',
      engine: ScanEngine.server,
      checks: {
        if (json['checks'] case final Map<dynamic, dynamic> checks)
          for (final entry in checks.entries)
            entry.key.toString(): entry.value.toString(),
      },
      estimate: prediction is Map && prediction['phishing_probability'] is num
          ? ModelEstimate(
              evaluated: prediction['evaluated_url']?.toString() ?? '',
              phishingProbability: (prediction['phishing_probability'] as num)
                  .toDouble(),
            )
          : null,
      reasonCode: json['reason_code']?.toString(),
    );
  }

  final ScanKind kind;
  final int score;
  final String category;
  final List<Finding> findings;
  final List<String> actionCodes;
  final List<String> serverActions;
  final String target;
  final ScanEngine engine;

  /// State of each server source, for example `safe_browsing: clean`.
  final Map<String, String> checks;
  final ModelEstimate? estimate;
  final String? reasonCode;

  /// Why the configured server did not take part in this check.
  final Object? serverProblem;

  RiskLevel get level => RiskLevel.of(category, score);
}

/// A saved check. Neither the full address nor message text is stored.
class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.kind,
    required this.score,
    required this.category,
    required this.findings,
    required this.target,
    required this.createdAt,
    this.summary = '',
  });

  factory HistoryEntry.fromJson(Map<String, dynamic> json) {
    final created = DateTime.tryParse(json['created_at']?.toString() ?? '');
    final id = json['id']?.toString() ?? '';
    final score = json['risk_score'];
    if (created == null || id.isEmpty || score is! num) {
      throw const FormatException('Incomplete history entry');
    }
    return HistoryEntry(
      id: id,
      kind: ScanKind.values.asNameMap()[json['scan_type']] ?? ScanKind.url,
      score: score.round().clamp(0, 100),
      category: json['risk_category']?.toString() ?? 'UNKNOWN',
      findings: [
        for (final item in _maps(json['indicators']))
          Finding(
            item['code']?.toString() ?? '',
            title: item['title']?.toString(),
          ),
      ],
      target: json['target']?.toString() ?? '',
      createdAt: created.toLocal(),
      summary: json['summary']?.toString() ?? '',
    );
  }

  final String id;
  final ScanKind kind;
  final int score;
  final String category;
  final List<Finding> findings;
  final String target;
  final DateTime createdAt;
  final String summary;

  RiskLevel get level => RiskLevel.of(category, score);

  Map<String, dynamic> toJson() => {
    'id': id,
    'scan_type': kind.name,
    'risk_score': score,
    'risk_category': category,
    'indicators': [
      for (final finding in findings)
        {'code': finding.code, 'title': ?finding.title},
    ],
    'target': target,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

/// Number of checks on one calendar day.
typedef DayActivity = ({DateTime date, int total, int threats});

/// Totals for the dashboard, computed from saved checks.
class ScanStatistics {
  const ScanStatistics({
    required this.total,
    required this.threats,
    required this.elevated,
    required this.low,
    required this.unknown,
    required this.links,
    required this.messages,
    required this.activity,
  });

  factory ScanStatistics.of(Iterable<HistoryEntry> entries, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final days = {
      for (var back = 6; back >= 0; back--)
        DateTime(today.year, today.month, today.day - back): (0, 0),
    };
    final levels = <RiskLevel, int>{};
    var links = 0;
    var messages = 0;
    for (final entry in entries) {
      levels.update(entry.level, (count) => count + 1, ifAbsent: () => 1);
      if (entry.kind == ScanKind.url) links++;
      if (entry.kind == ScanKind.email) messages++;
      final created = entry.createdAt;
      final day = DateTime(created.year, created.month, created.day);
      if (days[day] case (final total, final threats)) {
        days[day] = (
          total + 1,
          threats + (entry.level == RiskLevel.high ? 1 : 0),
        );
      }
    }
    return ScanStatistics(
      total: entries.length,
      threats: levels[RiskLevel.high] ?? 0,
      elevated: levels[RiskLevel.elevated] ?? 0,
      low: levels[RiskLevel.low] ?? 0,
      unknown: levels[RiskLevel.unknown] ?? 0,
      links: links,
      messages: messages,
      activity: [
        for (final MapEntry(:key, value: (total, threats)) in days.entries)
          (date: key, total: total, threats: threats),
      ],
    );
  }

  factory ScanStatistics.fromServer(Map<String, dynamic> json) {
    int number(String key) => json[key] is num ? (json[key] as num).round() : 0;
    final total = json['total_scans'];
    if (total is! num) {
      throw const FormatException('The server returned no statistics');
    }
    final threats = number('threats_detected');
    return ScanStatistics(
      total: total.round(),
      threats: threats,
      elevated: json['elevated_scans'] is num
          ? number('elevated_scans')
          : (number('suspicious_scans') - threats).clamp(0, 1 << 30),
      low: number('safe_scans'),
      unknown: number('unknown_scans'),
      links: number('links_checked'),
      messages: number('messages_checked'),
      activity: [
        for (final day in _maps(json['activity']))
          if (DateTime.tryParse(day['date']?.toString() ?? '') case final date?)
            (
              date: date,
              total: (day['total'] as num? ?? 0).round(),
              threats: (day['threats'] as num? ?? 0).round(),
            ),
      ],
    );
  }

  final int total;
  final int threats;
  final int elevated;
  final int low;
  final int unknown;
  final int links;
  final int messages;

  /// The last seven days, oldest first.
  final List<DayActivity> activity;

  /// Share of checks without a high risk; null until something was checked.
  int? get score => total == 0 ? null : 100 - (threats * 100 / total).round();
}

List<Map<dynamic, dynamic>> _maps(Object? value) => value is List
    ? value.whereType<Map<dynamic, dynamic>>().toList()
    : const [];

List<String> _strings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];
