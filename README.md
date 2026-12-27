# AI Guardian

AI Guardian checks links, QR codes, messages, and passwords for signs of fraud.
The Flutter application for Android and Windows does every check on the device,
without an account or a connection. An optional FastAPI server of your own adds
DNS and reputation checks, generative AI answers, and a shared history.

> [!WARNING]
> AI Guardian is a security assistance tool. It cannot guarantee detection of
> all phishing attacks or malicious content.

## Features

- Link scanner: imitated brands, look-alike letters, shorteners, hidden redirects,
  risky files, unencrypted and numeric addresses
- QR scanner: the camera on Android; a file, drag and drop, or a screenshot from
  the clipboard on Windows. Nothing is opened automatically
- Message check: pressure, requests for codes and payments, dangerous links and
  attachments, SPF, DKIM and DMARC headers
- Gmail protection: new messages are read (never changed) through a server, suspicious ones
  are explained, and a notification appears. Every person connects their own mailbox
- Protection sources: a panel with the real state of the rules, server, Gemini, Gmail, DNS,
  Google Safe Browsing, and the lists of phishing sites
- Password center: common passwords and their variants, names of services, habits,
  strength, a generator, and a search in known leaks that never sends the password
- Assistant: Gemini answers any question and remembers the conversation; also Ollama
  or OpenAI through the server, and a built-in guide without one
- History with search, filters, details, deletion, retention, and CSV export
- Learning center: 31 lessons on three levels with practical tasks, tests, and progress,
  in Ukrainian and English
- Windows only: a manual, read-only review of where running programs are located

A result says "could not determine" when nothing confirms that a site is
trustworthy. The absence of warning signs is never shown as "safe".

## Supported platforms

- Android 7.0 or later
- Windows 10 and 11, 64-bit
- Web: builds from the same source, keeps the history only until the page is closed

The iOS, macOS, and Linux folders come from the Flutter template and are not tested.

The process review is a location and name heuristic. It can list legitimate
software and is not an antivirus.

## Technology stack

- Flutter and Dart
- FastAPI and Pydantic
- SQLAlchemy, SQLite, and PostgreSQL
- scikit-learn and joblib
- Docker and Docker Compose
- GitHub Actions

## Architecture

```text
Flutter application
  -> rules, URL model, guide and lessons on the device (works offline)
  -> optional: FastAPI server
       -> the same rules and model, DNS, Google Safe Browsing
       -> lists of phishing sites (CERT Polska, Phishing Army), updated every 6 hours
       -> Gemini, Ollama, or OpenAI for the assistant
       -> Gmail, read-only, with the consent of the person
       -> SQLite (default) or PostgreSQL
```

The rules, the guide, and the model weights are JSON files shared by both
engines. A test keeps the copies identical and compares the verdicts. See
[Architecture](docs/ARCHITECTURE.md) and
[API documentation](docs/API_DOCUMENTATION.md).

## Machine Learning

AI Guardian includes a Logistic Regression URL classifier trained on the
PhiUSIIL phishing URL dataset. The test metrics in
[the model card](docs/ML_MODEL_CARD.md) are obtained on a specific PhiUSIIL test
split. They do not guarantee performance on every real-world or newly observed
population.

The estimate covers the site address only, because every legitimate address in
the training data is a home page. It is shown next to the verdict and does not
change it.

Dataset attribution and license details are in
[Dataset Sources](docs/DATASET_SOURCES.md). PhiUSIIL is CC BY 4.0; this dataset
license does not license the AI Guardian application itself.

## Security

- Passwords are reviewed on the device and are never sent or stored. The leak check
  sends 5 of the 40 characters of a hash to Have I Been Pwned
- Gmail: read-only permission, encrypted on the server, revoked when you disconnect
- People on one server do not see each other's history, lessons, or mail; its owner could
- The history keeps the site name or the sender domain, not the full address or text
- The access token is kept in the protected storage of the system
- Plain HTTP is accepted only for a server on this computer or in a local network
- The server refuses private, loopback, and reserved destinations and never opens
  the links it checks
- With `API_AUTH_TOKEN` set, every endpoint except the health checks needs a token, and every
  person can have an own one
- Body size, request, and assistant limits are enforced

Read [Security](docs/SECURITY.md), [Privacy](docs/PRIVACY.md), and
[Security Review](SECURITY-REVIEW.md).

## Backend setup

```powershell
scripts\setup.ps1
Copy-Item .env.example .env
scripts\start_backend.ps1
```

The API documentation is at `http://127.0.0.1:8000/docs`. Enter the address of
the server in the settings of the application. All variables are described in
[Configuration](docs/CONFIGURATION.md).

## Flutter setup

```powershell
cd apps/mobile
flutter pub get
flutter run -d windows
```

The committed `pubspec.lock` should be used for reproducible application builds.

## Builds

```powershell
scripts\build_android.ps1
scripts\build_windows.ps1
```

The results are `build\AI-Guardian-Android.apk` and
`build\AI-Guardian-Windows.zip`. [Build guide](docs/BUILD_GUIDE.md) explains the
requirements, signing, and the web build. No signing keystore is committed; see
[Android keystore setup](docs/ANDROID_KEYSTORE_SETUP.md).

## Docker

Copy [.env.example](.env.example) to `.env`, set a random database password and
API token, then run:

```powershell
docker compose up --build
```

The backend is bound to loopback in the provided Compose configuration.

## PostgreSQL

Docker Compose requires `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD`, and
`API_AUTH_TOKEN` and derives `DATABASE_URL` from them. Do not commit real
credentials.

## Gemini

Paste a key from [Google AI Studio](https://aistudio.google.com/apikey) into
`GEMINI_API_KEY` in `.env` and save the file. **Settings**, then **Check the
Gemini API connection** asks several real questions and shows the exact reason when
something fails. The key never reaches the application.

## Google Safe Browsing

Optional, with a free key for non-commercial use. The steps are in
[Configuration](docs/CONFIGURATION.md#google-safe-browsing). A new key works without a restart:
press the round arrow on the card **Google Safe Browsing**. The card tells whether Google
answered, how fast, and what is wrong otherwise. Without the key it says "Not configured", and
everything else works.

## Gmail and hosting

[Gmail setup](docs/GMAIL_SETUP.md) explains the registration at Google.
[Hosting](docs/HOSTING.md) compares free services.

[The server in the cloud](docs/CLOUD_DEPLOYMENT.md) runs on Google Cloud Run with a PostgreSQL
database at Neon, so other laptops and phones can use it from anywhere. The document explains how
to invite somebody, publish a new version, renew the secrets, limit the costs, and remove
everything. The scripts are `scripts\cloud_setup.ps1`, `scripts\deploy_cloud_run.ps1`, and
`scripts\cloud_people.ps1`.

## Ollama

Set `AI_PROVIDER=ollama`, `OLLAMA_BASE_URL`, and `OLLAMA_MODEL`.
The default configuration does not require a secret.

## OpenAI

Set `AI_PROVIDER=openai` and `OPENAI_API_KEY` only in a local environment or
deployment secret store. Never commit an API key.

## Environment variables

The complete safe template is [.env.example](.env.example). Android production
signing variables are documented in
[Android keystore setup](docs/ANDROID_KEYSTORE_SETUP.md).

## Testing

```powershell
scripts\run_all_tests.ps1
```

What the tests cover and the latest results are in [Testing](docs/TESTING.md) and
[Test Report](docs/TEST_REPORT.md).

## Screenshots

The pictures show test data: real checks of real and invented addresses, made by a new person
with an empty history. Review new pictures for personal data, secrets, and names of folders.

![Overview on Windows in the dark theme: state of the checks and protection sources](docs/screenshot-windows-dark.png)

![History on Windows in the light theme: a table with filters](docs/screenshot-windows-light.png)

![Overview, link check, learning center, and assistant on Android](docs/screenshot-android.png)

## Project structure

```text
backend/                  FastAPI application, ML, and tests
apps/mobile/              Flutter application
build/                    Release files made by the scripts
docs/                     Project documentation
scripts/                  Setup and build scripts
docker-compose.yml        Backend and PostgreSQL services
cloudrun.yaml             Backend on Google Cloud Run
cloudbuild.yaml           Its image, built by Google
Dockerfile                Backend container
.github/workflows/ci.yml  Automated checks
```

## Documentation

- [Acceptance Status](docs/ACCEPTANCE_STATUS.md)
- [AI Disclosure](docs/AI_DISCLOSURE.md)
- [Android Keystore Setup](docs/ANDROID_KEYSTORE_SETUP.md)
- [API Documentation](docs/API_DOCUMENTATION.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Build Guide](docs/BUILD_GUIDE.md)
- [Build Status](docs/BUILD_STATUS.md)
- [Changelog](docs/CHANGELOG.md)
- [Cloud Deployment](docs/CLOUD_DEPLOYMENT.md)
- [Competition Presentation](docs/COMPETITION_PRESENTATION.md)
- [Configuration](docs/CONFIGURATION.md)
- [Contributing](docs/CONTRIBUTING.md)
- [Database Schema](docs/DATABASE_SCHEMA.md)
- [Dataset Sources](docs/DATASET_SOURCES.md)
- [Demo Scenario](docs/DEMO_SCENARIO.md)
- [Design System](docs/DESIGN_SYSTEM.md)
- [Final Acceptance Report](docs/FINAL_ACCEPTANCE_REPORT.md)
- [Gmail Setup](docs/GMAIL_SETUP.md)
- [Google Sign-in for Everybody](docs/GOOGLE_PRODUCTION.md)
- [Hosting](docs/HOSTING.md)
- [Implementation Gap Report](docs/IMPLEMENTATION_GAP_REPORT.md)
- [Installation](docs/INSTALLATION.md)
- [ML Documentation](docs/ML_DOCUMENTATION.md)
- [ML Model Card](docs/ML_MODEL_CARD.md)
- [Multi-user Audit](docs/MULTI_USER_AUDIT.md)
- [Privacy](docs/PRIVACY.md)
- [Privacy Policy](docs/PRIVACY_POLICY.md)
- [Release Notes](docs/RELEASE_NOTES.md)
- [Security](docs/SECURITY.md)
- [Start Here](docs/START_HERE.md)
- [Test Report](docs/TEST_REPORT.md)
- [Testing](docs/TESTING.md)

## Known limitations

- Not every real-world phishing attack can be detected
- ML metrics are limited to a documented test split
- Production APK signing requires a separately managed keystore
- Gmail and Gemini need your own registration at Google
- Physical camera, Android device, and Docker validation may require hardware or
  infrastructure not available in CI

## Roadmap

- Broader independent evaluation datasets
- Additional provider integrations
- Signed and reproducible release artifacts
- Expanded end-to-end and hardware tests

## License

AI Guardian is available under the [MIT License](LICENSE). The PhiUSIIL dataset is
separate and is used under CC BY 4.0 with attribution in
[Dataset Sources](docs/DATASET_SOURCES.md).
