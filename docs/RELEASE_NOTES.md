# AI Guardian Release Notes

## 4.0.0

AI Guardian now runs on Windows, macOS, Linux, Android, iPhone, iPad, and in browsers. The
[changelog](CHANGELOG.md) lists the changes, [Installation](INSTALLATION.md) the files and the first
start on each system.

Version 3.0 can be updated by installing the new one over it; the history, the settings, the
connection to the server, and the finished lessons stay. An Android version with another signature
must be removed first.

| File | State |
| --- | --- |
| `AI-Guardian-Windows.zip` | Not signed |
| `AI-Guardian-macOS.dmg` | Signed only for itself, not checked by Apple |
| `AI-Guardian-Linux-*` | Not signed; SHA-256 in `SHA256SUMS` |
| `AI-Guardian-Android.apk`, `.aab` | Release build with a debug certificate, only for testing |
| `AI-Guardian-iOS.xcarchive.zip`, `-unsigned.ipa` | Not signed: no device accepts them yet |
| `AI-Guardian-Web.zip` | Handed out by the server |

These are builds for testing, not a production release. A publication in a store needs your own
certificates: [Android](ANDROID_KEYSTORE_SETUP.md), [Apple](IOS_SIGNING.md).

### Known limits of every platform

| Platform | Limits |
| --- | --- |
| Windows | SmartScreen warns. No camera, codes are read from pictures. New mail is checked while the program is open. On ARM the program runs through the translation of Windows and needs more memory |
| macOS | The first start has to be confirmed in the system settings, and an update may ask for the keychain again. New mail is checked while the program is open. The Mac App Store is not possible, because its programs cannot see the running ones |
| Linux | Needs glibc 2.34 and a password store. Without the store the token of the server is forgotten when the program closes. No camera. The packages have no signature, only a fingerprint |
| Android | Only for testing until it has an own key. Android may delay the mail check. No process check. An export of the history goes to the clipboard |
| iPhone, iPad | Cannot be installed without a signature. iOS decides when mail is checked. No process check. An export of the history goes to the clipboard |
| Browser | History, settings, and token belong to one browser profile, and the token is not protected there. Mail is checked while the page is open. The camera needs HTTPS. No process check, no pictures from the clipboard. Only the server that hands out the page can be used |
| ChromeOS | Not a version of its own: the Android or the browser version. Never tried on a real Chromebook |

What was tried, and where, is in the [Test Report](TEST_REPORT.md).

## 3.0.0

The [changelog](CHANGELOG.md) lists the changes. Version 2.1 can be updated by installing
the new one over it; the history, settings, and finished lessons stay.

- Gemini needs your key on the server, see [Configuration](CONFIGURATION.md).
- Gmail needs your registration at Google, see [Gmail setup](GMAIL_SETUP.md).

- `build/AI-Guardian-Windows.zip`: 64-bit Windows 10 and 11, not signed.
- `build/AI-Guardian-Android.apk`: Android 7.0 or later, signed with a debug certificate
  for testing. A publication needs your own key; see
  [Android keystore setup](ANDROID_KEYSTORE_SETUP.md).

[Test Report](TEST_REPORT.md) lists what was and was not tested.

## 2.0.0

### Included

- URL, email, QR, password, AI, history, dashboard, and ML features
- SQLite local mode and PostgreSQL Compose configuration
- Environment-based Android production signing
- SSRF/private-network protection and request limiting

### Signing status

- No production keystore or signing secret is included.
- Release signing fails closed when secrets or the keystore are absent.
- Debug builds use the Android debug certificate.
- Setup instructions: `docs/ANDROID_KEYSTORE_SETUP.md`.

### Production APK status

NOT CREATED. A production keystore was not authorized or supplied.

Run `scripts\build_android_production.ps1` after configuring local signing variables.

### Known release requirements

- Physical Android installation and camera hardware testing
- Production signing verification
- Google Play policy and publishing checks
- Live PostgreSQL, Ollama, OpenAI, and reputation-provider testing
