# Build Guide

One script for every result. Each checks its tools, fetches the packages, runs the analysis and the
tests, builds the release, and stops when a file is missing. Every result is in `build` with its
size and SHA-256 on the screen.

| For | Script | On | Result in `build` |
| --- | --- | --- | --- |
| Windows | `scripts\build_windows.ps1` | Windows | `AI-Guardian-Windows.zip` |
| Android | `scripts\build_android.ps1` | Windows | `AI-Guardian-Android.apk` and `.aab` |
| macOS | `scripts/build_macos.sh` | Mac | `AI-Guardian-macOS.dmg` for both kinds of Mac |
| iPhone, iPad | `scripts/build_ios.sh` | Mac | `AI-Guardian-iOS.xcarchive.zip`, `AI-Guardian-iOS-unsigned.ipa` |
| Linux | `scripts/build_linux.sh` | Linux | `AI-Guardian-Linux-<processor>` as `.AppImage`, `.deb`, `.rpm`, `.tar.gz` |
| Browsers | `scripts/build_web.sh` | Any, on Windows in Git Bash | `AI-Guardian-Web.zip`, and `backend/web` for the server |

`-SkipTests` (PowerShell) or `SKIP_TESTS=1` (shell) leaves out the tests when they have just run.
Without a Mac or a Linux computer, let [GitHub](#on-github) build.

## Requirements

| Tool | Version used | For |
| --- | --- | --- |
| Flutter | 3.41.5 (Dart 3.11.3) | Everything |
| Android SDK | platform 36, NDK 28.2.13676358, JDK 17 or later | Android |
| Visual Studio | "Desktop development with C++" | Windows |
| Xcode, CocoaPods | Xcode 26 | macOS, iPhone, iPad |
| `clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev binutils squashfs-tools rpm curl` | Ubuntu 22.04 | Linux |
| Python | 3.12 | The server and its tests; any version 3 for the browser version |

Windows builds need Developer Mode, because Flutter links the plugins.

The scripts keep every file inside the project. The Android and C++ tools cannot
work in a path with spaces or non-Latin letters; in that case the scripts give the
project folder a temporary drive letter and remove it afterwards. A build made under
another path cannot be continued and starts from scratch.

## On GitHub

The workflow [Builds](../.github/workflows/builds.yml) runs after the tests of every pull request
and of `main`. To start it by hand, open **Actions**, **Builds**, **Run workflow**.

1. Each system builds its version with the same script as above.
2. Another computer starts the finished file, not the build folder: it looks whether the window
   appears, keeps a picture, and closes the program.
3. The last job compares the fingerprints and searches all files for keys, tokens, and private
   addresses.

The files wait under **Artifacts** for 90 days. Nothing is published by itself.
[Testing](TESTING.md#on-github) tells what each job checks.

## Windows

- Application: `apps\mobile\build\windows\x64\runner\Release\ai_guardian.exe`
- Package: `build\AI-Guardian-Windows.zip`

The folder contains the Flutter engine, the plugins, the assets, the Visual C++
runtime, and `README.txt`. It runs on a computer without development tools.

Windows 11 on ARM runs the same files through its built-in translation. Flutter 3.41.5 has no
engine for such computers yet, so there is no version of their own.

With a code signing certificate in your Windows certificate store, sign the program and its
libraries: `scripts\build_windows.ps1 -Certificate <thumbprint>`.

## Android for testing

`scripts\build_android.ps1` makes a release build signed with the debug
certificate of this computer. Do not publish it. Without this script, a release
build stops when no production key is configured.

## Android for publication

Create a key as described in [Android keystore setup](ANDROID_KEYSTORE_SETUP.md):

```powershell
scripts\build_android_production.ps1
```

The application ID is `com.aiguardian.mobile`. It cannot be changed after the
first publication, so confirm it before.

## macOS, iPhone, and iPad

```bash
scripts/build_macos.sh
scripts/build_ios.sh
```

Without a certificate the Mac program is signed only for itself, and the iPhone version is not
signed. [Signing for iPhone, iPad, and Mac](IOS_SIGNING.md) explains the rest.

## Linux

```bash
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev \
  binutils squashfs-tools rpm curl
scripts/build_linux.sh
```

The files need at least the version of glibc of the system that built them, therefore GitHub uses
Ubuntu 22.04. The script downloads the start program of the AppImage from its project and compares
it with a fixed fingerprint.

## Web

```bash
scripts/build_web.sh
```

The server hands the page out itself from `backend/web`, so the page and the API have one address
and `CORS_ORIGINS` stays as it is. Start the server and open `http://127.0.0.1:8000`.
`scripts\deploy_cloud_run.ps1` publishes the page together with the server and stops when it is
older than the sources.

A page on another address needs an entry in `CORS_ORIGINS` of the server.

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
