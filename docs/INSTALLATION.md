# Installation

## Windows

Requirements: 64-bit Windows 10 or 11. The Visual C++ runtime is included.

1. Extract the whole `AI-Guardian-Windows.zip` to its own folder.
2. Open `ai_guardian.exe`. It needs the other files next to it.

The program has no paid signing certificate, so SmartScreen may show a warning:
choose "More info", then "Run anyway". To remove the application, delete the
folder and `%APPDATA%\AI Guardian contributors\AI Guardian`.

Only one window can be open; a second start shows the first one. Damaged settings
are restored from the last successful start, and the damaged file stays in the
folder above as `shared_preferences.json.damaged`.

## Android

Requirements: Android 7.0 or later.

1. Copy `AI-Guardian-Android.apk` to the phone and open it.
2. Allow the installation from this source when Android asks.

Or, with USB debugging:

```powershell
adb install build\AI-Guardian-Android.apk
```

An APK made by `scripts\build_android.ps1` is signed with the debug certificate
of the computer that built it. Android does not update it with an APK that has
another signature: remove the application first, which also deletes its history.

The camera permission is requested when the QR scanner is opened. A picture from
the gallery works without it. Android 13 and later asks for notifications when the
mail check is turned on; without them the results are still listed in the application.

Version 3.0 installs over 2.1 when both have the same signature. The history, the
settings, and the finished lessons stay.

## Server (optional)

Requirements: Python 3.12. The libraries are installed into `.venv` in the project folder.

```powershell
scripts\setup.ps1
Copy-Item .env.example .env
scripts\start_backend.ps1
```

With Docker, set `POSTGRES_PASSWORD` and `API_AUTH_TOKEN` in `.env` first:

```powershell
docker compose up --build
```

Then open Settings in the application, enter the address and the token, and
choose "Save and check".

For the server in the cloud nothing has to be installed: paste the invitation from its owner into
the first field, see [Connect a second laptop](CLOUD_DEPLOYMENT.md#connect-a-second-laptop).

The assistant and the mail check need the server and a registration at Google:
[Configuration](CONFIGURATION.md) describes the Gemini key and
[Gmail setup](GMAIL_SETUP.md) the mailbox.
