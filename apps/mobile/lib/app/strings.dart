import 'package:flutter/foundation.dart' show TargetPlatform;

import '../services/password_tools.dart';
import '../services/process_scanner.dart';
import '../services/scan_report.dart';
import 'protection.dart';
import 'providers.dart' show SourceState, SourceStatus;

/// Interface texts in Ukrainian and English.
///
/// Texts about detected signs, actions and input errors live in
/// `assets/data/security_rules.json`, which is shared with the backend.
class AppStrings {
  const AppStrings(this.uk);

  final bool uk;

  String _text(String english, String ukrainian) => uk ? ukrainian : english;

  /// Picks the plural form: 1 перевірка, 2 перевірки, 5 перевірок.
  String _count(
    int count, {
    required (String one, String other) en,
    required (String one, String few, String many) uk,
  }) {
    if (!this.uk) return '$count ${count == 1 ? en.$1 : en.$2}';
    final tens = count % 100;
    final units = count % 10;
    final word = units == 1 && tens != 11
        ? uk.$1
        : units >= 2 && units <= 4 && (tens < 12 || tens > 14)
        ? uk.$2
        : uk.$3;
    return '$count $word';
  }

  // --- Navigation -------------------------------------------------------------

  String get appName => 'AI Guardian';
  String get protection => _text('Protection', 'Захист');
  String get knowledge => _text('Knowledge', 'Знання');
  String get system => _text('System', 'Система');
  String get overview => _text('Overview', 'Огляд');
  String get linkScanner => _text('Link scanner', 'Сканер посилань');
  String get emailProtection => _text('Email protection', 'Захист пошти');
  String get qrScanner => _text('QR scanner', 'QR-сканер');
  String get passwordCenter => _text('Password center', 'Центр паролів');
  String get passwordReview => _text('Password review', 'Оцінка пароля');
  String get assistant => _text('AI assistant', 'AI-помічник');
  String get threatHistory => _text('Threat history', 'Історія загроз');
  String get learningCenter => _text('Learning center', 'Навчальний центр');
  String get settings => _text('Settings', 'Налаштування');
  String get processSafety => _text('Process safety', 'Перевірка процесів');
  String get linkShort => _text('Links', 'Посилання');
  String get historyShort => _text('History', 'Історія');
  String get more => _text('More', 'Ще');
  String get collapseSidebar =>
      _text('Collapse sidebar', 'Згорнути бічну панель');
  String get expandSidebar =>
      _text('Expand sidebar', 'Розгорнути бічну панель');
  String get applicationMenu => _text('Application menu', 'Меню застосунку');
  String get editMenu => _text('Edit', 'Редагування');
  String get viewMenu => _text('View', 'Перегляд');
  String get windowMenu => _text('Window', 'Вікно');
  String get undo => _text('Undo', 'Відмінити');
  String get redo => _text('Redo', 'Повторити');
  String get cut => _text('Cut', 'Вирізати');
  String get paste => _text('Paste', 'Вставити');
  String get selectAll => _text('Select all', 'Вибрати все');
  String get profile => _text('Your profile', 'Ваш профіль');
  String get gmailNotConnected =>
      _text('Gmail is not connected', 'Gmail не підключено');
  String get notifications => _text('Notifications', 'Сповіщення');
  String unseenNotifications(int count) =>
      _text('Notifications, new: $count', 'Сповіщення, нових: $count');
  String get noNotifications =>
      _text('Nothing needs your attention', 'Нічого не потребує уваги');
  String get noNotificationsText => _text(
    'Dangerous messages and problems with the protection sources will appear here.',
    'Тут з’являться небезпечні листи та проблеми з джерелами захисту.',
  );
  String get lightTheme => _text('Light theme', 'Світла тема');
  String updatedAt(DateTime value) =>
      _text('Updated at ${clock(value)}', 'Оновлено о ${clock(value)}');
  String get aboutApplication => _text('About AI Guardian', 'Про AI Guardian');
  String get aboutDescription => _text(
    'AI Guardian checks links, QR codes and messages for signs of fraud. The checks run on this device; a server is optional.',
    'AI Guardian перевіряє посилання, QR-коди та повідомлення на ознаки шахрайства. Перевірки працюють на цьому пристрої, сервер необов’язковий.',
  );
  String get back => _text('Back', 'Назад');
  String get close => _text('Close', 'Закрити');
  String get cancel => _text('Cancel', 'Скасувати');
  String get delete => _text('Delete', 'Видалити');
  String get copy => _text('Copy', 'Копіювати');
  String get copied => _text('Copied', 'Скопійовано');
  String get retry => _text('Try again', 'Спробувати ще');
  String get refresh => _text('Refresh', 'Оновити');
  String get clearSearch => _text('Clear the search', 'Очистити пошук');
  String get loading => _text('Loading…', 'Завантаження…');
  String get startupFailed => _text(
    'AI Guardian could not read its data. Reinstall the application.',
    'AI Guardian не зміг прочитати свої дані. Перевстановіть застосунок.',
  );
  String get startupFailedInBrowser => _text(
    'AI Guardian could not read its data. Check the internet and reload the page.',
    'AI Guardian не зміг прочитати свої дані. Перевірте інтернет і оновіть сторінку.',
  );

  // --- Where a check runs -------------------------------------------------------

  String get thisDevice => _text('This device', 'Цей пристрій');
  String get server => _text('Server', 'Сервер');
  String get onDeviceMode => _text('On-device mode', 'Режим на пристрої');
  String get serverConnected => _text('Server connected', 'Сервер підключено');
  String get lastConnection => _text('Last connection', 'Останнє з’єднання');
  String get never => _text('not yet', 'ще не було');
  String get reason => _text('Reason', 'Причина');
  String get checkConnection =>
      _text('Check the connection', 'Перевірити з’єднання');
  String get serverChecking =>
      _text('Checking the server', 'Перевіряємо сервер');
  String get serverUnavailable =>
      _text('Server unavailable', 'Сервер недоступний');
  String get serverUnauthorized =>
      _text('Server needs a token', 'Сервер відхилив токен');
  String get checkedOnDevice =>
      _text('Checked on device', 'Перевірено на пристрої');
  String get checkedOnServer =>
      _text('Checked by server', 'Перевірено сервером');
  String serverFallback(String reason) => _text(
    'The server did not take part in this check. $reason The result comes from the rules on this device.',
    'Сервер не брав участі в цій перевірці. $reason Результат отримано за правилами на цьому пристрої.',
  );

  // --- Dashboard ------------------------------------------------------------------

  String greeting(DateTime now) => switch (now.hour) {
    >= 5 && < 12 => _text('Good morning', 'Доброго ранку'),
    >= 12 && < 18 => _text('Good afternoon', 'Добрий день'),
    >= 18 && < 23 => _text('Good evening', 'Добрий вечір'),
    _ => _text('Good night', 'Доброї ночі'),
  };
  String sourcesWorking(int working, int total) => _text(
    '$working of $total protection sources work',
    'Працює джерел захисту: $working із $total',
  );
  String ofTotal(int total) => _text('of $total work', 'із $total працюють');
  String get statusEmpty =>
      _text('Start with your first check', 'Почніть із першої перевірки');
  String get statusEmptyText => _text(
    'Paste a link you doubt. AI Guardian looks for signs of fraud and explains them.',
    'Вставте посилання, яке викликає сумнів. AI Guardian знайде ознаки шахрайства й пояснить їх.',
  );
  String get statusCalm => _text(
    'No high risk in your checks',
    'Високого ризику серед перевірок немає',
  );
  String get statusCalmText => _text(
    'This describes only what you checked, not the whole device.',
    'Це стосується лише того, що ви перевірили, а не всього пристрою.',
  );
  String highRiskChecks(int count) => _count(
    count,
    en: ('high-risk check', 'high-risk checks'),
    uk: (
      'перевірка з високим ризиком',
      'перевірки з високим ризиком',
      'перевірок із високим ризиком',
    ),
  );
  String get statusThreatText => _text(
    'Do not open these addresses and do not reply to these messages.',
    'Не відкривайте ці адреси й не відповідайте на ці повідомлення.',
  );
  String get protectionState => _text('State of checks', 'Стан перевірок');
  String get quickCheck => _text('Quick check', 'Швидка перевірка');
  String get scoreFormula => _text(
    'The share of checks without a high risk. It is not a guarantee that this device is safe.',
    'Частка перевірок без високого ризику. Це не гарантія безпеки пристрою.',
  );
  String get criticalThreats => _text('Critical threats', 'Критичні загрози');
  String get analytics => _text('Analytics', 'Аналітика');
  String days(int count) =>
      _count(count, en: ('day', 'days'), uk: ('день', 'дні', 'днів'));
  String get activityChart => _text('Checks', 'Активність перевірок');
  String get threatsChart => _text('High risk over time', 'Знайдені загрози');
  String get threatsChartText =>
      _text('Running total of the period', 'Наростаючим підсумком за період');
  String get thisPeriod => _text('This period', 'Цей період');
  String get periodBefore => _text('The period before', 'Попередній період');
  String comparedWithBefore(int now, int before) => switch (now - before) {
    0 => _text('as many as before', 'стільки ж, як у попередньому періоді'),
    final int more when more > 0 => _text(
      '$more more than in the period before',
      'на $more більше, ніж у попередньому періоді',
    ),
    final int less => _text(
      '${-less} fewer than in the period before',
      'на ${-less} менше, ніж у попередньому періоді',
    ),
  };
  String get threatTypes => _text('Types of threats', 'Типи загроз');
  String get threatTypesText => _text(
    'By the main sign of every check with a risk',
    'За головною ознакою кожної ризикованої перевірки',
  );
  String get otherTypes => _text('Other signs', 'Інші ознаки');
  String get noThreatTypes => _text(
    'No check of this period has found a risk.',
    'Жодна перевірка за цей період не виявила ризику.',
  );
  String get analyticsEmpty =>
      _text('Not enough checks yet', 'Перевірок ще замало');
  String get analyticsEmptyText => _text(
    'There were no checks in this period. The charts appear after the first one.',
    'За цей період перевірок не було. Графіки з’являться після першої.',
  );
  String get linksChecked => _text('Links checked', 'Перевірено посилань');
  String get mailsChecked => _text('Messages checked', 'Перевірено листів');
  String get passwordsChecked =>
      _text('Passwords checked', 'Перевірено паролів');
  String dangerousMail(int count) => _text(
    'Dangerous messages in your mail: $count',
    'Небезпечних листів у вашій пошті: $count',
  );
  String get openLearning => _text('Open lessons', 'До уроків');
  String get threatsDetected => _text('High risk', 'Високий ризик');
  String get couldNotTell => _text('Could not tell', 'Не вдалося визначити');
  String get riskProfile => _text('Results by risk', 'Результати за ризиком');
  String get activityOther => _text('Other checks', 'Інші перевірки');
  String get recentActivity => _text('Recent checks', 'Останні перевірки');
  String get latestWarnings => _text('Latest warnings', 'Останні попередження');
  String get noWarnings => _text(
    'No check has found a high risk yet.',
    'Жодна перевірка поки не виявила високого ризику.',
  );
  String get viewAll => _text('View all', 'Переглянути все');
  String get servicesTitle => _text('Protection sources', 'Джерела захисту');
  String get dashboardServerError => _text(
    'Server statistics are unavailable',
    'Статистика сервера недоступна',
  );
  String get dashboardServerErrorText => _text(
    'Showing the checks made on this device.',
    'Показано перевірки, зроблені на цьому пристрої.',
  );
  String get aQrCode => _text('QR code', 'QR-код');
  String get aMessage => _text('Message', 'Лист');
  String get aPassword => _text('Password', 'Пароль');
  String get aProcess => _text('Processes', 'Процеси');
  String get aLesson => _text('Lesson', 'Урок');
  String get reviewEmail => _text('Check a message', 'Перевірити лист');
  String get scanQrAction => _text('Check a QR code', 'Перевірити QR-код');
  String get checkPassword => _text('Check a password', 'Перевірити пароль');
  String get learnAction => _text('Read a lesson', 'Пройти урок');
  String get checkProcesses => _text('Check processes', 'Перевірити процеси');

  // --- Sources of protection ----------------------------------------------------

  String sourceName(ProtectionSource source) => switch (source) {
    ProtectionSource.rules => _text(
      'Rules on this device',
      'Правила на пристрої',
    ),
    ProtectionSource.server => server,
    ProtectionSource.gemini => 'Gemini API',
    ProtectionSource.gmail => 'Gmail',
    ProtectionSource.dns => _text('DNS check', 'Перевірка DNS'),
    ProtectionSource.safeBrowsing => 'Google Safe Browsing',
    ProtectionSource.blocklist => sourceBlocklist,
  };
  String get sourceBlocklist => _text('Blocklist', 'Список блокування');
  String sourceState(SourceState state) => switch (state) {
    SourceState.ready => _text('Ready', 'Готово'),
    SourceState.connected => _text('Connected', 'Підключено'),
    SourceState.verified => _text('Verified', 'Перевірено'),
    SourceState.checking => _text('Checking…', 'Перевіряємо…'),
    SourceState.stale => _text('Out of date', 'Застарів'),
    SourceState.notConfigured => _text('Not configured', 'Не налаштовано'),
    SourceState.authRequired => _text('Sign-in needed', 'Потрібна авторизація'),
    SourceState.unavailable => _text(
      'Temporarily unavailable',
      'Тимчасово недоступно',
    ),
    SourceState.error => _text('Connection error', 'Помилка підключення'),
  };
  String sourceAbout(ProtectionSource source) => switch (source) {
    ProtectionSource.rules => _text(
      'Look for signs of fraud right on this device, also without the internet. The test checks one known fraudulent address and one ordinary address.',
      'Шукають ознаки шахрайства просто на пристрої, навіть без інтернету. Тест перевіряє одну відому шахрайську адресу й одну звичайну.',
    ),
    ProtectionSource.server => _text(
      'Checks mail and links with sources that need the internet or a secret key. The test asks the server for an answer and accepts it only from AI Guardian.',
      'Перевіряє пошту й посилання через джерела, яким потрібен інтернет або секретний ключ. Тест просить сервер відповісти й приймає відповідь лише від AI Guardian.',
    ),
    ProtectionSource.gemini => _text(
      'Answers in the assistant and explains suspicious messages. “Verified” appears only after a real answer in the last 24 hours.',
      'Відповідає в помічнику й пояснює підозрілі листи. «Перевірено» з’являється лише після справжньої відповіді за останню добу.',
    ),
    ProtectionSource.gmail => _text(
      'Regularly reads new messages of your own mailbox and marks the suspicious ones. Everybody connects their own Gmail.',
      'Регулярно читає нові листи вашої скриньки й позначає підозрілі. Кожна людина підключає власний Gmail.',
    ),
    ProtectionSource.dns => _text(
      'Finds out whether the site address exists at all. The test looks up a real address and an invented one: the first must exist, the second must not.',
      'З’ясовує, чи існує адреса сайту взагалі. Тест шукає справжню й вигадану адреси: перша має існувати, друга ні.',
    ),
    ProtectionSource.safeBrowsing => _text(
      'An additional source: the list of dangerous pages by Google. The server asks Google about every address that you check and about links in messages. The list is not perfect: a dangerous site may be missing, and a safe one may be listed by mistake. The test asks about a harmless page that Google keeps in this list on purpose.',
      'Додаткове джерело: список небезпечних сторінок від Google. Сервер запитує Google про кожну адресу, яку ви перевіряєте, і про посилання з листів. Список не ідеальний: небезпечного сайту в ньому може не бути, а безпечний може потрапити туди помилково. Тест запитує про безпечну сторінку, яку Google навмисно тримає в цьому списку.',
    ),
    ProtectionSource.blocklist => _text(
      'An additional source: published lists of phishing sites. The server downloads them by itself, checks them and keeps the last good copy.',
      'Додаткове джерело: опубліковані списки фішингових сайтів. Сервер сам завантажує їх, перевіряє й зберігає останню справну копію.',
    ),
  };

  /// Why a source is not fully working, or null when there is nothing to say.
  String? sourceReason(ProtectionSource source, String code) => switch (code) {
    '' => null,
    'needs_server' => _text(
      'This part works only with an AI Guardian server.',
      'Ця частина працює лише з сервером AI Guardian.',
    ),
    'server' => _text(
      'The server does not answer, so the state is unknown.',
      'Сервер не відповідає, тому стан невідомий.',
    ),
    'old_server' => _text(
      'The server is older than the application and cannot test this source. Update it.',
      'Сервер старіший за застосунок і не вміє перевіряти це джерело. Оновіть його.',
    ),
    'server_token' => _text(
      'The server did not accept the access token.',
      'Сервер не прийняв токен доступу.',
    ),
    'server_here' => serverHere,
    'server_unreachable' => _text(
      'The server does not answer. Check whether it is running and whether this device is online.',
      'Сервер не відповідає. Перевірте, чи він запущений і чи має цей пристрій інтернет.',
    ),
    'server_failed' => serverError,
    'not_a_server' => notGuardianServer,
    'database' => _text(
      'The server answers, but its database does not. Look into the messages of the server.',
      'Сервер відповідає, але його база даних ні. Перегляньте повідомлення сервера.',
    ),
    'rules_failed' => _text(
      'The rules gave a wrong result in the test. Install the application again.',
      'Правила дали хибний результат у тесті. Встановіть застосунок ще раз.',
    ),
    'dns_invents' => _text(
      'DNS gives an address even for an invented site. This happens on Wi-Fi with a sign-in page or when the answers are replaced.',
      'DNS дає адресу навіть для вигаданого сайту. Так буває у Wi-Fi зі сторінкою входу або коли відповіді підмінюють.',
    ),
    'not_asked' => _text(
      'Google accepted the key. Ask real questions to confirm that Gemini answers.',
      'Google прийняв ключ. Поставте справжні запитання, щоб підтвердити, що Gemini відповідає.',
    ),
    'mail_not_connected' => _text(
      'Your mailbox is not connected yet.',
      'Вашу скриньку ще не підключено.',
    ),
    'test_page_not_listed' => _text(
      'Google answers, but did not recognise its own test page. The protection is not confirmed.',
      'Google відповідає, але не впізнав власну тестову сторінку. Захист не підтверджено.',
    ),
    'check_failed' => _text(
      'The last check stopped because of an unexpected failure. The mail was not checked.',
      'Остання перевірка зупинилася через неочікуваний збій. Пошту не перевірено.',
    ),
    _ => switch (source) {
      ProtectionSource.gemini => aiError(code),
      ProtectionSource.gmail => mailProblem(code),
      ProtectionSource.safeBrowsing => switch (code) {
        'invalid_key' => _text(
          'Google rejected the Safe Browsing key.',
          'Google відхилив ключ Safe Browsing.',
        ),
        'api_disabled' => _text(
          'The Safe Browsing API is switched off in the Google project of this key.',
          'У проєкті Google цього ключа не ввімкнено Safe Browsing API.',
        ),
        'permission_denied' => _text(
          'This key may not use Safe Browsing. Check its restrictions in Google Cloud.',
          'Цей ключ не має права на Safe Browsing. Перевірте його обмеження в Google Cloud.',
        ),
        'limit' => _text(
          'The limit of requests to Google is used up for now.',
          'Ліміт запитів до Google поки вичерпано.',
        ),
        'google_down' => _text(
          'Google reports a failure on its side. Try again a little later.',
          'Google повідомляє про збій на своєму боці. Спробуйте трохи пізніше.',
        ),
        'bad_request' || 'unexpected_answer' => _text(
          'Google answered differently than expected, so the protection is not confirmed. Update the server. If that does not help, report the code of the error.',
          'Google відповів не так, як очікувалося, тому захист не підтверджено. Оновіть сервер. Якщо не допоможе, повідомте код помилки.',
        ),
        _ => noInternetOnServer,
      },
      _ => noInternetOnServer,
    },
  };
  String get noInternetOnServer => _text(
    'There is no answer. Check the internet connection of the server.',
    'Відповіді немає. Перевірте інтернет на сервері.',
  );
  String get serverHere => _text(
    'This address means this very device. If the server runs on another computer, enter the address of that computer.',
    'Ця адреса означає сам цей пристрій. Якщо сервер працює на іншому комп’ютері, вкажіть адресу того комп’ютера.',
  );

  String get slowServer => _text(
    'If nobody has used the server for a while, its first answer can take up to a minute.',
    'Якщо сервером давно ніхто не користувався, перша відповідь може тривати до хвилини.',
  );

  /// The answer to a press of the button, in a few words.
  String checkResult(ProtectionSource source, SourceStatus status) =>
      source != ProtectionSource.safeBrowsing
      ? '${sourceName(source)}: ${sourceState(status.state)}'
      : switch ((status.state, status.code)) {
          (SourceState.notConfigured, _) => _text(
            'The API key is not configured',
            'API-ключ не налаштовано',
          ),
          (_, 'invalid_key' || 'permission_denied') => _text(
            'Google API authorization error',
            'Помилка авторизації Google API',
          ),
          (_, 'api_disabled') => _text(
            'The Safe Browsing API is not enabled',
            'Safe Browsing API не ввімкнено',
          ),
          (_, 'limit') => _text(
            'The limit of requests is exceeded',
            'Перевищено ліміт запитів',
          ),
          (SourceState.unavailable, _) ||
          (_, 'unreachable' || 'timeout' || 'google_down') => _text(
            'Google Safe Browsing is temporarily unavailable',
            'Google Safe Browsing тимчасово недоступний',
          ),
          (SourceState.connected || SourceState.verified, '') => _text(
            'Google Safe Browsing is connected',
            'Google Safe Browsing підключено',
          ),
          _ => _text(
            'Google gave an unexpected answer',
            'Google дав неочікувану відповідь',
          ),
        };

  /// What the person has to do, step by step.
  List<String> sourceSetup(
    ProtectionSource source, {
    required bool needsServer,
  }) => needsServer
      ? [
          _text(
            'Ask the person who runs the server for an invitation, or start your own server: docs/HOSTING.md.',
            'Попросіть запрошення в того, хто підтримує сервер, або запустіть власний: docs/HOSTING.md.',
          ),
          _text(
            'Paste it in the server settings.',
            'Вставте його в налаштуваннях сервера.',
          ),
        ]
      : switch (source) {
          ProtectionSource.safeBrowsing => [
            _text(
              'Open console.cloud.google.com and choose a project. The one for Gmail will do.',
              'Відкрийте console.cloud.google.com і виберіть проєкт. Підійде той самий, що й для Gmail.',
            ),
            _text(
              'Find “Safe Browsing API” in the API library and press Enable. It is free for non-commercial use.',
              'Знайдіть у бібліотеці API «Safe Browsing API» і натисніть Enable. Для некомерційного використання він безплатний.',
            ),
            _text(
              'Under Credentials create an API key and restrict it to the Safe Browsing API.',
              'У розділі Credentials створіть API key і обмежте його лише Safe Browsing API.',
            ),
            _text(
              'Add the line GOOGLE_SAFE_BROWSING_API_KEY=your_key to the .env file of the server, save it and press “Check again”. Never send the key to anybody.',
              'Додайте у файл .env сервера рядок GOOGLE_SAFE_BROWSING_API_KEY=ваш_ключ, збережіть його й натисніть «Перевірити знову». Нікому не надсилайте ключ.',
            ),
          ],
          ProtectionSource.gemini => [
            _text(
              'Create a key at aistudio.google.com/apikey.',
              'Створіть ключ на aistudio.google.com/apikey.',
            ),
            _text(
              'Add the line GEMINI_API_KEY=your_key to the .env file of the server, save it and press “Check again”.',
              'Додайте у файл .env сервера рядок GEMINI_API_KEY=ваш_ключ, збережіть його й натисніть «Перевірити знову».',
            ),
          ],
          ProtectionSource.blocklist => [
            _text(
              'The download is switched off on the server. Remove BLOCKLIST_SOURCES and BLOCKLIST_UPDATE_HOURS from its .env file, save it and press “Check again”.',
              'На сервері вимкнено завантаження. Приберіть BLOCKLIST_SOURCES і BLOCKLIST_UPDATE_HOURS з його файлу .env, збережіть його й натисніть «Перевірити знову».',
            ),
          ],
          _ => const [],
        };
  String get checkAgain => _text('Check again', 'Перевірити знову');
  String get setUpKey => _text('Set up the key', 'Налаштувати ключ');
  String get serverKey => _text('Key on the server', 'Ключ на сервері');
  String keyLoaded(bool loaded) =>
      loaded ? _text('found', 'знайдено') : _text('not found', 'не знайдено');
  String get apiVersion => _text('API version', 'Версія API');
  String get requestToGoogle => _text('Request to Google', 'Запит до Google');
  String requestSent(bool sent) =>
      sent ? _text('sent', 'надіслано') : _text('not sent', 'не надіслано');
  String get answerOfGoogle => _text('Answer from Google', 'Відповідь Google');
  String get noAnswer => _text('none', 'немає');
  String get lastError => _text('Last error', 'Остання помилка');
  String get askGemini =>
      _text('Ask 5 real questions', 'Поставити 5 справжніх запитань');
  String get additionalSource =>
      _text('additional source', 'додаткове джерело');
  String rulesVersion(String version) =>
      _text('version $version', 'версія $version');
  String get version => _text('Version', 'Версія');
  String get model => _text('Model', 'Модель');
  String get lastAnswer => _text('Last answer', 'Остання відповідь');
  String get assistantAnswers =>
      _text('Answers in the assistant', 'У помічнику відповідає');
  String assistantName(String provider) => provider == 'local'
      ? _text('built-in guide', 'вбудований довідник')
      : provider;
  String get testedAt => _text('Tested', 'Час перевірки');
  String get sitesInLists => _text('Dangerous sites', 'Небезпечних сайтів');
  String get ownList => _text('Own list of the server', 'Власний список');
  String listUpdated(DateTime time) =>
      _text('updated ${dateTime(time)}', 'оновлено ${dateTime(time)}');
  String listState({
    required int domains,
    required DateTime? updated,
    required bool current,
    required String error,
  }) => [
    if (updated == null)
      _text('not downloaded yet', 'ще не завантажено')
    else
      '${number(domains)}, ${listUpdated(updated)}',
    if (updated != null && !current) _text('out of date', 'застарів'),
    if (error.isNotEmpty)
      switch (error) {
        'unreachable' => _text(
          'the source does not answer',
          'джерело не відповідає',
        ),
        'refused' => _text('the source refused', 'джерело відмовило'),
        'unexpected_content' => _text(
          'the new list looked wrong and was not used',
          'новий список виглядав пошкодженим, тому його не взято',
        ),
        _ => _text('could not be saved', 'не вдалося зберегти'),
      },
  ].join('; ');
  String number(int value) => value.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => uk ? '\u00a0' : ',',
  );
  String get ownGmailTitle =>
      _text('Connect your own Gmail', 'Підключіть власний Gmail');
  String get ownGmailText => _text(
    'You sign in at Google yourself. Nobody else who uses this server sees your messages, results and history.',
    'Ви самі входите в Google. Інші користувачі цього сервера не бачать ваших листів, результатів та історії.',
  );
  String get notNow => _text('Not now', 'Не зараз');

  // --- Results ------------------------------------------------------------------

  String get scanResult => _text('Result', 'Результат перевірки');
  String get riskScore => _text('Risk', 'Ризик');
  String get checkRunning => _text('Checking…', 'Перевіряємо…');
  String get checkedAt => _text('Checked', 'Коли перевірено');
  String riskLabel(String category) => switch (category.toUpperCase()) {
    'SAFE' => _text('Low risk', 'Низький ризик'),
    'LOW' => _text('Elevated risk', 'Підвищений ризик'),
    'MEDIUM' || 'SUSPICIOUS' => _text('Suspicious', 'Підозріло'),
    'HIGH' => _text('High risk', 'Високий ризик'),
    'CRITICAL' => _text('Critical risk', 'Критичний ризик'),
    'MALICIOUS' => _text('Dangerous', 'Небезпечно'),
    _ => couldNotTell,
  };
  String verdictText(RiskLevel level) => switch (level) {
    RiskLevel.unknown => _text(
      'There are no strong signs of fraud, but nothing confirms that it is genuine either.',
      'Явних ознак шахрайства немає, але й підтвердження справжності теж.',
    ),
    RiskLevel.low => _text(
      'A trusted source confirms the address, and no signs of fraud were found.',
      'Адресу підтверджує надійне джерело, ознак шахрайства не знайдено.',
    ),
    RiskLevel.elevated => _text(
      'There are signs that need attention. Check the source before you act.',
      'Є ознаки, на які варто зважити. Перевірте джерело, перш ніж діяти.',
    ),
    RiskLevel.high => _text(
      'There are strong signs of fraud.',
      'Виявлено сильні ознаки шахрайства.',
    ),
  };
  String get levelLow => _text('Low', 'Низький');
  String get levelElevated => _text('Elevated', 'Підвищений');
  String get levelHigh => _text('High', 'Високий');
  String level(RiskLevel level) => switch (level) {
    RiskLevel.unknown => couldNotTell,
    RiskLevel.low => levelLow,
    RiskLevel.elevated => levelElevated,
    RiskLevel.high => levelHigh,
  };
  String get findingsTitle => _text('What was found', 'Що виявлено');
  String get noFindings => _text(
    'No known signs of fraud were found.',
    'Відомих ознак шахрайства не знайдено.',
  );
  String get recommendedActions => _text('What to do', 'Що робити');
  String checkName(String key) => switch (key) {
    'rules' => _text('Rules', 'Правила'),
    'blocklist' => sourceBlocklist,
    'dns' => 'DNS',
    'safe_browsing' => 'Google Safe Browsing',
    _ => key,
  };
  String checkState(String value) => switch (value) {
    'completed' => _text('checked', 'перевірено'),
    'resolved' => _text('address exists', 'адреса існує'),
    'unresolved' => _text('address does not exist', 'адреса не існує'),
    'clean' => _text('not in the threat list', 'у списку загроз немає'),
    'unsafe' => _text('in the threat list', 'є у списку загроз'),
    'stale' => _text('checked, the list is old', 'перевірено, список застарів'),
    'empty' => _text('the list is empty', 'список порожній'),
    'not_configured' => _text('not configured', 'не налаштовано'),
    'timeout' || 'unavailable' => _text('no answer', 'немає відповіді'),
    _ => value.replaceAll('_', ' '),
  };
  String modelText(int percent) => _text(
    'The statistical model gives this site address a $percent% similarity to phishing addresses. This is an estimate, not a confirmed threat, and it does not change the verdict.',
    'Статистична модель оцінює схожість цієї адреси на фішингові у $percent%. Це припущення, а не підтверджена загроза, і воно не змінює висновок.',
  );
  String get openLink => _text('Open link', 'Відкрити посилання');
  String get openAnyway => _text('Open anyway', 'Усе одно відкрити');
  String get riskyLinkTitle =>
      _text('This link looks dangerous', 'Це посилання схоже на небезпечне');
  String get riskyLinkText => _text(
    'The check found signs of risk. Open it only if you are sure who sent it.',
    'Перевірка виявила ознаки ризику. Відкривайте, лише якщо впевнені у відправнику.',
  );
  String get unknownLinkTitle =>
      _text('Open an unconfirmed address?', 'Відкрити непідтверджену адресу?');
  String get unknownLinkText => _text(
    'The check could not confirm this site. Do not enter passwords or card details there.',
    'Перевірка не змогла підтвердити цей сайт. Не вводьте там паролі та дані картки.',
  );
  String get couldNotOpenLink =>
      _text('Could not open the link.', 'Не вдалося відкрити посилання.');
  String get copyReport => _text('Copy report', 'Копіювати звіт');
  String get rulesRunning =>
      _text('Rules on this device', 'Правила на цьому пристрої');
  String get serverRunning =>
      _text('Server: DNS and threat lists', 'Сервер: DNS і списки загроз');

  // --- Links --------------------------------------------------------------------

  String get linkSubtitle => _text(
    'Check a web address before you open it.',
    'Перевірте вебадресу, перш ніж відкривати її.',
  );
  String get scanUrlLabel => _text('Website address', 'Адреса вебсайту');
  String get scanUrlHint => 'https://example.com';
  String get scanUrlAction => _text('Check address', 'Перевірити адресу');
  String get pasteFromClipboard =>
      _text('Paste from clipboard', 'Вставити з буфера обміну');
  String get clear => _text('Clear', 'Очистити');
  String get clipboardEmpty =>
      _text('The clipboard has no text.', 'У буфері обміну немає тексту.');
  String get clipboardReadError => _text(
    'Could not read the clipboard. Paste the address manually.',
    'Не вдалося прочитати буфер обміну. Вставте адресу вручну.',
  );
  String get invalidUrl => _text(
    'Enter a valid HTTP or HTTPS web address.',
    'Введіть коректну вебадресу з HTTP або HTTPS.',
  );
  String get linkPrivacyDevice => _text(
    'The address stays on this device. The history keeps only the site name.',
    'Адреса не залишає цей пристрій. В історії зберігається лише назва сайту.',
  );
  String get linkPrivacyServer => _text(
    'The address is sent to your server, which also asks Google about it when Safe Browsing is connected. The history keeps only the site name.',
    'Адреса надсилається на ваш сервер. Якщо підключено Safe Browsing, він запитує Google про неї. В історії зберігається лише назва сайту.',
  );
  String get takePart =>
      _text('Take part in the check', 'Беруть участь у перевірці');
  String get recentLinks => _text('Recent links', 'Останні посилання');
  String get howItWorks => _text('What is checked', 'Що перевіряється');
  String get resultWaiting => _text(
    'The level of risk, the signs that were found and advice will appear here.',
    'Тут з’являться рівень ризику, знайдені ознаки й поради.',
  );
  List<String> get qrChecks => uk
      ? const [
          'Посилання: підробки, скорочені адреси й небезпечні завантаження',
          'Приховані команди, що спрацьовують під час відкриття',
          'Платежі криптовалютою, які не можна скасувати',
          'Дії на пристрої: дзвінок, повідомлення, підключення до Wi\u2011Fi',
        ]
      : const [
          'Links: imitations, shortened addresses and dangerous downloads',
          'Hidden commands that start when they are opened',
          'Cryptocurrency payments, which cannot be undone',
          'Actions on the device: a call, a message, joining Wi\u2011Fi',
        ];
  List<String> get passwordFacts => uk
      ? const [
          'Довжина та різноманітність символів',
          'Поширені паролі, слова, дати й послідовності',
          'Схожість із назвою сервісу або з іншим вашим паролем',
          'Відомі витоки, лише коли ви натиснете кнопку',
        ]
      : const [
          'Length and variety of characters',
          'Common passwords, words, dates and sequences',
          'Similarity to the name of a service or to your other password',
          'Known leaks, only when you press the button',
        ];
  List<String> get linkChecks => uk
      ? const [
          'Підробки під банки, пошту й відомі сервіси',
          'Літери, схожі на латинські, та приховані символи',
          'Скорочені адреси й приховані переходи',
          'Завантаження програм і з’єднання без шифрування',
        ]
      : const [
          'Imitations of banks, delivery companies and known services',
          'Letters that only look Latin, and hidden characters',
          'Shortened addresses and hidden redirects',
          'Program downloads and connections without encryption',
        ];

  // --- Messages -----------------------------------------------------------------

  String get emailSubtitle => _text(
    'Check an email or a chat message for signs of fraud.',
    'Перевірте лист або повідомлення на ознаки шахрайства.',
  );
  String get sender => _text('Sender', 'Відправник');
  String get senderHint => 'name@example.com';
  String get subject => _text('Subject', 'Тема');
  String get message => _text('Message', 'Текст повідомлення');
  String get emailBodyHint => _text(
    'Paste the message text together with its links.',
    'Вставте текст повідомлення разом із посиланнями.',
  );
  String get emailHeaders => _text('Technical headers', 'Технічні заголовки');
  String get emailHeadersHint => _text(
    'Optional. In your mail program choose “Show original” and paste the headers to check SPF, DKIM and DMARC.',
    'Необов’язково. У поштовій програмі виберіть «Показати оригінал» і вставте заголовки, щоб перевірити SPF, DKIM і DMARC.',
  );
  String get analyzeEmail => _text('Check message', 'Перевірити повідомлення');
  String get emailInputRequired => _text(
    'Add a sender, a subject or a message.',
    'Додайте відправника, тему або текст.',
  );
  String get emailPrivacyDevice => _text(
    'The message stays on this device and is not saved.',
    'Повідомлення не залишає цей пристрій і не зберігається.',
  );
  String get emailPrivacyServer => _text(
    'The message is sent to your server for the check and is not saved. When Safe Browsing is connected, the server asks Google about the links in it.',
    'Повідомлення надсилається на ваш сервер для перевірки й не зберігається. Якщо підключено Safe Browsing, сервер запитує Google про посилання з нього.',
  );

  // --- Gmail ----------------------------------------------------------------------

  String get mailTitle => _text('Gmail protection', 'Захист Gmail');
  String get manualMailCheck =>
      _text('Check one message yourself', 'Перевірити один лист вручну');
  String get mailNeedsServer => _text(
    'Regular checks need an AI Guardian server: your own or one whose address you were given. It keeps the Google permission out of the application.',
    'Для автоматичної перевірки потрібен сервер AI Guardian: власний або той, адресу якого вам дали. На ньому, а не в застосунку, зберігається дозвіл Google.',
  );
  String get serverSettings => _text('Server settings', 'Налаштування сервера');
  String get mailNotConfigured => _text(
    'The server is not prepared for Gmail yet',
    'Сервер ще не підготовлено до Gmail',
  );
  String mailMissing(List<String> names) => _text(
    'Missing in the .env file of the server: ${names.join(', ')}. The steps are in docs/GMAIL_SETUP.md.',
    'У файлі .env сервера бракує: ${names.join(', ')}. Усі кроки описано в docs/GMAIL_SETUP.md.',
  );
  String get mailInvitation => _text(
    'After you sign in at Google, new mail is regularly checked for fraud while AI Guardian is open. Messages that arrive in between are checked at the next start. Only the suspicious ones are shown.',
    'Після входу в Google нові листи регулярно перевіряються на ознаки шахрайства, поки AI Guardian відкритий. Ті, що надійдуть між запусками, перевіряться під час наступного. Показуються лише підозрілі.',
  );
  String get mailReadOnly => _text(
    'Reading only. Messages cannot be sent, changed or deleted.',
    'Лише читання. Надсилати, змінювати чи видаляти листи неможливо.',
  );
  String get mailNotStored => _text(
    'The text of messages is not saved. For suspicious ones the sender, the subject and the signs are kept.',
    'Текст листів не зберігається. Для підозрілих залишаються відправник, тема й ознаки.',
  );
  String get mailRevocable => _text(
    'You can disconnect at any time. The permission and the findings are then deleted.',
    'Від’єднати пошту можна будь-коли. Тоді дозвіл і знахідки видаляються.',
  );
  String get mailServerOwner => _text(
    'The permission and the findings are kept on the server. Its owner could read them, so connect only to a server you trust.',
    'Дозвіл і знахідки зберігаються на сервері. Його власник технічно може їх прочитати, тож підключайтеся лише до сервера, якому довіряєте.',
  );
  String get mailCode => _text('Code from the browser', 'Код із браузера');
  String get mailCodeText => _text(
    'Google has agreed. Enter the 6 digits that the browser shows. They prove that you signed in yourself.',
    'Google надав дозвіл. Введіть 6 цифр, які показує браузер. Вони підтверджують, що входили саме ви.',
  );
  String get confirm => _text('Confirm', 'Підтвердити');
  String get startAgain => _text('Start again', 'Почати знову');
  String get connectGmail => _text('Connect Gmail', 'Підключити Gmail');
  String get reconnectGmail => _text('Sign in again', 'Увійти знову');
  String get disconnectGmail => _text('Disconnect Gmail', 'Від’єднати Gmail');
  String get disconnect => _text('Disconnect', 'Від’єднати');
  String get allow => _text('Allow', 'Дозволити');
  String get disconnectGmailText => _text(
    'The server will end the access at Google and delete the list of suspicious messages. The messages themselves stay in Gmail.',
    'Сервер скасує доступ у Google і видалить список підозрілих листів. Самі листи залишаться в Gmail.',
  );
  String get gmailDisconnected => _text(
    'Gmail is disconnected, the access has ended',
    'Gmail від’єднано, доступ скасовано',
  );
  String get gmailDisconnectedHere => _text(
    'Gmail is disconnected here. Google did not confirm the end of the access; check myaccount.google.com/permissions.',
    'Тут Gmail від’єднано. Google не підтвердив скасування доступу; перевірте myaccount.google.com/permissions.',
  );
  String get mailSignIn => _text(
    'Finish signing in on the Google page in the browser, then come back. If Google blocks the access, ask the owner of the server to add your address to the test users.',
    'Завершіть вхід на сторінці Google у браузері й поверніться сюди. Якщо Google блокує доступ, попросіть власника сервера додати вашу адресу до тестових користувачів.',
  );
  String get mailOpenSignIn =>
      _text('Open the Google page again', 'Відкрити сторінку Google ще раз');
  String get mailActive => _text('Connected', 'Підключено');
  String get mailExpired => _text('Sign in again', 'Потрібен повторний вхід');
  String get mailNeverChecked => _text('Not checked yet', 'Ще не перевірялася');
  String get mailLastCheck => _text('Last check', 'Остання перевірка');
  String get mailChecked => _text('Checked', 'Перевірено листів');
  String get mailThreats => _text('Dangerous', 'Небезпечні');
  String get mailSuspicious => _text('Doubtful', 'Сумнівні');
  String get checkMail => _text('Check now', 'Перевірити зараз');
  String get mailChecking => _text('Checking mail…', 'Перевіряємо пошту…');
  String get mailAuto => _text(
    'Check new messages automatically',
    'Автоматично перевіряти нові листи',
  );
  String get mailAutoText => _text(
    'The server only reads messages. It never opens links or attachments.',
    'Сервер лише читає листи. Він не відкриває посилання та вкладення.',
  );
  String get mailInterval => _text('How often', 'Як часто');
  String everyMinutes(int minutes) => minutes < 60
      ? _text('Every $minutes minutes', 'Кожні $minutes хвилин')
      : minutes == 60
      ? _text('Every hour', 'Щогодини')
      : _text('Every ${minutes ~/ 60} hours', 'Кожні ${minutes ~/ 60} години');
  String get mailNotify => _text(
    'Notify about dangerous messages',
    'Сповіщати про небезпечні листи',
  );
  String get mailNotifyText => _text(
    'A phone may delay the check to save the battery. On a computer the application must be open.',
    'Телефон може відкладати перевірку, щоб берегти батарею. На комп’ютері застосунок має бути відкритий.',
  );
  String get mailNotifyInBrowser => _text(
    'They come only while this page is open in the browser.',
    'Вони надходять, лише поки ця сторінка відкрита в браузері.',
  );
  String get notificationsBlocked => _text(
    'Notifications are not allowed. Allow them in the system settings.',
    'Сповіщення заборонено. Дозвольте їх у налаштуваннях системи.',
  );
  String get mailAi => _text(
    'Explain suspicious messages with Gemini',
    'Пояснювати підозрілі листи за допомогою Gemini',
  );
  String get mailAiText => _text(
    'Only suspicious messages are sent, without codes, addresses of people and full links.',
    'Надсилаються лише підозрілі листи, без кодів, адрес людей і повних посилань.',
  );
  String get mailAiMissing => _text(
    'There is no Gemini key on the server.',
    'На сервері немає ключа Gemini.',
  );
  String get mailAiTitle => _text(
    'Send suspicious messages to Google Gemini?',
    'Надсилати підозрілі листи до Google Gemini?',
  );
  String get mailAiConsent => _text(
    'The sender, the subject and up to 4,000 characters of the text go to Gemini. Codes, card numbers, addresses of people and the ends of links are removed first.\n\nWith a free API key Google may use this text to improve its products. Ordinary messages are never sent. You can turn this off at any time; the explanations are then deleted.',
    'До Gemini потраплять відправник, тема та до 4000 символів тексту. Коди, номери карток, адреси людей і кінцівки посилань спочатку вилучаються.\n\nЗ безкоштовним ключем Google може використовувати цей текст для покращення своїх продуктів. Звичайні листи ніколи не надсилаються. Вимкнути це можна будь-коли, тоді пояснення видаляться.',
  );
  String get mailSettings =>
      _text('How the check works', 'Як працює перевірка');
  String get mailClean => _text('Nothing suspicious', 'Нічого підозрілого');
  String get mailFindings => _text('Suspicious messages', 'Підозрілі листи');
  String get clearMailFindings => _text('Clear the list', 'Очистити список');
  String get clearMailFindingsText => _text(
    'The findings will be deleted from the server. The messages stay in Gmail.',
    'Знахідки буде видалено із сервера. Листи залишаться в Gmail.',
  );
  String get mailNothingChecked => _text(
    'Suspicious messages will appear here after the first check.',
    'Тут з’являться підозрілі листи після першої перевірки.',
  );
  String get mailNothingFound => _text(
    'No signs of fraud were found in the checked messages. This is not a guarantee, so stay careful.',
    'У перевірених листах ознак шахрайства не знайдено. Це не гарантія, тому будьте уважні.',
  );
  String get noSubject => _text('(no subject)', '(без теми)');
  String get mailLinksLead => _text('Links lead to', 'Посилання ведуть на');
  String get mailAdvice => _text(
    'Do not follow the links and do not answer. Open the site of the service yourself.',
    'Не переходьте за посиланнями й не відповідайте. Відкрийте сайт сервісу самостійно.',
  );
  String get explainWithGemini =>
      _text('Explain with Gemini', 'Пояснити з Gemini');
  String get removeFinding =>
      _text('Remove from the list', 'Прибрати зі списку');
  String get aiAnswer => _text('AI answer', 'Відповідь AI');
  String get mailAiLevel => _text('Danger', 'Небезпека');
  String aiRisk(String level) => switch (level) {
    'high' => _text('High', 'Висока'),
    'medium' => _text('Medium', 'Середня'),
    'low' => _text('Low', 'Низька'),
    _ => '',
  };
  String get mailAiSigns => _text('Signs', 'Ознаки');
  String get mailAiLinks => _text('Links', 'Посилання');
  String get mailAiReasoning => _text('Why', 'Чому');
  String get whatToDo => _text('What to do', 'Що робити');
  String get mailChannel => _text('Dangerous messages', 'Небезпечні листи');
  String mailThreatTitle(int count) => count == 1
      ? _text('A dangerous message was found', 'Знайдено небезпечний лист')
      : _text(
          'Dangerous messages found: $count',
          'Знайдено небезпечних листів: $count',
        );
  String get mailThreatText => _text(
    'Do not open it before you look at the signs in AI Guardian.',
    'Не відкривайте його, доки не переглянете ознаки в AI Guardian.',
  );

  /// The reason of a failed mail check, or null for an unknown code.
  String? mailProblem(String code) => switch (code) {
    'not_configured' => mailNotConfigured,
    'access_expired' => _text(
      'Google no longer accepts the permission. Sign in again. For an application in testing Google ends it after 7 days.',
      'Google більше не приймає дозвіл. Увійдіть знову. Для застосунку в режимі тестування Google скасовує його через 7 днів.',
    ),
    'wrong_client' => _text(
      'Google rejected the settings of the server. Check GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET.',
      'Google відхилив налаштування сервера. Перевірте GOOGLE_CLIENT_ID і GOOGLE_CLIENT_SECRET.',
    ),
    'google_unreachable' => _text(
      'Google did not answer. The mail was not checked; the server will try again.',
      'Google не відповів. Пошту не перевірено; сервер спробує ще раз.',
    ),
    'google_limit' => _text(
      'Google limits the number of requests. The mail was not checked; try again in a few minutes.',
      'Google обмежив кількість запитів. Пошту не перевірено; спробуйте за кілька хвилин.',
    ),
    'api_disabled' => _text(
      'The Gmail API is switched off in the Google Cloud project of the server.',
      'У проєкті Google Cloud цього сервера не ввімкнено Gmail API.',
    ),
    'scope_missing' => _text(
      'Google did not give the permission to read mail. Sign in again and keep the tick at this permission.',
      'Google не надав дозволу на читання пошти. Увійдіть знову й залиште позначку біля цього дозволу.',
    ),
    'wrong_code' => _text(
      'This is not the code from the browser. After 5 mistakes the sign-in starts again.',
      'Це не той код, що в браузері. Після 5 помилок вхід доведеться почати знову.',
    ),
    'sign_in_expired' => _text(
      'This sign-in is over. Start it again.',
      'Цей вхід уже завершено. Почніть його знову.',
    ),
    'check_failed' => sourceReason(ProtectionSource.gmail, code),
    'consent_missing' => _text(
      'First allow sending suspicious messages to Gemini.',
      'Спочатку дозвольте надсилати підозрілі листи до Gemini.',
    ),
    'not_connected' => _text(
      'This mailbox is no longer connected.',
      'Цю пошту вже від’єднано.',
    ),
    'not_found' => _text(
      'The message is no longer in Gmail.',
      'Цього листа вже немає в Gmail.',
    ),
    _ => null,
  };

  // --- QR -----------------------------------------------------------------------

  String get qrSubtitle => _text(
    'See what a QR code contains before you act on it.',
    'Дізнайтеся, що містить QR-код, перш ніж діяти.',
  );
  String get cameraTab => _text('Camera', 'Камера');
  String get imageTab => _text('Photo or text', 'Фото або текст');
  String get cameraHint =>
      _text('Point the camera at the code', 'Наведіть камеру на код');
  String get scanAnother => _text('Scan another code', 'Сканувати інший код');
  String get cameraDenied =>
      _text('Camera access is not allowed', 'Немає доступу до камери');
  String get cameraDeniedText => _text(
    'Allow the camera in the system settings, or choose an image with the code.',
    'Дозвольте камеру в налаштуваннях системи або виберіть зображення з кодом.',
  );
  String get cameraDeniedInBrowser => _text(
    'Allow the camera for this page next to its address in the browser, or choose an image with the code.',
    'Дозвольте камеру для цієї сторінки біля її адреси в браузері або виберіть зображення з кодом.',
  );
  String get openSettings => _text('Open settings', 'Відкрити налаштування');
  String get cameraFailed =>
      _text('The camera is not available', 'Камера недоступна');
  String get cameraFailedText => _text(
    'It may be used by another application. Try again or choose an image.',
    'Можливо, її використовує інша програма. Спробуйте ще або виберіть зображення.',
  );
  String get startingCamera =>
      _text('Starting the camera…', 'Вмикаємо камеру…');
  String get chooseQrImage => _text('Choose an image', 'Вибрати зображення');
  String get pasteQrImage => _text('Paste an image', 'Вставити зображення');
  String pasteQrImageHint(TargetPlatform system) => switch (system) {
    TargetPlatform.macOS => _text(
      'Copy a part of the screen with Ctrl + Cmd + Shift + 4 and paste it here.',
      'Скопіюйте частину екрана через Ctrl + Cmd + Shift + 4 і вставте її сюди.',
    ),
    TargetPlatform.linux => _text(
      'Copy a screenshot and paste it here.',
      'Скопіюйте знімок екрана і вставте його сюди.',
    ),
    _ => _text(
      'Take a screenshot with Win + Shift + S and paste it here.',
      'Зробіть знімок екрана через Win + Shift + S і вставте його сюди.',
    ),
  };
  String get noClipboardImage =>
      _text('The clipboard has no image.', 'У буфері обміну немає зображення.');
  String get dropQrImage => _text(
    'Drop an image with a QR code here',
    'Перетягніть сюди зображення з QR-кодом',
  );
  String get qrFromGallery => _text(
    'Choose a photo or a screenshot with a QR code',
    'Виберіть фото або знімок екрана з QR-кодом',
  );
  String get qrPreview => _text('The checked picture', 'Перевірене зображення');
  String get decodingImage =>
      _text('Looking for a code…', 'Шукаємо код на зображенні…');
  String get switchCamera => _text('Switch camera', 'Змінити камеру');
  String get toggleFlash => _text('Flashlight', 'Ліхтарик');
  String get decodedContent => _text('Code content', 'Вміст коду');
  String get qrContentHint => _text(
    'Or paste the text or address from the code',
    'Або вставте текст чи адресу з коду',
  );
  String get analyzeQr => _text('Check content', 'Перевірити вміст');
  String get qrEmpty =>
      _text('Enter the content of the code.', 'Введіть вміст коду.');
  String get qrTooLong => _text(
    'The content is longer than 10,000 characters.',
    'Вміст довший за 10 000 символів.',
  );
  String get qrImageNotFound => _text(
    'No QR code was found in this image. Try a sharper picture where the whole code is visible.',
    'На цьому зображенні QR-код не знайдено. Спробуйте чіткіший знімок, де видно весь код.',
  );
  String get qrTextUnreadable => _text(
    'The code was found, but its text uses an encoding that cannot be read. Do not open it in another application unless you trust its source.',
    'Код знайдено, але його текст записано в кодуванні, яке не вдалося прочитати. Не відкривайте його в інших програмах, якщо не довіряєте джерелу.',
  );
  String get qrImageReadError => _text(
    'This file could not be read as an image.',
    'Не вдалося прочитати цей файл як зображення.',
  );
  String get qrImageTooLarge =>
      _text('The image is larger than 25 MB.', 'Зображення більше за 25 МБ.');
  String get qrNeverOpens => _text(
    'AI Guardian never opens the content of a code by itself.',
    'AI Guardian ніколи не відкриває вміст коду самостійно.',
  );
  String get noCameraHere => _text(
    'In this program codes are read from images. The camera works on a phone, on a Mac and in the browser version.',
    'У цій програмі коди зчитуються із зображень. Камера працює на телефоні, на Mac і у версії для браузера.',
  );

  // --- Passwords ------------------------------------------------------------------

  String get passwordSubtitle => _text(
    'Find out how easy a password is to guess and whether it has leaked.',
    'Дізнайтеся, чи легко вгадати пароль і чи потрапив він у витоки.',
  );
  String get passwordService =>
      _text('Site or service (optional)', 'Сайт або сервіс (необов’язково)');
  String get clearPassword => _text('Clear the fields', 'Очистити поля');
  String get securityScore => _text('Security score', 'Оцінка безпеки');
  String get passwordLabel =>
      _text('Password to check', 'Пароль для перевірки');
  String get showPassword => _text('Show password', 'Показати пароль');
  String get hidePassword => _text('Hide password', 'Приховати пароль');
  String get passwordWaiting => _text(
    'Start typing and the estimate appears at once.',
    'Почніть вводити пароль, і оцінка з’явиться одразу.',
  );
  String strength(PasswordStrength strength) => switch (strength) {
    PasswordStrength.veryWeak => _text('Very weak', 'Дуже слабкий'),
    PasswordStrength.weak => _text('Weak', 'Слабкий'),
    PasswordStrength.moderate => _text('Medium', 'Середній'),
    PasswordStrength.strong => _text('Strong', 'Сильний'),
    PasswordStrength.veryStrong => _text('Very strong', 'Дуже сильний'),
  };
  String characters(int count) => _count(
    count,
    en: ('character', 'characters'),
    uk: ('символ', 'символи', 'символів'),
  );
  String get lowercase => _text('Lowercase letters', 'Малі літери');
  String get uppercase => _text('Uppercase letters', 'Великі літери');
  String get digits => _text('Digits', 'Цифри');
  String get symbols => _text('Symbols', 'Спеціальні символи');
  String finding(PasswordFinding finding, {required bool showFragment}) {
    final fragment = finding.fragment;
    final text = switch (finding.issue) {
      PasswordIssue.common => _text(
        'This is on the list of the most common passwords. It is tried first.',
        'Є у списку найпоширеніших паролів. Його перевіряють першим.',
      ),
      PasswordIssue.commonVariant => _text(
        'A simple variant of a common password. Such changes are tried automatically.',
        'Простий варіант поширеного пароля. Такі зміни перебирають автоматично.',
      ),
      PasswordIssue.sameService => _text(
        'Contains the name of ${finding.service}, the service it is meant for. That is the first thing to guess.',
        'Містить назву ${finding.service} — сервісу, для якого він призначений. Це вгадують насамперед.',
      ),
      PasswordIssue.service => _text(
        'Resembles the name of ${finding.service}. This does not mean it is used there, but such words are in every guessing list.',
        'Схожий на назву ${finding.service}. Це не означає, що він там використовується, але такі слова є в кожному списку для підбору.',
      ),
      PasswordIssue.template => _text(
        'A usual recipe: a word, a year or digits, a symbol. Programs try such recipes first.',
        'Звична схема: слово, рік або цифри, знак. Такі схеми програми перебирають насамперед.',
      ),
      PasswordIssue.repeated => _text(
        'Contains repeated characters.',
        'Містить повтори символів.',
      ),
      PasswordIssue.sequence => _text(
        'Contains a sequence of letters or digits.',
        'Містить послідовність літер або цифр.',
      ),
      PasswordIssue.keyboard => _text(
        'Contains neighbouring keys.',
        'Містить сусідні клавіші.',
      ),
      PasswordIssue.date => _text(
        'Contains a date. Birthdays and anniversaries are easy to guess.',
        'Містить дату. Дні народження та річниці легко вгадати.',
      ),
      PasswordIssue.year => _text(
        'Contains a year. There are only about a hundred of them to try.',
        'Містить рік. Перебрати потрібно лише близько сотні варіантів.',
      ),
      PasswordIssue.substituted => _text(
        'Letters replaced with look-alikes, such as @ for a, hardly help.',
        'Заміна літер на схожі знаки, як-от @ замість a, майже не допомагає.',
      ),
      PasswordIssue.reversed => _text(
        'A common word written backwards.',
        'Поширене слово, написане навпаки.',
      ),
      PasswordIssue.commonWord => _text(
        'Contains a common word or name.',
        'Містить поширене слово або ім’я.',
      ),
      PasswordIssue.short => _text(
        'Shorter than 12 characters.',
        'Коротший за 12 символів.',
      ),
      PasswordIssue.lowVariety => _text(
        'Uses few kinds of characters.',
        'Використовує мало різних видів символів.',
      ),
    };
    return showFragment && fragment.isNotEmpty ? '«$fragment»: $text' : text;
  }

  String crackEstimate({
    required int bits,
    required double fast,
    required double slow,
  }) => _text(
    'About $bits bits after taking habits into account. If a site leaks its database, guessing takes about ${duration(fast)} with weak protection and ${duration(slow)} with good protection.',
    'Приблизно $bits біт з урахуванням людських звичок. Якщо базу сайту вкрадуть, підбір триватиме: за слабкого захисту — ${duration(fast)}, за надійного — ${duration(slow)}.',
  );
  String get crackLeaked => _text(
    'Length and symbols do not matter now: the password is already in the lists that attackers use.',
    'Довжина та знаки вже не мають значення: пароль є у списках, якими користуються зловмисники.',
  );

  /// A rounded length of time, from seconds to centuries.
  String duration(double seconds) {
    if (seconds < 1) return _text('less than a second', 'менше секунди');
    if (seconds < 60) {
      return _count(
        seconds.round(),
        en: ('second', 'seconds'),
        uk: ('секунда', 'секунди', 'секунд'),
      );
    }
    if (seconds < 3600) {
      return _count(
        (seconds / 60).round(),
        en: ('minute', 'minutes'),
        uk: ('хвилина', 'хвилини', 'хвилин'),
      );
    }
    if (seconds < 86400) {
      return _count(
        (seconds / 3600).round(),
        en: ('hour', 'hours'),
        uk: ('година', 'години', 'годин'),
      );
    }
    if (seconds < 86400 * 365) {
      return _count(
        (seconds / 86400).round(),
        en: ('day', 'days'),
        uk: ('день', 'дні', 'днів'),
      );
    }
    if (seconds < 86400 * 36500) {
      return _count(
        (seconds / (86400 * 365)).round(),
        en: ('year', 'years'),
        uk: ('рік', 'роки', 'років'),
      );
    }
    return _text('more than a century', 'понад століття');
  }

  String get noIssues => _text(
    'No predictable patterns were found.',
    'Передбачуваних частин не знайдено.',
  );
  String get heuristicDisclosure => _text(
    'This is an estimate, not a guarantee: nobody can know every list of attackers.',
    'Це приблизна оцінка, а не гарантія: усіх списків зловмисників не знає ніхто.',
  );
  String get passwordPrivacy => _text(
    'The password stays on this device and is not saved. Only the leak check sends a part of its hash.',
    'Пароль залишається на пристрої й не зберігається. Лише перевірка витоків надсилає частину його хешу.',
  );
  List<String> passwordAdvice(PasswordStrength strength) => [
    if (strength.index < PasswordStrength.strong.index)
      _text(
        'Take a random password of 16 or more characters, or a phrase of five unrelated words.',
        'Візьміть випадковий пароль від 16 символів або фразу з п’яти не пов’язаних слів.',
      ),
    _text(
      'Use a different password for every account and keep them in a password manager.',
      'Для кожного акаунта потрібен свій пароль. Зберігайте їх у менеджері паролів.',
    ),
  ];

  String get weakSpots => _text('Weak spots', 'Слабкі місця');
  String get leaksTitle => _text('Leaks', 'Витоки паролів');
  String get checkLeaks => _text('Check for leaks', 'Перевірити на витоки');
  String get repeatCheck => _text('Check again', 'Перевірити ще раз');
  String get leakPrivacy => _text(
    'Have I Been Pwned receives only the first 5 of 40 characters of the hash. The comparison happens on your device.',
    'Have I Been Pwned отримує лише перші 5 із 40 знаків хешу. Порівняння відбувається на вашому пристрої.',
  );
  String leakFound(int count) => _text(
    'Found in leaks: ${grouped(count)} times',
    'Знайдено у витоках: ${grouped(count)} разів',
  );
  String get leakFoundText => _text(
    'Do not use this password anywhere. Change it wherever it is set.',
    'Не використовуйте цей пароль ніде. Змініть його всюди, де він установлений.',
  );
  String get leakNotFound =>
      _text('Not found in known leaks', 'У відомих витоках не знайдено');
  String get leakNotFoundText => _text(
    'This does not prove the password is safe: new leaks appear all the time.',
    'Це не доводить, що пароль безпечний: нові витоки з’являються постійно.',
  );
  String get leakUnknown =>
      _text('Could not check for leaks', 'Не вдалося перевірити витоки');
  String get leakUnknownText => _text(
    'Have I Been Pwned did not answer. The password may still be in a leak.',
    'Сервіс Have I Been Pwned не відповів. Пароль усе одно може бути у витоках.',
  );

  /// 2 254 650 instead of 2254650.
  String grouped(int number) => number.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => '\u00a0',
  );

  String get comparePasswords => _text(
    'Is it like another password of yours?',
    'Чи схожий він на інший ваш пароль?',
  );
  String get otherPassword => _text('Another password', 'Інший пароль');
  String get otherPasswordHint => _text(
    'Compared only here and never saved.',
    'Порівнюється лише тут і ніде не зберігається.',
  );
  String likeness(PasswordLikeness likeness) => switch (likeness) {
    PasswordLikeness.same => _text(
      'The same password. If one site leaks it, both accounts are at risk.',
      'Той самий пароль. Якщо його вкрадуть з одного сайту, під загрозою обидва акаунти.',
    ),
    PasswordLikeness.variant => _text(
      'Too similar. Knowing one of them, a program quickly finds the other.',
      'Надто схожі. Знаючи один, програма швидко знайде інший.',
    ),
    PasswordLikeness.different => _text(
      'The passwords are different.',
      'Паролі різні.',
    ),
  };

  String get generatorTitle => _text('Create a password', 'Створити пароль');
  String get generatorText => _text(
    'A random password made on this device.',
    'Випадковий пароль, створений на цьому пристрої.',
  );
  String get generate => _text('Create another', 'Створити інший');
  String get passwordLength => _text('Length', 'Довжина');
  String get passwordHidden =>
      _text('The password is hidden', 'Пароль приховано');
  String get includeSymbols =>
      _text('Special characters', 'Спеціальні символи');
  String get passwordCopied => _text(
    'Password copied. The clipboard is cleared in 60 seconds.',
    'Пароль скопійовано. Буфер обміну очиститься через 60 секунд.',
  );
  String get passwordCopiedOnPhone => _text(
    'Password copied. Come back here in a minute: the phone lets the app clear the clipboard only while it is open.',
    'Пароль скопійовано. Поверніться сюди за хвилину: телефон дозволяє очистити буфер обміну лише з відкритого застосунку.',
  );
  String get passwordCopiedInBrowser => _text(
    'Password copied. A page cannot clear the clipboard, so copy something else afterwards.',
    'Пароль скопійовано. Сторінка не може очистити буфер обміну, тому скопіюйте потім щось інше.',
  );

  // --- Assistant ------------------------------------------------------------------

  String get assistantSubtitle => _text(
    'Ask about digital safety or anything else.',
    'Запитуйте про цифрову безпеку або про будь-що інше.',
  );
  String get assistantLocal => _text(
    'Built-in guide: prepared answers, not AI. To get real AI answers, connect Gemini.',
    'Вбудований довідник: готові відповіді, а не AI. Щоб отримувати справжні відповіді AI, підключіть Gemini.',
  );
  String get assistantServer => _text(
    'Questions go through your server to the AI provider. AI can be wrong, so verify important advice. Do not send passwords or codes.',
    'Запитання йдуть через ваш сервер до провайдера AI. AI може помилятися, перевіряйте важливі поради. Не надсилайте паролі та коди.',
  );
  String get connectGemini => _text('Connect Gemini', 'Підключити Gemini');
  String get assistantHint => _text('Ask a question…', 'Поставте запитання…');
  String get send => _text('Send', 'Надіслати');
  String get assistantThinking =>
      _text('Preparing an answer…', 'Готуємо відповідь…');
  String get assistantEmptyTitle =>
      _text('What would you like to know?', 'Що ви хочете дізнатися?');
  String get assistantEmpty => _text(
    'Ask about a suspicious message, account protection or any other topic. The conversation is not saved.',
    'Запитайте про підозрілий лист, захист акаунта чи іншу тему. Розмова ніде не зберігається.',
  );
  String get newConversation => _text('New dialog', 'Новий діалог');
  String get earlierConversations =>
      _text('Dialogs of this session', 'Діалоги цього сеансу');
  String get answerTruncated => _text(
    'The answer reached the length limit. Ask to continue.',
    'Відповідь досягла обмеження довжини. Попросіть продовжити.',
  );
  String get copyCode => _text('Copy the code', 'Скопіювати код');

  /// The reason of an AI failure by its code from the server.
  String? aiError(String code) => switch (code) {
    'not_configured' => _text(
      'No AI key on the server. Add GEMINI_API_KEY to the .env file of the server.',
      'На сервері немає ключа AI. Додайте GEMINI_API_KEY у файл .env сервера.',
    ),
    'invalid_key' => _text(
      'Google rejected the API key. Check it or create a new one in Google AI Studio.',
      'Google відхилив API-ключ. Перевірте його або створіть новий у Google AI Studio.',
    ),
    'permission_denied' => _text(
      'The Google project of this key has no access to Gemini. Check its status in Google AI Studio.',
      'Проєкт Google цього ключа не має доступу до Gemini. Перевірте його стан у Google AI Studio.',
    ),
    'payment_required' => _text(
      'The prepaid credits of the AI account are used up.',
      'Передплачені кошти облікового запису AI закінчилися.',
    ),
    'model_not_found' => _text(
      'The chosen AI model is not available for this key. Change GEMINI_MODEL on the server.',
      'Обрана модель AI недоступна для цього ключа. Змініть GEMINI_MODEL на сервері.',
    ),
    'region_not_supported' => _text(
      'Gemini does not work in the region where the server is located.',
      'Gemini не працює в регіоні, де розташований сервер.',
    ),
    'provider_quota' => _text(
      'The free limit of the AI provider is used up. It is renewed the next day.',
      'Ліміт запитів провайдера AI вичерпано. Він оновиться наступної доби.',
    ),
    'provider_rate_limited' => _text(
      'Too many AI requests in a minute. Wait a little and repeat.',
      'Забагато запитів до AI за хвилину. Зачекайте трохи й повторіть.',
    ),
    'provider_down' => _text(
      'The AI provider is overloaded or temporarily down. Repeat later.',
      'Провайдер AI перевантажений або тимчасово не працює. Повторіть пізніше.',
    ),
    'provider_unreachable' || 'unavailable' => _text(
      'The server cannot reach the AI provider. Check its internet connection.',
      'Сервер не може з’єднатися з провайдером AI. Перевірте його інтернет.',
    ),
    'timeout' => _text(
      'The AI provider did not answer in time.',
      'Провайдер AI не відповів вчасно.',
    ),
    'blocked' => _text(
      'The AI provider refused this text because of its content rules. Rephrase it.',
      'Провайдер AI відхилив цей текст через свої правила. Перефразуйте його.',
    ),
    'bad_request' => _text(
      'The AI provider did not accept the request.',
      'Провайдер AI не прийняв запит.',
    ),
    'empty_answer' => _text(
      'The AI provider returned an empty answer. Repeat the question.',
      'Провайдер AI повернув порожню відповідь. Повторіть запитання.',
    ),
    'model_not_installed' => _text(
      'The chosen Ollama model is not installed on the server.',
      'Обрану модель Ollama не встановлено на сервері.',
    ),
    'unexpected_answer' => _text(
      'The model answered, but did not repeat the test phrase.',
      'Модель відповіла, але не повторила контрольну фразу.',
    ),
    'same_answers' => _text(
      'Different questions received the same answer, so this is not a real model.',
      'На різні запитання прийшла однакова відповідь, отже це не справжня модель.',
    ),
    _ => null,
  };
  String aiSaid(String text) =>
      _text('Provider: “$text”', 'Провайдер: «$text»');

  // --- Gemini connection ------------------------------------------------------------

  String get geminiTitle => 'Gemini AI';
  String get geminiText => _text(
    'The key stays on your server and never reaches this application. The check asks Gemini five real questions.',
    'Ключ зберігається на вашому сервері й ніколи не потрапляє в застосунок. Перевірка ставить Gemini п’ять справжніх запитань.',
  );
  String get geminiFreeTier => _text(
    'On the free Gemini plan Google may use the texts to improve its products.',
    'На безкоштовному тарифі Gemini компанія Google може використовувати тексти для покращення своїх продуктів.',
  );
  String get geminiCheck => _text(
    'Check the Gemini API connection',
    'Перевірити підключення Gemini API',
  );
  String get geminiChecking => _text(
    'Asking Gemini real questions…',
    'Ставимо Gemini справжні запитання…',
  );
  String get geminiNeedsServer => _text(
    'First connect your server above: it keeps the key and talks to Gemini.',
    'Спочатку підключіть свій сервер вище: він зберігає ключ і спілкується з Gemini.',
  );
  String get geminiWorks => _text('Gemini works', 'Gemini працює');
  String get geminiFails => _text('Gemini does not work', 'Gemini не працює');
  String get geminiNotActive => _text(
    'Gemini works, but another provider answers in the assistant. Leave AI_PROVIDER empty on the server.',
    'Gemini працює, але в помічнику відповідає інший провайдер. Залиште AI_PROVIDER на сервері порожнім.',
  );
  String geminiCheckName(String id) => switch (id) {
    'key' => _text('Key on the server', 'Ключ на сервері'),
    'authorization' => _text('Google accepted the key', 'Google прийняв ключ'),
    'model' => _text('The model is available', 'Модель доступна'),
    'generation' => _text(
      'The test phrase is exact',
      'Контрольна фраза збіглася',
    ),
    'different_answers' => _text(
      'Different questions, different answers',
      'Різні запитання — різні відповіді',
    ),
    _ => id,
  };
  String get geminiModel => _text('Model', 'Модель');
  String get geminiTime => _text('Response time', 'Час відповіді');
  String milliseconds(int value) => value < 1000
      ? _text('$value ms', '$value мс')
      : _text(
          '${(value / 1000).toStringAsFixed(1)} s',
          '${(value / 1000).toStringAsFixed(1).replaceAll('.', ',')} с',
        );
  String get geminiTokens =>
      _text('Tokens used by the check', 'Токени на перевірку');
  String get lastSuccess =>
      _text('Last successful check', 'Остання успішна перевірка');
  String get geminiAnswers =>
      _text('Questions and answers', 'Запитання й відповіді');

  String get userIdentity => _text('You', 'Ви');
  String answerSource(String provider, bool generated) => generated
      ? _text('AI answer · $provider', 'Відповідь AI · $provider')
      : _text('Built-in guide', 'Вбудований довідник');
  List<String> get examplePrompts => uk
      ? const [
          'Які типові ознаки фішингового листа?',
          'Мені дзвонять із банку й просять код. Що робити?',
          'Як створити надійний пароль?',
          'Мій акаунт зламали. З чого почати?',
          'Що таке DNS простими словами?',
          'Допоможи написати ввічливу відмову незнайомцю',
        ]
      : const [
          'What are common signs of a phishing email?',
          'My bank calls and asks for a code. What should I do?',
          'How do I create a strong password?',
          'My account was hacked. Where do I start?',
          'What is DNS in simple words?',
          'Help me write a polite refusal to a stranger',
        ];
  String get code => _text('Code', 'Код');
  String get enterSends => _text(
    'Enter sends, Shift + Enter starts a new line',
    'Enter — надіслати, Shift + Enter — новий рядок',
  );
  String get clearConversation => _text('Clear the dialog', 'Очистити діалог');
  String get retryMessage => _text('Send again', 'Надіслати ще раз');
  String get answerFromGuide =>
      _text('Answer from the guide', 'Відповісти з довідника');

  // --- History --------------------------------------------------------------------

  String get historySubtitle => _text(
    'All checks with their results.',
    'Усі перевірки та їхні результати.',
  );
  String get searchHistory => _text('Search by site', 'Пошук за сайтом');
  String get scanType => _text('Type', 'Тип');
  String get allTypes => _text('All types', 'Усі типи');
  String get severity => _text('Risk', 'Ризик');
  String get allLevels => _text('Any risk', 'Будь-який ризик');
  String get dateRange => _text('Period', 'Період');
  String get sortBy => _text('Order', 'Порядок');
  String get newestFirst => _text('Newest first', 'Спочатку новіші');
  String get oldestFirst => _text('Oldest first', 'Спочатку старіші');
  String get highestRiskFirst =>
      _text('Highest risk first', 'Спочатку найвищий ризик');
  String get lowestRiskFirst =>
      _text('Lowest risk first', 'Спочатку найнижчий ризик');
  String get anyDate => _text('Any time', 'За весь час');
  String get lastDay => _text('Last 24 hours', 'Останні 24 години');
  String get lastWeek => _text('Last 7 days', 'Останні 7 днів');
  String get lastMonth => _text('Last 30 days', 'Останні 30 днів');
  String get filters => _text('Filters', 'Фільтри');
  String get mainSign => _text('Main sign', 'Головна ознака');
  String get resetFilters => _text('Reset filters', 'Скинути фільтри');
  String get noHistory => _text('No checks yet', 'Перевірок ще немає');
  String get noHistoryText => _text(
    'Check a link, a message or a QR code and the result appears here.',
    'Перевірте посилання, лист або QR-код, і результат з’явиться тут.',
  );
  String get noHistoryMatching =>
      _text('Nothing matches these filters', 'За цими фільтрами нічого немає');
  String get noHistoryMatchingText => _text(
    'Change the filters or reset them.',
    'Змініть фільтри або скиньте їх.',
  );
  String get deleteScan => _text('Delete check', 'Видалити перевірку');
  String deleteScanConfirm({required bool onServer}) => onServer
      ? _text(
          'This check will be permanently removed from the server.',
          'Цю перевірку буде остаточно видалено із сервера.',
        )
      : _text(
          'This check will be permanently removed from this device.',
          'Цю перевірку буде остаточно видалено з цього пристрою.',
        );
  String get clearHistory => _text('Delete all', 'Видалити все');
  String clearHistoryConfirm(int count, {required bool onServer}) {
    final amount = checks(count);
    return onServer
        ? _text(
            'All your history on the server ($amount) will be permanently deleted.',
            'Усю вашу історію на сервері ($amount) буде остаточно видалено.',
          )
        : _text(
            'All history on this device ($amount) will be permanently deleted.',
            'Усю історію на цьому пристрої ($amount) буде остаточно видалено.',
          );
  }

  String checks(int count) => _count(
    count,
    en: ('check', 'checks'),
    uk: ('перевірка', 'перевірки', 'перевірок'),
  );
  String get exportHistory => _text('Export CSV', 'Експорт CSV');
  String exported(String path) => _text('Saved to $path', 'Збережено: $path');
  String get exportCopied => _text(
    'The table was copied to the clipboard.',
    'Таблицю скопійовано в буфер обміну.',
  );
  String get exportFailed =>
      _text('Could not save the file.', 'Не вдалося зберегти файл.');
  String get showDeviceHistory =>
      _text('Show this device', 'Показати цей пристрій');
  String get previousPage => _text('Previous page', 'Попередня сторінка');
  String get nextPage => _text('Next page', 'Наступна сторінка');
  String pageOf(int page, int pages) =>
      _text('Page $page of $pages', 'Сторінка $page з $pages');
  String get scanDetails => _text('Check details', 'Деталі перевірки');
  String get target => _text('Subject of the check', 'Що перевірено');
  String kind(ScanKind kind) => switch (kind) {
    ScanKind.url => _text('Link', 'Посилання'),
    ScanKind.email => _text('Message', 'Повідомлення'),
    ScanKind.qr => _text('QR code', 'QR-код'),
  };

  /// Readable name of a stored target, which is a host or a content kind.
  String targetLabel(ScanKind kind, String target) => switch (target) {
    '' => kind == ScanKind.email ? noSender : this.kind(kind),
    'text' => _text('Text', 'Текст'),
    'script' => _text('Program code', 'Програмний код'),
    'payment' => _text('Payment', 'Платіж'),
    'address' => _text('Local address', 'Локальна адреса'),
    'wifi' => 'Wi-Fi',
    'tel' => _text('Phone number', 'Номер телефону'),
    'sms' || 'smsto' => 'SMS',
    'mailto' => _text('Email address', 'Адреса пошти'),
    'begin' => _text('Contact or event', 'Контакт або подія'),
    _ => target,
  };
  String get noSender => _text('No sender', 'Без відправника');

  // --- Dates ----------------------------------------------------------------------

  static const _monthsUk = [
    'січ.', 'лют.', 'бер.', 'квіт.', 'трав.', 'черв.', //
    'лип.', 'серп.', 'вер.', 'жовт.', 'лист.', 'груд.',
  ];
  static const _monthsEn = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const _weekdaysUk = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд'];
  static const _weekdaysEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String weekday(DateTime date) =>
      (uk ? _weekdaysUk : _weekdaysEn)[date.weekday - 1];

  String clock(DateTime value, {bool seconds = false}) => [
    value.hour,
    value.minute,
    if (seconds) value.second,
  ].map((part) => part.toString().padLeft(2, '0')).join(':');

  /// `5 груд.`, without the time.
  String shortDate(DateTime value) =>
      '${value.day} ${(uk ? _monthsUk : _monthsEn)[value.month - 1]}';

  String dateTime(DateTime value, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final time = clock(value);
    final days = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(value.year, value.month, value.day)).inDays;
    if (days == 0) return _text('Today, $time', 'Сьогодні, $time');
    if (days == 1) return _text('Yesterday, $time', 'Учора, $time');
    final month = (uk ? _monthsUk : _monthsEn)[value.month - 1];
    final year = value.year == today.year ? '' : ' ${value.year}';
    return '${value.day} $month$year, $time';
  }

  // --- Learning -------------------------------------------------------------------

  String get learningSubtitle => _text(
    'Lessons with practice and tests on three levels. They work without the internet.',
    'Уроки з практикою й тестами на трьох рівнях. Працюють без інтернету.',
  );
  String get searchLessons => _text('Search lessons', 'Пошук уроків');
  String lessonLevel(String level) => switch (level) {
    'beginner' => _text('Beginner', 'Початковий'),
    'intermediate' => _text('Intermediate', 'Середній'),
    _ => _text('Advanced', 'Просунутий'),
  };
  String levelAbout(String level) => switch (level) {
    'beginner' => _text(
      'Habits that protect every day',
      'Звички, які захищають щодня',
    ),
    'intermediate' => _text(
      'How attacks work and how to recognise them',
      'Як влаштовані атаки та як їх розпізнати',
    ),
    _ => _text(
      'Tools and methods of defenders',
      'Інструменти й методи захисників',
    ),
  };
  String get yourLevel => _text('Your level', 'Ваш рівень');
  String get learned => _text('Learned', 'Вивчено');
  String practiceDone(int done, int total) =>
      _text('Practice: $done of $total', 'Практика: $done з $total');
  String get averageResult =>
      _text('Average test result', 'Середній бал тестів');
  String get bestResult => _text('Best result', 'Найкращий результат');
  String get practiceSolved => _text('practice solved', 'практику виконано');
  String get recommended => _text('Recommended lesson', 'Рекомендований урок');
  String get continueWith => _text('You stopped at', 'Ви зупинилися на');
  String get continueLesson => _text('Continue', 'Продовжити');
  String get startLesson => _text('Start the lesson', 'Почати урок');
  String get allLessonsDone => _text(
    'All lessons are complete. Open any of them again to refresh your memory.',
    'Усі уроки пройдено. Відкрийте будь-який ще раз, щоб освіжити знання.',
  );
  String get lessonStarted => _text('In progress', 'Розпочато');
  String stepOf(int step, int total) =>
      _text('Step $step of $total', 'Крок $step з $total');
  String get stepGoals => _text('Goals', 'Цілі');
  String get stepTheory => _text('Theory', 'Теорія');
  String get stepExample => _text('Step by step', 'Покроковий розбір');
  String get stepPractice => _text('Practice', 'Практика');
  String get stepControl => _text('Questions', 'Контрольні запитання');
  String get stepQuiz => _text('Test', 'Тест');
  String get stepResult => _text('Result', 'Результат');
  String get youWillLearn =>
      _text('You will learn to', 'Після уроку ви зможете');
  String get diagramTitle => _text('How it works', 'Як це відбувається');
  String get fromLife => _text('An example from life', 'Приклад із життя');
  String get chooseOne =>
      _text('Choose one answer.', 'Оберіть одну відповідь.');
  String get chooseSeveral =>
      _text('Mark everything that fits.', 'Позначте все, що підходить.');
  String get checkAnswer => _text('Check', 'Перевірити');
  String get practiceRight => _text('Everything is right!', 'Усе правильно!');
  String get practiceWrong => _text(
    'Not quite. Read the explanations and try again.',
    'Не зовсім. Прочитайте пояснення та спробуйте ще раз.',
  );
  String get controlHint => _text(
    'Answer in your own words first, then compare.',
    'Спершу дайте відповідь своїми словами, а потім порівняйте.',
  );
  String get showAnswer => _text('Show the answer', 'Показати відповідь');
  String get next => _text('Next', 'Далі');
  String get showResult => _text('Show the result', 'Показати результат');
  String get nextLesson => _text('Next lesson', 'Наступний урок');
  String get repeatQuiz => _text('Take the test again', 'Пройти тест ще раз');
  String get lessonNotPassed => _text('Almost there', 'Ще трохи');
  String get lessonNotPassedText => _text(
    'A lesson counts as complete from 60% of right answers. Look through the theory and take the test again.',
    'Урок зараховано від 60 % правильних відповідей. Перегляньте теорію та пройдіть тест ще раз.',
  );
  String get rememberThis => _text('Remember', 'Запам’ятайте');
  String minutes(int count) => _text('$count min', '$count хв');
  String lessonsDone(int done, int total) => _text(
    '$done of $total lessons complete',
    'Пройдено уроків: $done з $total',
  );
  String get lessonCompleted => _text('Completed', 'Пройдено');
  String get finishLesson => _text('Finish lesson', 'Завершити урок');
  String get answerToFinish => _text(
    'Answer all questions to see the result.',
    'Дайте відповідь на всі запитання, щоб побачити результат.',
  );
  String quizResult(int correct, int total) => _text(
    'Correct answers: $correct of $total',
    'Правильних відповідей: $correct з $total',
  );
  String get lessonDone => _text('Lesson complete', 'Урок пройдено');
  String get lessonsAll => _text('All', 'Усі');
  String get lessonsOpen => _text('To do', 'Не пройдені');
  String get lessonsFinished => _text('Finished', 'Пройдені');
  String get noLessonsFinished =>
      _text('No finished lessons yet', 'Пройдених уроків ще немає');
  String get noLessonsFinishedText => _text(
    'A lesson appears here after its test is passed.',
    'Урок з’явиться тут, щойно ви складете його тест.',
  );
  String get noLessonsMatching =>
      _text('No lessons match your search', 'За цим пошуком уроків немає');
  String get noLessonsMatchingText => _text(
    'Try another word or choose all levels.',
    'Спробуйте інше слово або виберіть усі рівні.',
  );
  String get progressNotSynced => _text(
    'Progress is saved on this device, but the server did not accept it.',
    'Прогрес збережено на пристрої, але сервер його не прийняв.',
  );

  // --- Settings -------------------------------------------------------------------

  String get settingsSubtitle => _text(
    'Appearance, connections and privacy.',
    'Вигляд, підключення та приватність.',
  );
  String get appearance => _text('Appearance', 'Вигляд');
  String get darkTheme => _text('Dark theme', 'Темна тема');
  String get darkThemeText => _text(
    'Easier on the eyes in the evening. It changes at once.',
    'Легша для очей увечері. Змінюється одразу.',
  );
  String get systemTheme => _text('Follow the system', 'Як у системі');
  String get systemThemeText => _text(
    'Dark or light, depending on the settings of this device.',
    'Темна або світла, залежно від налаштувань пристрою.',
  );
  String get reduceMotion => _text('Reduce motion', 'Менше анімації');
  String get reduceMotionText => _text(
    'Turns off transitions and moving effects. The system setting also applies.',
    'Вимикає переходи та рухомі ефекти. Системне налаштування також діє.',
  );
  String get language => _text('Language', 'Мова');
  String get ukrainian => _text('Ukrainian', 'Українська');
  String get english => _text('English', 'Англійська');
  String get serverText => _text(
    'Optional. An AI Guardian server adds Gmail protection, Gemini answers, a DNS check, threat lists and a history on the server. The data of every person is kept apart, but the owner of the server could technically read it.',
    'Необов’язково. Сервер AI Guardian додає захист Gmail, відповіді Gemini, перевірку DNS, списки загроз та історію на сервері. Дані кожної людини зберігаються окремо, але власник сервера технічно може їх прочитати.',
  );
  String get serverMissing => _text(
    'No server is connected: only the checks on this device work.',
    'Сервер не підключено: працюють лише перевірки на цьому пристрої.',
  );
  String get connectServer => _text('Connect a server', 'Підключити сервер');
  String get fullProtection =>
      _text('Turn on the full protection', 'Увімкніть повний захист');
  String get connectServerText => _text(
    'Links, QR codes and passwords are already checked on this device. A server adds Gmail protection, Google Safe Browsing and answers from Gemini. Ask its owner for an invitation and paste it in the settings.',
    'Посилання, QR-коди й паролі вже перевіряються на цьому пристрої. Сервер додає захист Gmail, Google Safe Browsing і відповіді Gemini. Попросіть у його власника запрошення та вставте його в налаштуваннях.',
  );
  String get serverAddress =>
      _text('Server address or invitation', 'Адреса сервера або запрошення');
  String get serverAddressHint => 'https://guardian.example.com';
  String get serverToken => _text('Access token', 'Токен доступу');
  String get serverTokenHint => _text(
    'The owner of the server gives it to you; an invitation already contains it',
    'Його дає власник сервера; у запрошенні токен уже є',
  );
  String get serverTokenStorage => _text(
    'The token is kept in the protected storage of the system.',
    'Токен зберігається в захищеному сховищі системи.',
  );
  String get serverTokenInBrowser => _text(
    'The token stays in this browser. Whoever uses the same browser profile can use it too.',
    'Токен залишається в цьому браузері. Ним зможе скористатися кожен, хто працює в тому самому профілі браузера.',
  );
  String get personalKeyTitle =>
      _text('Use on my other device too', 'Для мого другого пристрою');
  String get personalKeyText => _text(
    'By this key the server tells your history, lessons and mail from those of other people. To see the same data on your second device, copy the key there. Never give it to anybody: it opens your data.',
    'За цим ключем сервер відрізняє ваші історію, уроки й пошту від даних інших людей. Щоб бачити ті самі дані на своєму другому пристрої, скопіюйте ключ туди. Нікому його не передавайте: він відкриває ваші дані.',
  );
  String get personalKey => _text('Personal key', 'Особистий ключ');
  String get personalKeyCopied => _text(
    'The key is copied and soon leaves the clipboard. Paste it only on your own device.',
    'Ключ скопійовано, невдовзі він зникне з буфера обміну. Вставляйте його лише на своєму пристрої.',
  );
  String get personalKeyCopiedInBrowser => _text(
    'The key is copied. Paste it only on your own device, then copy something else: a page cannot clear the clipboard.',
    'Ключ скопійовано. Вставте його лише на своєму пристрої, а потім скопіюйте щось інше: сторінка не може очистити буфер обміну.',
  );
  String get personalKeyInvalid => _text(
    'Paste the whole key from your other device.',
    'Вставте повний ключ зі свого іншого пристрою.',
  );
  String get personalKeyNotStored => _text(
    'The protected storage is unavailable, so the key was not changed.',
    'Захищене сховище недоступне, тому ключ не змінено.',
  );
  String get serverAddressInvalid => _text(
    'Enter an HTTPS address. Plain HTTP is allowed only in a local network.',
    'Введіть адресу з HTTPS. Звичайний HTTP дозволено лише в локальній мережі.',
  );
  String get saveAndCheck => _text('Save and check', 'Зберегти й перевірити');
  String get disconnectServer => _text('Disconnect', 'Від’єднати');
  String get serverSaved => _text(
    'The server accepted the connection.',
    'Сервер прийняв підключення.',
  );
  String get deleteServerData => _text('Delete my data', 'Видалити мої дані');
  String get deleteServerDataText => _text(
    'Your history, your learning progress and the access to your Gmail will be deleted from the server. Then the application disconnects from it. What is stored on this device stays.',
    'Із сервера буде видалено вашу історію, прогрес навчання й доступ до вашого Gmail. Після цього застосунок від’єднається від нього. Дані на цьому пристрої залишаться.',
  );
  String get serverDataDeleted => _text(
    'Your data on the server is deleted.',
    'Ваші дані на сервері видалено.',
  );
  String get tokenNotStored => _text(
    'The protected storage is unavailable, so the token works until the application closes.',
    'Захищене сховище недоступне, тому токен діятиме до закриття застосунку.',
  );
  String storedChecks(int count) => _text(
    'Stored: ${checks(count)}. At most 1,000 of the latest are kept.',
    'Збережено: ${checks(count)}. Зберігається не більше 1000 останніх.',
  );
  String get keepHistory => _text('Keep history', 'Зберігати історію');
  String keepPeriod(int days) => switch (days) {
    0 => _text('Until I delete it', 'Доки не видалю'),
    365 => _text('One year', 'Один рік'),
    _ => _text('$days days', '$days днів'),
  };
  String get privacy => _text('Privacy', 'Приватність');
  List<String> get privacyFacts => uk
      ? const [
          'Без сервера в інтернет іде лише перевірка витоків: 5 знаків хешу пароля.',
          'В історії зберігається назва сайту або домен відправника, а не повна адреса чи текст.',
          'Паролі ніде не зберігаються, а сам пароль не залишає пристрою.',
          'Облікового запису, реклами та аналітики немає.',
        ]
      : const [
          'Without a server only the leak check uses the internet: 5 characters of the password hash.',
          'The history keeps the site name or the sender domain, not the full address or the text.',
          'Passwords are not stored anywhere, and the password itself never leaves the device.',
          'There are no accounts, advertising or analytics.',
        ];
  String get off => _text('Off', 'Вимкнено');
  String get mailAccount => _text('Account', 'Акаунт');
  String get notificationsNeedMail => _text(
    'They become available when Gmail is connected and the automatic check is on.',
    'Стануть доступні, коли підключено Gmail і ввімкнено автоматичну перевірку.',
  );
  String get localStorage => _text('Local storage', 'Локальне сховище');
  String get aboutTitle => _text('About the application', 'Про застосунок');
  String get appVersion => _text('Version', 'Версія');
  String get licenses => _text('Open-source licences', 'Ліцензії');

  // --- Processes ------------------------------------------------------------------

  String get processSubtitle => _text(
    'Shows running programs and marks the ones in unusual places.',
    'Показує запущені програми та позначає ті, що працюють з незвичних місць.',
  );
  String get processDisclosure => _text(
    'This is a read-only check of file locations and names, not an antivirus. Nothing is stopped, deleted or sent.',
    'Це перегляд розташування та назв файлів, а не антивірус. Нічого не зупиняється, не видаляється й не надсилається.',
  );
  String get platformUnavailable => _text(
    'This check works only on computers',
    'Ця перевірка працює лише на комп’ютерах',
  );
  String get platformUnavailableText => _text(
    'Phones and browsers do not let applications see other running programs. Use the program for Windows, macOS or Linux.',
    'Телефони й браузери не дозволяють застосункам бачити інші запущені програми. Скористайтеся програмою для Windows, macOS або Linux.',
  );
  String get processIdle =>
      _text('The check has not been run yet', 'Перевірку ще не запускали');
  String get processIdleText =>
      _text('It takes about a second.', 'Вона триває близько секунди.');
  String get processClean =>
      _text('Nothing unusual was found', 'Нічого незвичного не знайдено');
  String get processCleanText => _text(
    'This does not prove that the device is free of malware.',
    'Це не доводить, що на пристрої немає шкідливих програм.',
  );
  String processesFound(int count) => _count(
    count,
    en: ('program needs attention', 'programs need attention'),
    uk: (
      'програма потребує уваги',
      'програми потребують уваги',
      'програм потребують уваги',
    ),
  );
  String get processReviewAdvice => _text(
    'Check whether you know these programs. Installers and updates often run from these places too.',
    'Перевірте, чи знаєте ви ці програми. Звідси часто працюють також інсталятори та оновлення.',
  );
  String get processesChecked => _text('Checked', 'Перевірено');
  String get processesSuspicious => _text('Need attention', 'Потребують уваги');
  String get processesHidden =>
      _text('Hidden by the system', 'Приховано системою');
  String get processSearch =>
      _text('Name, PID or folder', 'Назва, PID або папка');
  String get processAll => _text('All', 'Усі');
  String get processNoMatch =>
      _text('No such program', 'Такої програми не знайдено');
  String get processNoMatchText => _text(
    'Nothing matches the search. Check the spelling or show all programs.',
    'За цим пошуком нічого немає. Перевірте написання або покажіть усі програми.',
  );
  String get processName => _text('Program', 'Програма');
  String get processLocation => _text('Location', 'Розташування');
  String get processState => _text('Risk', 'Ризик');

  /// Never "safe": the check looks only at the name and the folder.
  String get processOrdinary => _text('No signs', 'Без ознак');
  String get processOrdinaryText => _text(
    'The name and the folder have nothing unusual. This alone does not prove that the program is safe.',
    'Назва й папка не мають нічого незвичного. Саме лише це не доводить, що програма безпечна.',
  );
  String get processWhy => _text('Why it is marked', 'Чому позначено');
  String processReason(ProcessReason reason) => switch (reason) {
    ProcessReason.writableLocation => _text(
      'Runs from a temporary folder or Downloads',
      'Працює з тимчасової папки або «Завантажень»',
    ),
    ProcessReason.systemNameElsewhere => _text(
      'Has the name of a system program but runs from another folder',
      'Має назву системної програми, але працює з іншої папки',
    ),
    ProcessReason.doubleExtension => _text(
      'The name has two extensions, as in “invoice.pdf.exe”',
      'У назві два розширення, як-от «рахунок.pdf.exe»',
    ),
  };
  String get processReadError => _text(
    'The system did not return the list of processes.',
    'Система не повернула список процесів.',
  );
  String get copyPath => _text('Copy path', 'Копіювати шлях');

  // --- Errors ---------------------------------------------------------------------

  String get otherServerInBrowser => _text(
    'The browser version works only with the server it comes from. Open the address of the other server in the browser.',
    'Версія для браузера працює лише зі своїм сервером. Щоб користуватися іншим, відкрийте в браузері його адресу.',
  );
  String get networkError =>
      _text('The server cannot be reached.', 'Немає зв’язку із сервером.');
  String get timeoutError => _text(
    'The server took too long to answer.',
    'Сервер не відповів вчасно.',
  );
  String get unauthorizedError => _text(
    'The server did not accept the access token.',
    'Сервер не прийняв токен доступу.',
  );
  String get invalidInput => _text(
    'The server did not accept this data.',
    'Сервер не прийняв ці дані.',
  );
  String get serviceBusy => _text(
    'Too many requests. Wait a minute.',
    'Забагато запитів. Зачекайте хвилину.',
  );
  String get serviceMisconfigured => _text(
    'This service is not configured on the server.',
    'Цей сервіс на сервері не налаштовано.',
  );
  String get databaseUnavailable => _text(
    'The database of the server does not answer now. Try again in a minute.',
    'База даних сервера зараз не відповідає. Спробуйте за хвилину.',
  );
  String get serverError =>
      _text('The server returned an error.', 'Сервер повернув помилку.');
  String get notGuardianServer => _text(
    'The address does not answer like an AI Guardian server.',
    'За цією адресою відповідає не сервер AI Guardian.',
  );
  String get unexpectedError => _text(
    'Something went wrong. Try again.',
    'Сталася помилка. Спробуйте ще раз.',
  );
}
