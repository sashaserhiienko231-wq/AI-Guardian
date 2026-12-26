# AI Guardian Release Notes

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
