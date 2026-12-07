# AI Guardian

AI Guardian is a Flutter security companion with URL, email, and QR checks,
local-only password pattern analysis, threat history, learning content, and a
read-only Windows process-path review. Ukrainian is the default interface
language; English is available in Settings.

The desktop sidebar, appearance, and language preferences are saved locally.
When the API is unavailable, password checks and the read-only Windows process
review remain available locally; API-backed scan, learning, and assistant
results are not simulated. History search, date, and risk filters are applied
by the API before pagination. Windows process review is not supported on
Android.

## Run locally

Windows and other desktop targets default to `http://127.0.0.1:8000`. Android
debug builds default to the Android Emulator host bridge (`10.0.2.2:8000`).
For a physical device or a different development server, configure the
developer machine's reachable LAN address:

```powershell
flutter run -d <android-device> --dart-define=API_BASE_URL=http://192.168.1.20:8000
```

Android debug builds permit cleartext traffic for local development only.
Android release builds require a non-local HTTPS endpoint. Supply the actual
deployed API URL as a Dart define; the repository does not include or claim a
public production Backend:

```powershell
flutter build apk --release --dart-define=API_BASE_URL=https://api.example.com
```

Release builds also require the existing production signing configuration in
`android/key.properties` or the documented `AI_GUARDIAN_*` environment
variables. Do not put Gemini credentials in Flutter defines or the APK.
Android health checks run on startup, while the app is foregrounded, and
periodically while active; network recovery uses bounded retries.

```powershell
flutter pub get
flutter run -d windows
```

## Build for Windows

```powershell
flutter build windows --release --no-tree-shake-icons
```

The self-contained Windows release directory is:

```text
build\windows\x64\runner\Release\
```

Run `ai_guardian.exe` from that directory so the Flutter runtime, plugins, and
assets beside it remain available. `--no-tree-shake-icons` preserves the full
Material Icons font in release builds.

For the packaged one-click launcher (including the FastAPI Backend), follow
the **Portable Windows launcher** instructions in the repository root README
and run `scripts\build_windows.ps1` from the repository root.
