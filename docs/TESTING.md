# Testing

```powershell
scripts\run_all_tests.ps1
```

The latest results are in the [Test Report](TEST_REPORT.md).

## Server (`backend/tests`)

| File | Covers |
| --- | --- |
| `test_url_engine.py` | Official, imitated, and look-alike domains, redirects, files, links inside a text |
| `test_security.py` | Private addresses, DNS, blocklist, messages, QR |
| `test_safe_browsing.py` | Requests to Google, every refusal, repetition, limits, broken addresses, secrets in the logs |
| `test_settings_file.py` | Which `.env` file is read, and what a change does without a restart |
| `test_live_safe_browsing.py` | The same with the real Google, only on request, see below |
| `test_service.py` | Tokens, limits, the reverse proxy, history, retention, statistics, migrations, providers |
| `test_api.py` | Endpoints and validation |
| `test_gemini.py` | Requests, conversation, repeated requests, every error, the connection test |
| `test_mail.py` | Sign-in, encryption, new messages, forged senders, consent, disconnecting, Pub/Sub |
| `test_isolation.py` | Two people on one server: history, lessons, mail, intervals, disconnecting |
| `test_protection.py` | States of the protection sources, keys, limits, DNS, download and validation of the lists |
| `test_ml.py` | The model and its input |
| `test_shared_data.py` | Data shared with the application |
| `test_cloud.py` | Start in the cloud: PostgreSQL, the port, a database that is away, own tokens |
| `test_browser_app.py` | The version for browsers: its files, policies, packed and unchanged answers, limit for a day |

The tests above use prepared answers. This one sends real requests with the key from `.env`,
never edits the file, and never shows the key:

```powershell
cd backend
$env:AI_GUARDIAN_LIVE_TESTS = "1"
..\.venv\Scripts\python.exe -m pytest tests\test_live_safe_browsing.py
Remove-Item Env:AI_GUARDIAN_LIVE_TESTS
```

## Application (`apps/mobile/test`)

| File | Covers |
| --- | --- |
| `security_engine_test.dart` | The device engine against verdicts of the server engine |
| `services_test.dart` | History and settings files, API client, fallback, token, passwords, QR pictures |
| `mail_test.dart` | Gmail protection from the sign-in to disconnecting, notifications, background check |
| `protection_test.dart` | The panel of the protection sources and its details |
| `process_rules_test.dart` | Which places of a program are unusual on macOS and Linux |
| `screens_test.dart` | Every page and state with the real fonts in both themes, on phones and in windows, also with large text: layout, no cut or torn text, size and name of every control. Can save them as pictures, see [Design system](DESIGN_SYSTEM.md) |
| `interface_test.dart` | Contrast, keyboard, screen reader, notifications, charts, tables, hidden passwords, chat, title bar |
| `widget_test.dart` | Every screen with and without a server, every step of all lessons, sizes, keyboard, themes, clipboard |

These tests run without a device. Where the systems differ, a test runs once for each of them.

## Real plugins (`apps/mobile/integration_test/app_test.dart`)

```powershell
cd apps\mobile
flutter test integration_test -d windows
```

`-d macos`, `-d linux`, or the name of a phone, an emulator, or a simulator works the same way. The
test covers every screen, the history after a restart, a code in a picture, the protected storage,
the second copy of the program, the running programs, and the notifications.

When the path of the project contains Cyrillic letters, or after a build with the scripts
from such a folder, run it from the project root through a temporary drive letter:

```powershell
. .\scripts\project_path.ps1
Invoke-InProject { Set-Location apps\mobile; flutter test integration_test -d windows }
```

The test runs the real application with its own temporary history and asks the real Have I
Been Pwned service. To include the server scenarios, start a server and add its address and token:

```powershell
flutter test integration_test -d windows --dart-define=TEST_SERVER=http://127.0.0.1:8000 --dart-define=TEST_TOKEN=<token>
```

## Real browsers (`apps/mobile/integration_test/browser_test.py`)

The test opens the finished browser version as a person would, in Chrome, Edge, Firefox, and WebKit,
the engine of Safari. It covers the start without errors and without other sites, a check after a
reload, a phone that is used with a finger (all but Firefox), both themes, every page on a phone, a
tablet, and a computer, the leak check with the real service, a code from a picture and from the
camera (Chrome and Edge, with a film instead of a camera), a right and a wrong token, two people, and
a page that cannot load.

```powershell
python -m pip install pytest playwright segno
python -m playwright install firefox webkit
bash scripts/build_web.sh
```

Start the server with a token of your own for this test, then:

```powershell
$env:TEST_SERVER = "http://127.0.0.1:8000"; $env:TEST_TOKEN = "<token>"
python -m pytest apps\mobile\integration_test\browser_test.py
```

Chrome and Edge are the installed ones. `$env:TEST_BROWSERS = "chrome"` leaves out the others and
needs no download. On a Mac `python .github/start_safari.py http://127.0.0.1:8000 picture.png` opens
the page in Safari itself, checks an address, and looks for it in the history. `.github/safari` does
it in the Safari of an iPhone: a finger opens the keyboard of the simulator and types an address and a
message. The job *Safari* in `builds.yml` shows how to start it.

## On GitHub

`ci.yml` runs the tests above for every pull request. Then `builds.yml` builds all versions and
tries the finished files on fresh computers:

| Version | Built on | The finished file starts on | Integration test on |
| --- | --- | --- | --- |
| Windows | Windows Server 2025 | the same, and Windows 11 on ARM | Windows Server 2025 |
| Linux x86_64 | Ubuntu 22.04 | Ubuntu 22.04 (AppImage), Debian 12, Ubuntu 24.04, Fedora (packages) | Ubuntu 22.04 |
| Linux ARM64 | Ubuntu 22.04 ARM | the same (AppImage) | the same |
| macOS | macOS 15, Intel | macOS with an Apple chip and with an Intel processor | macOS 15, Intel |
| iPhone, iPad | macOS 15, Intel | no device: unsigned | Simulators of an iPhone and an iPad |
| Android | Windows Server 2025 | Emulators with Android 7 and 16, phone and wide screen | the same emulators |
| Browser | Ubuntu 26.04 | Chrome, Edge, Firefox, WebKit; Safari on a Mac and in the simulator of an iPhone | the same without Safari |

"Starts" means: the window appears, a picture of it is kept under **Artifacts**, nothing is written
to the log as an error, and the program ends properly. On a computer it then opens again where it was
and as large as it was. Nobody but a person can say whether the picture looks right.

A simulator, an emulator, and the computers of GitHub are not physical devices; the
[Test Report](TEST_REPORT.md) keeps them apart.
