# Architecture

## Two engines, one set of rules

The application contains a complete analysis engine and does not need a server.
The server contains the same engine in Python and adds what a phone cannot do
well: DNS, a blocklist, Google Safe Browsing, language models, Gmail, and a history
shared by the devices of one person.

`backend/app/data` is the only source of the rules, the texts, the guide, and the
model weights. `apps/mobile/assets/data` holds identical copies.
`backend/tests/test_shared_data.py` fails when they differ, and
`apps/mobile/test/security_engine_test.dart` compares the verdicts of the Dart
engine with verdicts produced by the Python engine.

## A check

1. The input is validated. Links to private and local addresses are refused.
2. When a server is configured, it does the check. If it fails, the device does it
   and the result says so.
3. Rules find signs of fraud. Their points give the risk score.
4. The category is `UNKNOWN` unless the site is a known official domain. That Safe
   Browsing does not list a site confirms nothing.
5. The history stores the site name or the sender domain, the signs, and the time.

Neither engine opens the link. Redirects are recognised in the text only.

## Application

One Flutter application for all systems. The folders `android`, `ios`, `macos`, `linux`, `windows`,
and `web` hold only what a system demands; everything else is in `lib`.

- `lib/services`: engine, history, API client, QR pictures, passwords, leaks, mail
  results, lessons, processes. No user interface.
- `lib/design`: colours, texts, controls, cards, charts; see [Design system](DESIGN_SYSTEM.md).
- `lib/app`: texts, navigation, notifications, state (Riverpod).
- `lib/screens`: one file for each screen, and one for each of its larger parts.
- History: `history.json` in the application folder, written atomically; in a browser its storage.
- Token and personal key: `secret_store.dart`, see the table.

| Differs by system | Where |
| --- | --- |
| Protected storage | `secret_store.dart`: Data Protection, Keychain, Secret Service, Keystore; a browser has none |
| Running programs | C++ in the Windows runner; Swift in the Mac window with the rules of `process_rules.dart`; `/proc` on Linux with the same rules |
| Pictures from the clipboard, title bar | A channel to the native window of Windows, macOS, and Linux |
| A copied password | `password_clipboard.dart`: iOS erases it itself, the others after 60 seconds, a browser cannot |
| Camera | `qr_camera.dart`: Android, iOS, macOS, browsers; the scanner of the browser is served by the own server |
| Mail check in the background | `mail_notifier.dart`: WorkManager on Android, BGTaskScheduler on iOS; elsewhere while open |
| One window | Windows and Linux show the open window; macOS and phones do it themselves |
| Size and place of the window | `window.ini` next to the history on Windows and Linux, there only the size; macOS keeps them itself |

### Packages and systems

Read from the packages in `pubspec.lock`. These have a part for all six systems:
`flutter_local_notifications`, `flutter_secure_storage`, `image_picker`, `shared_preferences`, and
`url_launcher`. The others are plain Dart and run everywhere, except four:

| Package | Missing on | There the application |
| --- | --- | --- |
| `mobile_scanner`, the camera | Windows, Linux | Reads the code from a picture with `zxing2`, plain Dart |
| `workmanager`, checks in the background | Windows, Linux; not used on macOS and in browsers | Checks the mail while it is open |
| `path_provider`, the own folder | Browsers | Keeps the history in the storage of the browser |
| `desktop_drop`, dragging a picture | iPhone, iPad | Opens the photos |

- No package for a camera, files, or a database is needed besides them: `mobile_scanner` opens the
  camera, `image_picker` opens the file dialog of a computer, the history is one JSON file, and only
  the server has a database.
- The sign-in at Google runs in the browser of the person and on the server, so no system needs a
  package for it.
- Linux needs GTK 3 and libsecret from the system; the DEB and RPM packages name them. macOS and iOS
  take everything with them, fixed in `Podfile.lock`.

## In a browser

The server hands out the application itself (`app/core/browser_app.py`), so the page and the API
have one address and no other site may call the API. The page asks for the rights it needs with its
own Content Security Policy: only its own scripts, WebAssembly for the drawing engine and the
scanner, and connections to the server, to Have I Been Pwned, and to Google for rare letters. The
answers of the API keep the strict policy. Files are sent packed, and an unchanged file is not sent
again; a limit for a day protects the free traffic of the server.

The page is a drawing. On a computer it also describes itself for screen readers from the start. On
a phone a screen reader turns this on with a button that only it finds, because there Flutter loses
the text of a finger in a page that describes itself. While the keyboard of a phone is open, the
page ends above it: Chrome on Android needs an entry in the viewport for this, and the Safari of an
iPhone is asked for the height again after a field was left.

A browser may take the graphics from a page at any time. Flutter 3.41 would never draw again, so
`build_web.sh` corrects one method of it. When a phone gives no new graphics to a page in the
background, the page starts anew as soon as somebody looks at it.

## Server

- `app/api/v1`: endpoints; `app/services`: analysis, assistant, Gemini, Gmail, history
- `app/services/protection.py`: real tests of every source for the panel of the application
- `app/services/safe_browsing.py`: client of Google Safe Browsing: requests, repetition, pause
  after a limit, answers kept as long as Google says, diagnosis
- `app/services/threat_lists.py`: download, validation, and search of the published lists
- `app/core/config.py`: reads the `.env` file, again after a change
- Every row belongs to the random key of a person, see the [audit](MULTI_USER_AUDIT.md)
- `app/core/limits.py`: body size and request limits
- `app/ml`: training and inference
- SQLAlchemy with SQLite or PostgreSQL; the schema is migrated by Alembic at start

## Model

Logistic Regression on features of the address, trained on PhiUSIIL with a seeded
70/15/15 split. It scores the scheme and the host only: all legitimate training
addresses are home pages, so with a path the output is meaningless. The estimate is
shown separately and never changes the verdict.

## Assistant

The server calls Gemini, Ollama, or OpenAI with a time limit, a length limit, and a
rate limit. Gemini receives the last messages of the conversation, so it understands
follow-up questions; the conversation is stored nowhere. While the main model is
overloaded, a second, faster one answers. All other errors reach the person with their
exact reason.

Without a provider, the built-in guide selects a prepared answer by keywords. The
application always says whether an answer was generated or prepared.

## Passwords

`password_tools.dart` combines the zxcvbn method with its own rules for service names,
Ukrainian and Russian habits, keyboard rows, dates, and simple replacements of letters.
`breach_check.dart` sends the first five characters of a SHA-1 hash to Have I Been Pwned
and compares the answer on the device. Nothing about a password is stored.

## Gmail

```text
application -- random key of the device --> server -- read-only --> Gmail
                                              rules -> finding -> Gemini (consent)
```

The application opens Google's page in the browser; the code returns to the server,
which keeps the encrypted permission. Each check reads only messages that arrived since
the last one, stores no text, and keeps sender, subject, domains, and signs of
suspicious messages. The check starts by the timer of the server, by Pub/Sub, or by the
application. WorkManager lets the Android application ask in the background.

## Lessons

`assets/data/lessons.json` holds all lessons. A lesson is finished with 60 % of right
answers. The progress is kept on the device and joined with the one on the server.
