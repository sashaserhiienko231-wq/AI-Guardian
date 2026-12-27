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
| `screens_test.dart` | Every page and state with the real fonts in both themes, on phones and in windows, also with large text: layout, no cut or torn text, size and name of every control. Can save them as pictures, see [Design system](DESIGN_SYSTEM.md) |
| `interface_test.dart` | Contrast, keyboard, screen reader, notifications, charts, tables, hidden passwords, chat, title bar |
| `widget_test.dart` | Every screen with and without a server, every step of all lessons, sizes, keyboard, themes, clipboard |

## Real plugins (`apps/mobile/integration_test`)

```powershell
cd apps\mobile
flutter test integration_test -d windows
```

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
