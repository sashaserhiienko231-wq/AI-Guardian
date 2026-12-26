import 'dart:math';

import 'package:zxcvbnm/languages/common/adjacency_graph.dart';
import 'package:zxcvbnm/languages/common/diceware.dart';
import 'package:zxcvbnm/languages/common/passwords.dart';
import 'package:zxcvbnm/languages/en/common_words.dart';
import 'package:zxcvbnm/languages/en/first_names.dart';
import 'package:zxcvbnm/matchers.dart';
import 'package:zxcvbnm/options.dart';
import 'package:zxcvbnm/zxcvbnm.dart' show Feedback, Zxcvbnm;

import 'password_words.dart';

enum PasswordStrength { veryWeak, weak, moderate, strong, veryStrong }

/// Weak spots found in a password, most important first.
enum PasswordIssue {
  common,
  commonVariant,
  sameService,
  service,
  template,
  repeated,
  sequence,
  keyboard,
  date,
  year,
  substituted,
  reversed,
  commonWord,
  short,
  lowVariety,
}

/// One weak spot with the part of the password it is about.
class PasswordFinding {
  const PasswordFinding(this.issue, {this.fragment = '', this.service = ''});

  final PasswordIssue issue;
  final String fragment;

  /// The name of the service the fragment resembles.
  final String service;
}

/// How hard a password is to guess for a program that knows human habits.
/// Everything is calculated here; nothing leaves the function.
class PasswordReview {
  const PasswordReview._({
    required this.guessesLog10,
    required this.length,
    required this.lowercase,
    required this.uppercase,
    required this.digits,
    required this.symbols,
    required this.findings,
  });

  /// [service] is the site or application the password is meant for.
  factory PasswordReview.of(String password, {String service = ''}) {
    var hasLower = false, hasUpper = false, hasDigit = false, hasSymbol = false;
    for (final rune in password.runes) {
      final char = String.fromCharCode(rune);
      if (_digit.hasMatch(char)) {
        hasDigit = true;
      } else if (char.toLowerCase() == char.toUpperCase()) {
        hasSymbol = true;
      } else if (char == char.toLowerCase()) {
        hasLower = true;
      } else {
        hasUpper = true;
      }
    }
    final groups = [
      hasLower,
      hasUpper,
      hasDigit,
      hasSymbol,
    ].where((present) => present).length;
    final length = password.runes.length;

    final matcher = ServiceMatcher(service);
    final result = Zxcvbnm(
      options: _Options([matcher, _TemplateMatcher(matcher)]),
    )(password);
    final guesses = password.isEmpty ? 0.0 : max(0.0, result.guessesLog10);
    final strong = _score(guesses) >= 60;

    final findings = <PasswordIssue, PasswordFinding>{};
    void add(PasswordIssue issue, String fragment, [String service = '']) =>
        findings.putIfAbsent(
          issue,
          () => PasswordFinding(issue, fragment: fragment, service: service),
        );

    for (final match in matcher.find(password)) {
      add(
        match.requested ? PasswordIssue.sameService : PasswordIssue.service,
        match.token,
        match.service,
      );
    }
    for (final match in result.sequence) {
      // Pairs and triples appear by chance in long random passwords.
      if (match.length < (strong ? 4 : 3)) continue;
      switch (match) {
        case ServiceMatch():
          break;
        case _TemplateMatch():
          add(PasswordIssue.template, '');
          if (!match.isService) {
            add(PasswordIssue.commonVariant, match.word);
          }
          if (match.year.isNotEmpty) add(PasswordIssue.year, match.year);
        case DictionaryMatch():
          final popular = match.dictionary == Dictionary.passwords;
          if (popular && match.length == password.length) {
            add(PasswordIssue.common, match.token);
          } else if (popular &&
              match.length >= 5 &&
              match.length * 2 >= password.length) {
            add(PasswordIssue.commonVariant, match.token);
          } else if (!strong) {
            // Several ordinary words in a long phrase are not a weakness.
            add(PasswordIssue.commonWord, match.token);
          }
          if (!strong) {
            if (match is L33tMatch) add(PasswordIssue.substituted, match.token);
            if (match is ReverseMatch) add(PasswordIssue.reversed, match.token);
          }
        case RepeatMatch():
          add(PasswordIssue.repeated, match.token);
        case SequenceMatch():
          add(PasswordIssue.sequence, match.token);
        case SpatialMatch():
          add(PasswordIssue.keyboard, match.token);
        case DateMatch():
          add(PasswordIssue.date, match.token);
        case RegExMatch():
          add(PasswordIssue.year, match.token);
      }
    }
    if (length < 12) add(PasswordIssue.short, '');
    if (groups < 3 && length < 20 && !strong) {
      add(PasswordIssue.lowVariety, '');
    }
    return PasswordReview._(
      guessesLog10: guesses,
      length: length,
      lowercase: hasLower,
      uppercase: hasUpper,
      digits: hasDigit,
      symbols: hasSymbol,
      findings: [for (final issue in PasswordIssue.values) ?findings[issue]],
    );
  }

  /// The decimal logarithm of the number of attempts a guessing program needs.
  final double guessesLog10;
  final int length;
  final bool lowercase;
  final bool uppercase;
  final bool digits;
  final bool symbols;
  final List<PasswordFinding> findings;

  int get score => _score(guessesLog10);
  int get bits => (guessesLog10 / _log10of2).round();
  PasswordStrength get strength => strengthOf(score);

  /// Seconds to find the password at [perSecond] attempts.
  double secondsToGuess(double perSecond) =>
      pow(10, min(guessesLog10, 300)) / 2 / perSecond;

  static PasswordStrength strengthOf(int score) =>
      PasswordStrength.values[(score ~/ 20).clamp(
        0,
        PasswordStrength.values.length - 1,
      )];

  // 10^16 attempts take a powerful computer weeks even against a badly
  // protected list of passwords, so that is the end of the scale.
  static int _score(double guessesLog10) =>
      (guessesLog10 / 16 * 100).round().clamp(0, 100);

  static final _digit = RegExp(r'\d');
  static const _log10of2 = 0.30102999566398120;
}

/// How two passwords typed in by the person resemble each other.
enum PasswordLikeness { same, variant, different }

PasswordLikeness comparePasswords(String first, String second) {
  if (first == second) return PasswordLikeness.same;
  final a = _core(first), b = _core(second);
  if (a.isNotEmpty && b.isNotEmpty && editDistance(a, b) <= 1) {
    return PasswordLikeness.variant;
  }
  final lowerA = first.toLowerCase(), lowerB = second.toLowerCase();
  final shorter = lowerA.length < lowerB.length ? lowerA : lowerB;
  final longer = lowerA.length < lowerB.length ? lowerB : lowerA;
  final close =
      (shorter.length >= 5 && longer.contains(shorter)) ||
      editDistance(lowerA, lowerB) * 3 <= shorter.length;
  return close ? PasswordLikeness.variant : PasswordLikeness.different;
}

/// The word people keep while they change digits and symbols around it.
String _core(String password) {
  final letters = unleet(
    password.toLowerCase().replaceAll(
      RegExp(r'^[^\p{L}]+|[^\p{L}]+$', unicode: true),
      '',
    ),
  );
  return letters.length < 5 ? '' : letters;
}

class _Options extends Options {
  _Options(List<BaseMatcher> matchers)
    : super(matchers: matchers, graph: _keyboards, maxLength: 128);

  // Ranking 80 000 words takes long, so it is done once for all checks.
  static final _words = Options(
    dictionaries: {
      diceware,
      passwords,
      commonWords,
      firstNames,
      {Dictionary.passwords: slavicPasswords},
    },
  );

  static final Graph _keyboards = {
    for (final name in ['qwerty', 'keypad']) name: adjacencyGraph[name]!,
    'ukrainian': _translated(ukrainianLayout),
    'russian': _translated(russianLayout),
  };

  /// The keys of another layout lie in the same places as the English ones.
  static GraphEntry _translated(String layout) {
    final keys = {
      for (final (index, key) in englishLayout.split('').indexed)
        key: layout[index],
    };
    String letters(String key) =>
        key.split('').map((char) => keys[char] ?? char).join();
    return {
      for (final MapEntry(:key, :value) in adjacencyGraph['qwerty']!.entries)
        letters(key): [
          for (final neighbour in value)
            neighbour == null ? null : letters(neighbour),
        ],
    };
  }

  @override
  RankedDictionaries get rankedDictionaries => _words.rankedDictionaries;

  @override
  Map<Dictionary, int> get rankedDictionariesMaxWordSize =>
      _words.rankedDictionariesMaxWordSize;

  @override
  Options copyWith({
    List<BaseMatcher>? matchers,
    Set<Dictionaries>? dictionaries,
    List<String>? userInputs,
    L33tTable? l33tTable,
    Graph? graph,
    bool? useLevenshteinDistance,
    int? levenshteinThreshold,
    int? l33tMaxSubstitutions,
    int? maxLength,
  }) => this;
}

/// A fragment that is, or resembles, the name of a well-known service.
class ServiceMatch extends BaseMatch {
  ServiceMatch({
    required super.password,
    required super.start,
    required super.end,
    required this.service,
    required this.requested,
    required this.attempts,
  });

  final String service;

  /// The password is meant for this very service.
  final bool requested;
  final double attempts;

  @override
  double get estimatedGuesses => attempts;

  @override
  Feedback? feedback({required bool isSoleMatch}) => null;
}

/// Finds names of services: exact, with another case, with look-alike
/// characters and with a small mistake such as `instagrann`.
class ServiceMatcher extends BaseMatcher {
  ServiceMatcher(String requested) : _requested = _entry(requested);

  final (String, List<String>)? _requested;

  static (String, List<String>)? _entry(String text) {
    final name = text
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^(?:https?://)?(?:www\.)?'), '')
        .split(RegExp(r'[/?#]'))
        .first;
    if (name.length < 2) return null;
    for (final MapEntry(:key, :value) in serviceNames.entries) {
      if (value.contains(name) || value.contains(name.split('.').first)) {
        return (key, value);
      }
    }
    final own = name.split('.').first.replaceAll(RegExp(r'[\s_-]'), '');
    return own.length < 3 ? null : (text.trim(), [own]);
  }

  @override
  List<List<BaseMatch>> match(String password) => [find(password)];

  List<ServiceMatch> find(String password) {
    final lower = password.toLowerCase();
    // Changing the case can change the length of rare letters.
    if (lower.length != password.length) return const [];
    final plain = unleet(lower);
    final found = <ServiceMatch>[];

    void search(String service, List<String> names, {required bool requested}) {
      for (final name in names) {
        for (final (text, exact) in [(lower, true), (plain, false)]) {
          for (
            var at = text.indexOf(name);
            at >= 0;
            at = text.indexOf(name, at + 1)
          ) {
            if (name.length < 5 &&
                !requested &&
                !_isWord(text, at, name.length)) {
              continue;
            }
            found.add(
              ServiceMatch(
                password: password,
                start: at,
                end: at + name.length,
                service: service,
                requested: requested,
                attempts: exact ? 60 : 600,
              ),
            );
          }
          if (found.isNotEmpty && found.last.service == service) return;
        }
        if (name.length < 6) continue;
        final part = _resembling(plain, name);
        if (part == null) continue;
        found.add(
          ServiceMatch(
            password: password,
            start: part.$1,
            end: part.$2,
            service: service,
            requested: requested,
            attempts: 6000,
          ),
        );
        return;
      }
    }

    if (_requested case (final service, final names)?) {
      search(service, names, requested: true);
    }
    for (final MapEntry(:key, :value) in serviceNames.entries) {
      if (key != _requested?.$1) search(key, value, requested: false);
    }
    return found;
  }

  static final _letter = RegExp(r'\p{L}', unicode: true);

  /// Short names, such as OLX, are often parts of ordinary words.
  static bool _isWord(String text, int start, int length) =>
      (start == 0 || !_letter.hasMatch(text[start - 1])) &&
      (start + length == text.length ||
          !_letter.hasMatch(text[start + length]));

  static (int, int)? _resembling(String text, String name) {
    final allowed = name.length >= 8 ? 2 : 1;
    (int, int)? best;
    var closest = allowed + 1;
    for (var size = name.length - 1; size <= name.length + allowed; size++) {
      for (var start = 0; start + size <= text.length; start++) {
        if (text[start] != name[0]) continue;
        final distance = editDistance(
          text.substring(start, start + size),
          name,
        );
        if (distance < closest || distance == closest && best != null) {
          closest = distance;
          best = (start, start + size);
        }
      }
    }
    return best;
  }
}

/// The most usual recipe: a known word, then a year or a few digits, then a
/// symbol. Guessing programs try such combinations as a whole.
class _TemplateMatcher extends BaseMatcher {
  _TemplateMatcher(this._services);

  final ServiceMatcher _services;

  static final _tail = RegExp(r'^(\d{0,6})([^\p{L}\d]{0,2})$', unicode: true);
  static final _year = RegExp(r'^(?:19|20)\d\d$');

  @override
  List<List<BaseMatch>> match(String password) {
    _TemplateMatch? best;
    for (var end = 3; end < password.length; end++) {
      final tail = _tail.firstMatch(password.substring(end));
      if (tail == null) continue;
      final word = password.substring(0, end);
      final service = _services
          .find(word)
          .where((match) => match.length == word.length)
          .fold<double?>(
            null,
            (least, match) => min(least ?? match.attempts, match.attempts),
          );
      final known = [?service, ?_rank(word)];
      if (known.isEmpty) continue;
      final digits = tail[1]!, year = _year.hasMatch(digits);
      final attempts =
          known.reduce(min) *
          (word == word.toLowerCase() ? 1 : 2) *
          (year ? 120 : pow(10, digits.length)) *
          pow(30, tail[2]!.length);
      if (attempts >= (best?.attempts ?? double.infinity)) continue;
      best = _TemplateMatch(
        password: password,
        start: 0,
        end: password.length,
        word: word,
        year: year ? digits : '',
        isService: service != null,
        attempts: attempts.toDouble(),
      );
    }
    return [
      [?best],
    ];
  }

  static double? _rank(String word) {
    final lower = word.toLowerCase(), plain = unleet(lower);
    double? best;
    for (final MapEntry(key: dictionary, value: ranks)
        in _Options._words.rankedDictionaries.entries) {
      if (dictionary == Dictionary.diceware) continue;
      final rank =
          ranks[lower]?.toDouble() ??
          (ranks[plain]?.toDouble() ?? double.infinity) * 10;
      if (rank < (best ?? double.infinity)) best = rank;
    }
    return best;
  }
}

class _TemplateMatch extends BaseMatch {
  _TemplateMatch({
    required super.password,
    required super.start,
    required super.end,
    required this.word,
    required this.year,
    required this.isService,
    required this.attempts,
  });

  final String word;
  final String year;
  final bool isService;
  final double attempts;

  @override
  double get estimatedGuesses => attempts;

  @override
  Feedback? feedback({required bool isSoleMatch}) => null;
}

/// Replaces look-alike characters one for one, so positions stay the same.
String unleet(String text) => text
    .split('')
    .map(
      (char) => switch (char) {
        '0' => 'o',
        '1' || '!' || '|' => 'i',
        '3' => 'e',
        '4' || '@' => 'a',
        '5' || r'$' => 's',
        '6' || '9' => 'g',
        '7' || '+' => 't',
        '8' => 'b',
        _ => char,
      },
    )
    .join();

/// The number of single-character changes between two texts.
int editDistance(String a, String b) {
  var previous = List.generate(b.length + 1, (index) => index);
  for (var i = 1; i <= a.length; i++) {
    final current = [i];
    for (var j = 1; j <= b.length; j++) {
      current.add(
        min(
          min(current[j - 1], previous[j]) + 1,
          previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
        ),
      );
    }
    previous = current;
  }
  return previous.last;
}

/// Creates passwords with the secure random generator of the system.
abstract final class PasswordGenerator {
  static const minimumLength = 12;
  static const maximumLength = 40;

  // Without characters that are easy to confuse, such as l, I, 1, O and 0.
  static const _lower = 'abcdefghijkmnpqrstuvwxyz';
  static const _upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const _digits = '23456789';
  static const symbols = '!#%&*+-=?@_';

  static String generate({
    required int length,
    bool symbols = true,
    Random? random,
  }) {
    final source = random ?? Random.secure();
    final sets = [
      _lower,
      _upper,
      _digits,
      if (symbols) PasswordGenerator.symbols,
    ];
    final all = sets.join();
    String pick(String characters) =>
        characters[source.nextInt(characters.length)];
    final result = [
      for (final set in sets) pick(set),
      for (var i = sets.length; i < length; i++) pick(all),
    ]..shuffle(source);
    return result.join();
  }
}
