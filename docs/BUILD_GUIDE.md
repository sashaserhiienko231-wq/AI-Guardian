# Build Guide

## Requirements

| Tool | Version used |
| --- | --- |
| Flutter | 3.41.5 (Dart 3.11.3) |
| Android SDK | platform 36, NDK 28.2.13676358, JDK 17 or later |
| Visual Studio | "Desktop development with C++" |
| Python | 3.12, for the server and its tests |

Windows builds need Developer Mode, because Flutter links the plugins.

The scripts keep every file inside the project. The Android and C++ tools cannot
work in a path with spaces or non-Latin letters; in that case the scripts give the
project folder a temporary drive letter and remove it afterwards. A build made under
another path cannot be continued and starts from scratch.

## Windows

```powershell
scripts\build_windows.ps1
```

- Application: `apps\mobile\build\windows\x64\runner\Release\ai_guardian.exe`
- Package: `build\AI-Guardian-Windows.zip`

The folder contains the Flutter engine, the plugins, the assets, the Visual C++
runtime, and `README.txt`. It runs on a computer without development tools.

## Android for testing

```powershell
scripts\build_android.ps1
```

`build\AI-Guardian-Android.apk` is a release build signed with the debug
certificate of this computer. Do not publish it. Without this script, a release
build stops when no production key is configured.

## Android for publication

Create a key as described in [Android keystore setup](ANDROID_KEYSTORE_SETUP.md):

```powershell
scripts\build_android_production.ps1
```

The application ID is `com.aiguardian.mobile`. It cannot be changed after the
first publication, so confirm it before.

## Web

```powershell
cd apps\mobile
flutter build web --release
```

A web page needs its address in `CORS_ORIGINS` of the server.

## After changing the rules

The rules, the guide, and the model weights live in `backend/app/data`. Copy them
to the application and refresh the expected verdicts:

```powershell
cd backend
python tests/test_shared_data.py
```

The lessons are only in `apps/mobile/assets/data/lessons.json`. Add the identifier and
the titles of a new lesson to `LESSONS` in `backend/app/api/v1/routes.py`; a test
compares both.

## Assistants for work on the code

Two optional tools for Claude Code are connected to this folder only. The application
does not use them.

- [Ponytail](https://github.com/DietrichGebert/ponytail) 5.4.0 (MIT): instructions for the
  smallest complete change, in `.claude/skills/ponytail*`. Commands: `/ponytail`,
  `/ponytail-review`, `/ponytail-audit`, `/ponytail-debt`.
- [Graphify](https://github.com/Graphify-Labs/graphify) 0.9.133 (Apache-2.0): a graph of
  the code in `graphify-out/`. The `update` command works on this computer without an AI
  service; `/graphify` for documents uses the assistant.

Git does not keep the Graphify program or its graph. To restore them:

```powershell
python -m venv .claude\tools\graphify
.claude\tools\graphify\Scripts\python.exe -m pip install graphifyy==0.9.133
.claude\tools\graphify\Scripts\graphify.exe update .
```
