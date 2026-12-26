import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

/// What the server says about the connected mailbox.
class MailStatus {
  MailStatus(Map<String, dynamic> json)
    : configured = json['configured'] == true,
      missing = [for (final name in _list(json['missing'])) name.toString()],
      connected = json['connected'] == true,
      awaitsCode = json['confirm'] == true,
      active = json['access'] == 'active',
      email = json['email']?.toString() ?? '',
      autoCheck = json['auto_check'] == true,
      interval = _number(json['interval_minutes'], 15),
      intervals = [
        for (final item in _list(json['intervals']))
          if (item is num) item.round(),
      ],
      aiAvailable = json['ai_available'] == true,
      aiConsent = json['ai_consent'] == true,
      push = json['push'] == true,
      lastCheck = _time(json['last_check_at']),
      lastError = json['last_error']?.toString() ?? '',
      checked = _number(json['checked']),
      threats = _number(json['threats']),
      suspicious = _number(json['suspicious']) {
    if (json['configured'] is! bool || json['connected'] is! bool) {
      throw const FormatException('Not a mailbox state');
    }
  }

  /// Whether the server has the settings for the sign-in at Google.
  final bool configured;
  final List<String> missing;
  final bool connected;

  /// Google has agreed, and the number from the browser is still missing.
  final bool awaitsCode;

  /// False when Google no longer accepts the permission.
  final bool active;
  final String email;
  final bool autoCheck;
  final int interval;
  final List<int> intervals;
  final bool aiAvailable;
  final bool aiConsent;
  final bool push;
  final DateTime? lastCheck;
  final String lastError;
  final int checked;
  final int threats;
  final int suspicious;

  /// A server that sleeps between requests cannot check on time by itself.
  bool isDue(DateTime now) =>
      autoCheck &&
      active &&
      (lastCheck == null ||
          now.difference(lastCheck!) >= Duration(minutes: interval));
}

/// One suspicious message. Its text is stored nowhere.
class MailFinding {
  MailFinding(Map<String, dynamic> json)
    : id = json['id']! as String,
      sender = json['sender']?.toString() ?? '',
      subject = json['subject']?.toString() ?? '',
      domains = [for (final item in _list(json['links'])) item.toString()],
      codes = [for (final item in _list(json['indicators'])) item.toString()],
      score = _number(json['risk_score']),
      category = json['risk_category']?.toString() ?? '',
      received = _time(json['received_at']),
      found = _time(json['created_at']),
      report = switch (json['ai_report']) {
        final Map report => MailReport(Map<String, dynamic>.from(report)),
        _ => null,
      };

  static const threatScore = 40;

  final String id;
  final String sender;
  final String subject;

  /// Where the links lead.
  final List<String> domains;
  final List<String> codes;
  final int score;
  final String category;
  final DateTime? received;
  final DateTime? found;
  final MailReport? report;

  bool get isThreat => score >= threatScore;
}

/// The explanation by Gemini.
class MailReport {
  MailReport(Map<String, dynamic> json)
    : summary = json['summary']?.toString() ?? '',
      level = json['risk_level']?.toString() ?? '',
      signs = [for (final item in _list(json['signs'])) item.toString()],
      sender = json['sender_analysis']?.toString() ?? '',
      links = json['links_analysis']?.toString() ?? '',
      reasoning = json['reasoning']?.toString() ?? '',
      recommendations = [
        for (final item in _list(json['recommendations'])) item.toString(),
      ],
      model = json['model']?.toString() ?? '';

  final String summary;
  final String level;
  final List<String> signs;
  final String sender;
  final String links;
  final String reasoning;
  final List<String> recommendations;
  final String model;
}

List<dynamic> _list(Object? value) => value is List ? value : const [];
int _number(Object? value, [int fallback = 0]) =>
    value is num ? value.round() : fallback;
DateTime? _time(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toLocal();

/// Tells the person about new threats, also while the application is closed.
abstract interface class MailNotifier {
  Future<bool> requestPermission();
  Future<void> show({required List<MailFinding> threats, required bool uk});

  /// Starts or ends the regular check in the background, where it exists.
  Future<void> schedule({required bool enabled, required int minutes});
}

const mailNotificationsKey = 'mail_notifications';
const _seenKey = 'mail_seen_until';
const mailCheckTimeout = Duration(minutes: 3);

Future<List<MailFinding>> loadFindings(ApiClient api) async => [
  for (final item in _list(
    (await api.getMap('/api/v1/mail/findings?limit=100'))['items'],
  ))
    MailFinding(Map<String, dynamic>.from(item as Map)),
];

/// Remembers which findings the person has seen, and returns the new threats.
Future<List<MailFinding>> takeNewThreats(
  SharedPreferences preferences,
  List<MailFinding> findings,
) async {
  // The background check runs apart from the application and writes here too.
  await preferences.reload();
  final seen = preferences.getInt(_seenKey) ?? 0;
  int time(MailFinding item) => item.found?.millisecondsSinceEpoch ?? 0;
  final latest = findings.fold(seen, (latest, item) {
    final found = time(item);
    return found > latest ? found : latest;
  });
  if (latest > seen) await preferences.setInt(_seenKey, latest);
  return [
    for (final item in findings)
      if (item.isThreat && time(item) > seen) item,
  ];
}

/// One regular check: asks the server to look when it is time, then reports.
Future<({MailStatus status, List<MailFinding> findings})> syncMail({
  required ApiClient api,
  required SharedPreferences preferences,
  required MailNotifier notifier,
  required bool uk,
}) async {
  var status = MailStatus(await api.getMap('/api/v1/mail/status'));
  if (!status.connected) return (status: status, findings: <MailFinding>[]);
  if (status.isDue(DateTime.now())) {
    status = MailStatus(
      await api.post('/api/v1/mail/check', const {}, timeout: mailCheckTimeout),
    );
  }
  final findings = await loadFindings(api);
  final threats = await takeNewThreats(preferences, findings);
  if (threats.isNotEmpty &&
      status.autoCheck &&
      (preferences.getBool(mailNotificationsKey) ?? false)) {
    await notifier.show(threats: threats, uk: uk);
  }
  return (status: status, findings: findings);
}
