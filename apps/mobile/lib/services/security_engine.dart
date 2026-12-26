import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'idna.dart';

/// An address that cannot be analysed. The [code] matches the backend.
class UrlValidationException implements Exception {
  const UrlValidationException(this.code);

  final String code;

  @override
  String toString() => 'UrlValidationException($code)';
}

/// Outcome of the offline rules.
class Verdict {
  const Verdict({
    required this.score,
    required this.category,
    required this.codes,
    required this.actions,
    required this.target,
    this.reasonCode,
  });

  final int score;
  final String category;
  final List<String> codes;
  final List<String> actions;

  /// Host or content kind. Never the full address or the message text.
  final String target;
  final String? reasonCode;
}

/// Probability estimate of the bundled URL model.
class ModelEstimate {
  const ModelEstimate({
    required this.evaluated,
    required this.phishingProbability,
  });

  final String evaluated;
  final double phishingProbability;
}

/// Offline analysis of links, messages and QR content.
///
/// This is a port of `backend/app/services/security.py`. Both sides read the
/// same rule file, and `test/security_engine_test.dart` compares every verdict
/// with the ones produced by the backend.
class SecurityEngine {
  SecurityEngine({
    required Map<String, dynamic> rules,
    required Map<String, dynamic> model,
  }) : _rules = rules,
       _model = _UrlModel(model);

  static Future<SecurityEngine> load(AssetBundle bundle) async {
    final files = await Future.wait([
      bundle.loadString('assets/data/security_rules.json'),
      bundle.loadString('assets/data/url_model.json'),
    ]);
    return SecurityEngine(
      rules: jsonDecode(files[0]) as Map<String, dynamic>,
      model: jsonDecode(files[1]) as Map<String, dynamic>,
    );
  }

  static const _wordCharacters = 'a-z0-9_а-яіїєґё';
  static const _homoglyphs = {
    '0': 'o',
    '1': 'l',
    '3': 'e',
    '4': 'a',
    '5': 's',
    '7': 't',
    '8': 'b',
  };

  /// Letters of any script, digits, "_" and "-", as in the Python copy.
  static const _name = r'0-9A-Za-z_\u00c0-\u1fff\u2c00-\u2dff\u3040-\ud7ff-';
  static final _fullLink = RegExp(
    r'''https?://[^\s<>"']+''',
    caseSensitive: false,
  );
  static final _link = RegExp(
    '(?<link>https?://[^\\s<>"\']+)'
    // An e-mail address is recognised only to skip it.
    '|(?<![$_name.+])[$_name.+]+@[$_name]+(?:\\.[$_name]+)+'
    '(?![$_name/]|\\.[$_name])'
    '|(?<![$_name/\\\\])(?<name>[$_name]+(?:\\.[$_name]+)+)'
    '(?<rest>(?::[0-9]+)?(?:[/?#][^\\s<>"\']*)?)',
    caseSensitive: false,
  );
  static final _nextSentence = RegExp(
    r'(?:\.[^.A-Z]+\.[A-Z]|\.[^.]+\.[^\x00-\x7f])[^.]*$',
  );

  final Map<String, dynamic> _rules;
  final _UrlModel _model;

  late final Map<String, dynamic> _indicators = _map(_rules['indicators']);
  late final Map<String, dynamic> _actionTexts = _map(_rules['actions']);
  late final Map<String, dynamic> _errors = _map(_rules['errors']);
  late final Map<String, dynamic> _url = _map(_rules['url']);
  late final Map<String, dynamic> _email = _map(_rules['email']);
  late final Map<String, dynamic> _qr = _map(_rules['qr']);
  late final Map<String, dynamic> _brands = _map(_url['brands']);
  late final Map<String, dynamic> _confusables = _map(_url['confusables']);
  late final List<String> _executables = _list(_url['executable_extensions']);
  late final List<String> _exceptions = _list(_url['lookalike_exceptions']);
  late final Set<String> _fileExtensions = _list(
    _url['file_extensions'],
  ).toSet();
  late final Set<String> _topLevelDomains = _list(
    _url['top_level_domains'],
  ).toSet();
  late final Set<String> _affixes = _list(_url['brand_affixes']).toSet();
  late final Set<String> _secondLevel = _list(
    _url['second_level_labels'],
  ).toSet();

  static Map<String, dynamic> _map(Object? value) =>
      value! as Map<String, dynamic>;
  static List<String> _list(Object? value) => (value! as List).cast<String>();

  String get version => _rules['version'] as String;

  // --- Localised texts ------------------------------------------------------

  String? indicatorTitle(String code, {required bool ukrainian}) =>
      _localized(_indicators[code]?['title'], ukrainian);
  String? indicatorExplanation(String code, {required bool ukrainian}) =>
      _localized(_indicators[code]?['explanation'], ukrainian);
  String? actionText(String code, {required bool ukrainian}) =>
      _localized(_actionTexts[code], ukrainian);
  String? errorText(String code, {required bool ukrainian}) =>
      _localized(_errors[code], ukrainian);

  static String? _localized(Object? entry, bool ukrainian) =>
      entry is Map ? entry[ukrainian ? 'uk' : 'en'] as String? : null;

  // --- Links ----------------------------------------------------------------

  Verdict analyzeUrl(String raw) {
    final text = raw.trim();
    final url = SplitUrl.parse(text);
    final host = _validate(url);
    final findings = <String>{};
    final official = _isOfficial(host);
    final userContent = _isUserContent(host);
    final isIp = _publicIp(url.host) != null;

    if (url.hasUserInfo) findings.add('USERINFO_DECEPTION');
    if (url.scheme == 'http') findings.add('NO_TLS');
    if (isIp) findings.add('IP_HOST');
    if (url.host.runes.any((rune) => rune > 127)) {
      findings.add('UNICODE_DOMAIN');
    } else if (url.host.contains('xn--')) {
      findings.add('PUNYCODE');
    }
    if (_list(_url['shorteners']).contains(host)) findings.add('SHORTENER');
    if (!isIp) {
      final labels = host.split('.');
      if (labels.length > 5) findings.add('EXCESSIVE_SUBDOMAINS');
      if (_list(_url['risky_tlds']).contains(labels.last)) {
        findings.add('RISKY_TLD');
      }
      if (!official && !userContent) {
        final tokens = labels
            .take(labels.length - 1)
            .expand((label) => label.split('-'));
        if (tokens.any(_list(_url['keywords']).contains)) {
          findings.add('SUSPICIOUS_KEYWORD');
        }
        if (_imitatesBrand(host)) findings.add('BRAND_IMPERSONATION');
      }
    }
    if (userContent) findings.add('USER_CONTENT_HOST');
    if (url.authority.contains('%40')) findings.add('ENCODED_AT');
    if (RegExp(
      r'[?&][^=&#]{1,40}=https?(?::|%3a)',
      caseSensitive: false,
    ).hasMatch(text)) {
      findings.add('REDIRECT_PARAM');
    }
    final filename = _decodeAscii(url.path).toLowerCase().split('/').last;
    if (filename.contains('.') &&
        _executables.contains(filename.split('.').last)) {
      findings.add('DANGEROUS_FILE');
    }

    final score = _score(findings);
    final trusted = official && !userContent && findings.isEmpty;
    final category = _category(score, trusted: trusted);
    return _verdict(findings, category, [
      if (score >= 40) ...[
        'DO_NOT_OPEN',
        'TYPE_ADDRESS',
        'NO_SECRETS',
      ] else if (category == 'Safe')
        'NO_SECRETS'
      else ...[
        if (findings.isEmpty) 'NO_SIGNS_NOT_PROOF',
        'VERIFY_SOURCE',
        'NO_SECRETS',
      ],
      if (url.scheme == 'http') 'PREFER_HTTPS',
    ], host);
  }

  /// Model estimate for the site address, or null when it does not apply.
  ModelEstimate? estimate(String raw) {
    try {
      final url = SplitUrl.parse(raw.trim());
      _validate(url);
      if (url.hasUserInfo) return null;
      return _model.estimate(url);
    } on UrlValidationException {
      return null;
    }
  }

  // --- Links inside a text --------------------------------------------------

  bool _isTopLevelDomain(String label) =>
      _topLevelDomains.contains(label) ||
      label.startsWith('xn--') &&
          _topLevelDomains.contains(Idna.toUnicode(label));

  /// Turns a dotted name into a link; null for a file name or a word.
  String? _completeLink(String name, String rest) {
    if (RegExp(r'^[0-9]{1,3}(?:\.[0-9]{1,3}){3}$').hasMatch(name)) {
      // Without a page this is as likely a version number or a network mask.
      return rest.startsWith(RegExp(r'(?::[0-9]+)?/[A-Za-z]'))
          ? 'https://$name$rest'
          : null;
    }
    final labels = name.replaceFirst(RegExp('^[-_.]+'), '').split('.');
    final isFile =
        _fileExtensions.contains(labels.last.toLowerCase()) &&
        labels.first.toLowerCase() != 'www';
    if (isFile && !rest.startsWith(RegExp(r'(?::[0-9]+)?/'))) return null;
    // "shop.com.Pay now": the space after the full stop is missing.
    if (!_isTopLevelDomain(labels.last.toLowerCase()) &&
        _nextSentence.hasMatch(name)) {
      labels.removeLast();
      rest = '';
    }
    if (labels.length < 2 || !_isTopLevelDomain(labels.last.toLowerCase())) {
      return null;
    }
    return 'https://${labels.join('.')}$rest';
  }

  /// Every different link in a text, also without `https://` as in most SMS.
  List<String> extractLinks(String text) {
    final links = <String>{};
    for (final match in _link.allMatches(text)) {
      final name = match.namedGroup('name');
      final link = name == null
          ? match.namedGroup('link')
          : _completeLink(name, match.namedGroup('rest')!);
      if (link != null) {
        links.add(link.replaceFirst(RegExp(r'[.,;:!?)\]}]+$'), ''));
      }
    }
    return links.toList();
  }

  List<(int, String)> _scoreLinks(List<String> links, Set<String> findings) {
    final scored = links.map(_scoreLink).toList();
    final worst = scored.fold(0, (worst, item) => math.max(worst, item.$1));
    if (worst >= 40) {
      findings.add('DANGEROUS_LINK');
    } else if (worst >= 20) {
      findings.add('SUSPICIOUS_LINK');
    }
    return scored;
  }

  // --- Messages -------------------------------------------------------------

  /// The name or the domain claims a brand that the address does not belong to.
  bool _imitatesSender(String displayName, String domain) {
    for (final MapEntry(:key, :value) in _map(_email['sender_names']).entries) {
      if (_containsWord(displayName, [key]) &&
          !_list(value).any((own) => _belongsTo(domain, own))) {
        return true;
      }
    }
    if (_isOfficial(domain) && !_list(_email['free_mail']).contains(domain)) {
      return false;
    }
    return findBrandSimilarity(domain) != null ||
        displayName.split(RegExp('[^a-z0-9]+')).any(_brands.containsKey);
  }

  Verdict analyzeEmail({
    String subject = '',
    String body = '',
    String sender = '',
    Map<String, String> headers = const {},
  }) {
    final text = '$subject\n$body'.toLowerCase();
    final findings = <String>{};
    final words = _map(_email['words']);
    for (final code in const [
      'URGENT_LANGUAGE',
      'CREDENTIAL_REQUEST',
      'FINANCIAL_REQUEST',
      'ACCOUNT_VERIFICATION',
      'PRIZE_LURE',
      'DELIVERY_LURE',
      'DEBT_THREAT',
    ]) {
      if (_containsWord(text, _list(words[code]))) findings.add(code);
    }

    final links = extractLinks('$subject\n$body');
    final programs = [
      ..._executables,
      ..._list(_email['macro_extensions']),
    ].join('|');
    final documents = _list(_email['document_extensions']).join('|');
    final riskyFile = RegExp(
      '[^\\s/\\\\.]\\.(?:(?:$programs)|(?:$documents)\\.[a-z0-9]{2,4})(?![a-z0-9.])',
    );
    if (riskyFile.hasMatch(text.replaceAll(_fullLink, ' ')) ||
        _containsWord(text, _list(words['ATTACHMENT_RISK']))) {
      findings.add('ATTACHMENT_RISK');
    }

    final at = sender.lastIndexOf('@');
    final senderDomain = at < 0
        ? ''
        : sender
              .substring(at + 1)
              .replaceAll(RegExp(r'^[\s>]+|[\s>]+$'), '')
              .toLowerCase()
              .replaceFirst(RegExp(r'\.+$'), '');

    if (links.isNotEmpty) {
      findings.add('LINK_PRESENT');
      final scored = _scoreLinks(links, findings);
      if (senderDomain.contains('.')) {
        final own = _registrable(senderDomain).$1;
        if (scored.any(
          (item) => item.$2.isNotEmpty && _registrable(item.$2).$1 != own,
        )) {
          findings.add('DOMAIN_MISMATCH');
        }
      }
    }

    if (senderDomain.contains('.')) {
      final address = sender.substring(0, at).toLowerCase();
      final bracket = address.lastIndexOf('<');
      if (_imitatesSender(address, senderDomain)) {
        findings.add('SENDER_BRAND_MISMATCH');
      } else if (bracket >= 0 &&
          _list(_email['free_mail']).contains(senderDomain) &&
          _containsWord(
            address.substring(0, bracket),
            _list(_email['office_words']),
          )) {
        findings.add('SENDER_FREE_MAIL');
      }
    }

    if (headers.isNotEmpty) {
      final normalized = {
        for (final entry in headers.entries)
          entry.key.toLowerCase(): entry.value.toLowerCase(),
      };
      if (RegExp(
        r'^\s*(?:soft|perm)?(?:fail|error)',
      ).hasMatch(normalized['received-spf'] ?? '')) {
        findings.add('SPF_FAIL');
      }
      for (final mechanism in const ['spf', 'dkim', 'dmarc']) {
        if (RegExp(
          '(?<![a-z0-9])$mechanism\\s*=\\s*(?:hard|soft|perm)?(?:fail|error)',
        ).hasMatch(normalized['authentication-results'] ?? '')) {
          findings.add('${mechanism.toUpperCase()}_FAIL');
        }
      }
      final replyTo = _addressDomain(normalized['reply-to']);
      // Mailing services use their own Return-Path, so it counts only without
      // a sender.
      final origin = senderDomain.contains('.')
          ? senderDomain
          : _addressDomain(normalized['return-path']);
      if (replyTo != null &&
          origin != null &&
          _registrable(replyTo).$1 != _registrable(origin).$1) {
        findings.add('REPLY_PATH_MISMATCH');
      }
    }

    final score = _score(findings);
    return _verdict(findings, _category(score), [
      'NO_REPLY',
      if (findings.isNotEmpty) 'VERIFY_SOURCE',
      if (score >= 40) ...['DO_NOT_OPEN', 'REPORT_DELETE'],
    ], senderDomain);
  }

  static const _usedHeaders = {
    'received-spf',
    'authentication-results',
    'reply-to',
    'return-path',
  };

  /// Reads "Name: value" lines, including folded continuation lines.
  ///
  /// Only the headers that the rules use are kept: the others may hold private
  /// details, such as the route of the message.
  static Map<String, String> parseHeaders(String source) {
    final headers = <String, String>{};
    String? current;
    for (final line in const LineSplitter().convert(source)) {
      if (current != null && line.startsWith(RegExp(r'[ \t]'))) {
        headers[current] = '${headers[current]} ${line.trim()}';
        continue;
      }
      final match = RegExp(
        r'^([A-Za-z][A-Za-z0-9-]*):\s*(.*)$',
      ).firstMatch(line);
      if (match == null) {
        current = null;
        continue;
      }
      current = match[1]!;
      final previous = headers[current];
      headers[current] = previous == null
          ? match[2]!
          : '$previous; ${match[2]}';
    }
    return {
      for (final MapEntry(:key, :value) in headers.entries)
        if (_usedHeaders.contains(key.toLowerCase()))
          key: value.substring(0, math.min(value.length, 10000)),
    };
  }

  // --- QR content -----------------------------------------------------------

  Verdict analyzeQr(String content) {
    final text = content.trim();
    if (text.isEmpty || text.length > 10000) {
      throw const FormatException('QR content must have 1 to 10000 characters');
    }
    final url = qrLink(text);
    if (url != null) {
      try {
        return analyzeUrl(url);
      } on UrlValidationException catch (error) {
        return _verdict(
          {'LOCAL_ADDRESS'},
          'UNKNOWN',
          const ['CHECK_CONTEXT', 'NO_SECRETS'],
          'address',
          reasonCode: error.code,
        );
      }
    }
    final lower = text.toLowerCase();
    bool startsWith(String key) => _list(_qr[key]).any(lower.startsWith);
    if (startsWith('dangerous_schemes')) {
      return _verdict(
        {'DANGEROUS_SCHEME'},
        'MALICIOUS',
        const ['DO_NOT_OPEN', 'VERIFY_SOURCE'],
        'script',
      );
    }
    if (startsWith('payment_schemes')) {
      return _verdict(
        {'PAYMENT_REQUEST'},
        'SUSPICIOUS',
        const ['CHECK_CONTEXT', 'VERIFY_SOURCE'],
        'payment',
      );
    }
    final isAction = startsWith('action_schemes');
    if (!isAction && _containsWord(lower, _list(_qr['sensitive_words']))) {
      return _verdict(
        {'SENSITIVE_REQUEST'},
        'SUSPICIOUS',
        const ['NO_SECRETS', 'VERIFY_SOURCE'],
        'text',
      );
    }
    final findings = {isAction ? 'DEVICE_ACTION' : 'NON_URL_CONTENT'};
    _scoreLinks(extractLinks(text), findings);
    final score = _score(findings);
    return _verdict(
      findings,
      _category(score),
      [if (score >= 40) 'DO_NOT_OPEN', 'CHECK_CONTEXT', 'NO_SECRETS'],
      isAction ? lower.split(RegExp('[:;]')).first : 'text',
    );
  }

  /// The web address inside QR [content], or null when it is something else.
  String? qrLink(String content) {
    final text = content.trim();
    final lower = text.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return text;
    }
    final completed = 'https://$text';
    if (lower.startsWith('www.') && !text.contains(RegExp(r'\s'))) {
      return completed;
    }
    final links = extractLinks(text);
    return links.length == 1 && links.single == completed ? completed : null;
  }

  // --- Rules ----------------------------------------------------------------

  int _score(Set<String> findings) => math.min(
    100,
    findings.fold(0, (sum, code) => sum + (_indicators[code]['points'] as int)),
  );

  List<String> _strongestFirst(Set<String> findings) {
    int points(String code) => _indicators[code]['points'] as int;
    final codes = findings.toList();
    // Unlike List.sort, this keeps the order of equal items.
    mergeSort(codes, compare: (a, b) => points(b) - points(a));
    return codes;
  }

  /// A low score only means that no strong sign was found, so without a trusted
  /// source the answer is "unknown", never "safe".
  static String _category(int score, {bool trusted = false}) => switch (score) {
    >= 85 => 'Critical',
    >= 65 => 'High',
    >= 40 => 'Medium',
    >= 20 => 'Low',
    _ => trusted ? 'Safe' : 'UNKNOWN',
  };

  Verdict _verdict(
    Set<String> findings,
    String category,
    List<String> actions,
    String target, {
    String? reasonCode,
  }) => Verdict(
    score: _score(findings),
    category: category,
    codes: _strongestFirst(findings),
    actions: actions,
    target: target.length > 255 ? target.substring(0, 255) : target,
    reasonCode: reasonCode,
  );

  bool _containsWord(String text, List<String> words) {
    final parts = words.map(
      (word) => word.endsWith('*')
          ? '${RegExp.escape(word.substring(0, word.length - 1))}[$_wordCharacters]*'
          : RegExp.escape(word),
    );
    return RegExp(
      '(?<![$_wordCharacters])(?:${parts.join('|')})(?![$_wordCharacters])',
    ).hasMatch(text);
  }

  (int, String) _scoreLink(String link) {
    // An unusual port is refused when one address is checked, but inside a
    // message it must not hide the site.
    final address = link.replaceFirstMapped(
      RegExp(r'^([^/]+//[^/?#]*):[0-9]+(?=[/?#]|$)'),
      (match) => match[1]!,
    );
    try {
      final verdict = analyzeUrl(address);
      return (verdict.score, verdict.target);
    } on UrlValidationException {
      return (0, '');
    }
  }

  static String? _addressDomain(String? value) => RegExp(
    r'@([a-z0-9.-]+\.[a-z0-9-]+)',
  ).firstMatch(value ?? '')?[1]?.replaceFirst(RegExp(r'\.+$'), '');

  static bool _belongsTo(String host, String domain) =>
      host == domain || host.endsWith('.$domain');

  /// Splits a host into its registrable domain and its public suffix.
  (String, String) _registrable(String host) {
    final labels = host.split('.');
    final count = labels.length;
    if (count >= 3 &&
        labels.last.length == 2 &&
        _secondLevel.contains(labels[count - 2])) {
      return (
        labels.sublist(count - 3).join('.'),
        labels.sublist(count - 2).join('.'),
      );
    }
    return (labels.sublist(math.max(0, count - 2)).join('.'), labels.last);
  }

  bool _isOfficial(String host) {
    final (registrable, suffix) = _registrable(host);
    for (final MapEntry(key: brand, value: entry) in _brands.entries) {
      if (_list(entry['domains']).any((domain) => _belongsTo(host, domain))) {
        return true;
      }
      final regional = entry['regional'];
      if (regional != null && registrable == '$brand.$suffix') {
        if (regional == '*' && suffix.split('.').last.length == 2) return true;
        if (regional is List && regional.contains(suffix)) return true;
      }
    }
    return false;
  }

  bool _isUserContent(String host) => _list(
    _url['user_content_hosts'],
  ).any((domain) => _belongsTo(host, domain));

  bool _imitates(String token, String brand) {
    final normalized = token
        .split('')
        .map((char) => _homoglyphs[char] ?? char)
        .join()
        .replaceAll('rn', 'm')
        .replaceAll('vv', 'w');
    for (final candidate in {token, normalized}) {
      if (candidate == brand) return true;
      final start = candidate.indexOf(brand);
      if (start < 0) continue;
      final rest = [
        candidate.substring(0, start),
        candidate.substring(start + brand.length),
      ].where((part) => part.isNotEmpty);
      if (rest.every(
        (part) => _affixes.contains(part) || int.tryParse(part) != null,
      )) {
        return true;
      }
    }
    return brand.length >= 6 &&
        (token.length - brand.length).abs() <= 1 &&
        _levenshtein(token, brand) == 1;
  }

  /// The imitated brand, or null for official and unrelated hosts.
  String? findBrandSimilarity(String host) {
    if (_isOfficial(host) || _isUserContent(host)) return null;
    // Exact addresses of real services such as cloud.oracle.com. Whatever stands
    // in front of one is still checked.
    final suffix =
        _exceptions.where((domain) => _belongsTo(host, domain)).firstOrNull ??
        _registrable(host).$2;
    if (host.length <= suffix.length) return null;
    final tokens = host
        .substring(0, host.length - suffix.length - 1)
        .split(RegExp('[.-]'))
        .where((token) => token.isNotEmpty)
        .toList();
    for (final brand in _brands.keys) {
      if (tokens.any((token) => _imitates(token, brand))) return brand;
    }
    return null;
  }

  bool _imitatesBrand(String host) {
    if (findBrandSimilarity(host) != null) return true;
    final lookalike = _latinLookalike(host);
    return lookalike != null &&
        (_isOfficial(lookalike) || findBrandSimilarity(lookalike) != null);
  }

  /// Spells an internationalized host with the Latin letters it looks like.
  String? _latinLookalike(String host) {
    if (!host.contains('xn--')) return null;
    final decoded = Idna.toUnicode(host);
    if (decoded == null) return null;
    final spelled = String.fromCharCodes(
      decoded.runes,
    ).split('').map((char) => _confusables[char] as String? ?? char).join();
    return spelled.runes.every((rune) => rune < 128) ? spelled : null;
  }

  static int _levenshtein(String left, String right) {
    var previous = List<int>.generate(right.length + 1, (index) => index);
    for (var i = 1; i <= left.length; i++) {
      final current = [i];
      for (var j = 1; j <= right.length; j++) {
        final change = left[i - 1] == right[j - 1] ? 0 : 1;
        current.add(
          math.min(
            math.min(current.last + 1, previous[j] + 1),
            previous[j - 1] + change,
          ),
        );
      }
      previous = current;
    }
    return previous.last;
  }

  static String _decodeAscii(String path) => path.replaceAllMapped(
    RegExp('%([0-7][0-9a-fA-F])'),
    (match) => String.fromCharCode(int.parse(match[1]!, radix: 16)),
  );

  // --- Host validation ------------------------------------------------------

  static String _validate(SplitUrl url) {
    final port = url.port;
    if (port != null && port != 80 && port != 443) {
      throw const UrlValidationException('NONSTANDARD_PORT');
    }
    final host = url.host;
    if (host == 'localhost' ||
        host == 'localhost.localdomain' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local')) {
      throw const UrlValidationException('PRIVATE_ADDRESS');
    }
    final public = _publicIp(host);
    if (public != null) {
      if (!public) throw const UrlValidationException('PRIVATE_ADDRESS');
      return host;
    }
    final ascii = Idna.toAscii(host);
    if (ascii == null) throw const UrlValidationException('INVALID_HOST');
    final labels = ascii.split('.');
    final label = RegExp(r'^(?!-)[a-z0-9-]{1,63}(?<!-)$');
    if (ascii.length > 253 ||
        labels.length < 2 ||
        labels.last.length < 2 ||
        RegExp(r'^\d+$').hasMatch(labels.last) ||
        !labels.every(label.hasMatch)) {
      throw const UrlValidationException('INVALID_HOST');
    }
    return ascii;
  }

  /// Null when [host] is not an IP literal, otherwise whether it is public.
  static bool? _publicIp(String host) {
    final v4 = RegExp(
      r'^(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})$',
    ).firstMatch(host);
    if (v4 != null) {
      final bytes = [for (var i = 1; i <= 4; i++) int.parse(v4[i]!)];
      return bytes.any((byte) => byte > 255) ? null : _isPublicV4(bytes);
    }
    if (!host.contains(':')) return null;
    final List<int> bytes;
    try {
      bytes = Uri.parseIPv6Address(host.split('%').first);
    } on FormatException {
      return null;
    }
    if (bytes.take(10).every((byte) => byte == 0) &&
        bytes[10] == 0xff &&
        bytes[11] == 0xff) {
      return _isPublicV4(bytes.sublist(12));
    }
    final first = bytes[0] << 8 | bytes[1];
    final second = bytes[2] << 8 | bytes[3];
    return first >= 0x2000 &&
        first <= 0x3ffe &&
        first != 0x2002 &&
        !(first == 0x2001 && (second < 0x0200 || second == 0x0db8));
  }

  static bool _isPublicV4(List<int> bytes) {
    final [a, b, c, _] = bytes;
    return !(a == 0 ||
        a == 10 ||
        a == 127 ||
        a >= 224 ||
        (a == 100 && b >= 64 && b <= 127) ||
        (a == 169 && b == 254) ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 0 && (c == 0 || c == 2)) ||
        (a == 192 && b == 168) ||
        (a == 198 && (b == 18 || b == 19)) ||
        (a == 198 && b == 51 && c == 100) ||
        (a == 203 && b == 0 && c == 113));
  }
}

/// Address parts split the way the backend does it.
///
/// Dart's [Uri] rewrites the input: it percent-encodes international hosts and
/// rejects ports it does not like, which would hide the signs we look for.
class SplitUrl {
  const SplitUrl._({
    required this.scheme,
    required this.authority,
    required this.host,
    required this.port,
    required this.path,
  });

  factory SplitUrl.parse(String source) {
    if (source.isEmpty || source.runes.length > 2048) {
      throw const UrlValidationException('EMPTY_URL');
    }
    final text = source.replaceAll(RegExp(r'[\t\r\n]'), '');
    final match = RegExp(
      r'^([a-z][a-z0-9+.-]*):(?://([^/?#]*))?([^?#]*)',
      caseSensitive: false,
    ).firstMatch(text);
    final scheme = match?[1]?.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      throw const UrlValidationException('UNSUPPORTED_SCHEME');
    }
    final authority = match![2] ?? '';
    final hostInfo = authority.substring(authority.lastIndexOf('@') + 1);
    final parts = hostInfo.startsWith('[')
        ? RegExp(r'^\[([^\]]*)\](?::(.*))?$').firstMatch(hostInfo)
        : RegExp(r'^([^:\[\]]*)(?::(.*))?$').firstMatch(hostInfo);
    final host = parts?[1]?.toLowerCase().replaceFirst(RegExp(r'\.+$'), '');
    if (host == null || host.isEmpty) {
      throw const UrlValidationException('INVALID_HOST');
    }
    final rawPort = parts![2] ?? '';
    final port = RegExp(r'^\d{1,5}$').hasMatch(rawPort)
        ? int.parse(rawPort)
        : null;
    if (rawPort.isNotEmpty && (port == null || port > 65535)) {
      throw const UrlValidationException('INVALID_PORT');
    }
    return SplitUrl._(
      scheme: scheme!,
      authority: authority,
      host: host,
      port: port,
      path: match[3] ?? '',
    );
  }

  final String scheme;
  final String authority;
  final String host;
  final int? port;
  final String path;

  /// True for `user@host`; a lone `@` without text in front does not count.
  bool get hasUserInfo =>
      RegExp(r'[^:]').hasMatch(authority.split('@').reversed.skip(1).join('@'));
}

/// Logistic regression exported from the backend model.
class _UrlModel {
  _UrlModel(Map<String, dynamic> json)
    : _mean = _numbers(json['mean']),
      _scale = _numbers(json['scale']),
      _coefficients = _numbers(json['coefficients']),
      _intercept = (json['intercept'] as num).toDouble();

  static const _suspiciousWords = [
    'login',
    'verify',
    'secure',
    'account',
    'update',
    'bank',
    'wallet',
    'confirm',
    'password',
    'bonus',
  ];

  final List<double> _mean;
  final List<double> _scale;
  final List<double> _coefficients;
  final double _intercept;

  static List<double> _numbers(Object? value) => [
    for (final item in value! as List) (item as num).toDouble(),
  ];

  ModelEstimate estimate(SplitUrl url) {
    final address = '${url.scheme}://${url.host}';
    final length = address.runes.length;
    final labels = url.host.split('.').where((label) => label.isNotEmpty);
    // Same order as "features" in url_model.json. Path, query and redirect are
    // always empty because only the site address is scored.
    final features = <num>[
      length,
      url.host.runes.length,
      0,
      math.max(0, labels.length - 2),
      '@%-_~'.split('').fold(0, (sum, c) => sum + c.allMatches(address).length),
      SecurityEngine._publicIp(url.host) != null ? 1 : 0,
      url.scheme == 'https' ? 1 : 0,
      url.host.contains('xn--') ? 1 : 0,
      _suspiciousWords.where(address.contains).length,
      0,
      0,
      RegExp(r'\d').allMatches(address).length / length,
    ];
    var sum = _intercept;
    for (var i = 0; i < features.length; i++) {
      sum += _coefficients[i] * (features[i] - _mean[i]) / _scale[i];
    }
    return ModelEstimate(
      evaluated: address,
      phishingProbability: 1 - 1 / (1 + math.exp(-sum)),
    );
  }
}
