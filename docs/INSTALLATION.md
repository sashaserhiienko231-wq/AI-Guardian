# Installation

One application for Windows, macOS, Linux, Android, iPhone, iPad, and browsers. Its checks need no
account, no server, and no connection. A [server](#server-optional) adds the rest.

## Where the files are

GitHub builds every file after the tests and starts it. Open
[Actions, CI](https://github.com/sashaserhiienko231-wq/AI-Guardian/actions/workflows/ci.yml), choose
the newest run of `main` with a green mark, and take the file from **Artifacts** at the bottom.
GitHub asks for an account and deletes the files after 90 days. The scripts of the
[Build guide](BUILD_GUIDE.md) make the same files on your own computer in the folder `build`.

| Device | Artifact | What to open |
| --- | --- | --- |
| Windows 10 and 11 | `AI-Guardian-Windows` | `AI-Guardian-Windows.zip` |
| Mac | `AI-Guardian-macOS` | `AI-Guardian-macOS.dmg` |
| Linux, Intel or AMD | `AI-Guardian-Linux-x86_64` | [Four kinds](#linux) |
| Linux, ARM | `AI-Guardian-Linux-aarch64` | The same four kinds |
| Android, Chromebook | `AI-Guardian-Android` | `AI-Guardian-Android.apk` |
| iPhone, iPad | `AI-Guardian-iOS` | Needs [your signature](#iphone-and-ipad) first |
| Every device with a browser | none | [The address of the server](#browser) |

`SHA256SUMS` holds the fingerprints of all files. Compare them with
`Get-FileHash <file>` on Windows, `shasum -a 256 <file>` on a Mac, or `sha256sum <file>` on Linux.

None of the files has a paid signature, so Windows and macOS warn before the first start.

## Windows

Requirements: 64-bit Windows 10 or 11, or Windows 11 with an ARM processor, which translates the
program itself. The Visual C++ runtime is included.

1. Extract the whole `AI-Guardian-Windows.zip` to its own folder.
2. Open `ai_guardian.exe`. It needs the other files next to it.

The program has no paid signing certificate, so SmartScreen may show a warning:
choose "More info", then "Run anyway". To remove the application, delete the
folder and `%APPDATA%\AI Guardian contributors\AI Guardian`.

Only one window can be open; a second start shows the first one. Damaged settings
are restored from the last successful start, and the damaged file stays in the
folder above as `shared_preferences.json.damaged`.

## macOS

Requirements: macOS 10.15 or later, with an Apple chip or an Intel processor.

1. Open `AI-Guardian-macOS.dmg` and drag AI Guardian to **Applications**.
2. Open it from there. macOS says that it could not check the program. Close the message, open
   **System Settings**, **Privacy & Security**, and choose **Open Anyway** at the bottom. On
   macOS 14 and older, right-click the program and choose **Open**. Once is enough.

The token of a server and the personal key are in the keychain. After an update macOS may ask
whether AI Guardian may open them, because a program without a signature of Apple counts as a new
one: choose **Always Allow**.

To remove the application, move it to the trash together with the folder
`~/Library/Application Support/com.aiguardian.desktop`.

## Linux

Requirements: a 64-bit system with glibc 2.34 or later, for example Ubuntu 22.04, Linux Mint 21,
Debian 12, or Fedora 36, GTK 3, and a password store: GNOME Keyring or KWallet. The usual desktops
have them.

| File | For | How |
| --- | --- | --- |
| `.AppImage` | Every distribution, no installation | `chmod +x AI-Guardian-Linux-x86_64.AppImage`, then open it |
| `.deb` | Debian, Ubuntu, Linux Mint | `sudo apt install ./AI-Guardian-Linux-x86_64.deb` |
| `.rpm` | Fedora | `sudo dnf install ./AI-Guardian-Linux-x86_64.rpm` |
| `.tar.gz` | A folder that needs no rights | Extract it and open `ai_guardian` |

An installed package appears in the menu as AI Guardian. If an AppImage does not start because the
system has no FUSE, add `--appimage-extract-and-run`.

Remove it with `sudo apt remove ai-guardian` or `sudo dnf remove ai-guardian`. The history is in
`~/.local/share/com.aiguardian.desktop`, the token and the personal key in the password store.

## Android

Requirements: Android 7.0 or later, on a 32-bit or 64-bit processor.

1. Copy `AI-Guardian-Android.apk` to the phone and open it.
2. Allow the installation from this source when Android asks.

Or, with USB debugging:

```powershell
adb install build\AI-Guardian-Android.apk
```

An APK made by `scripts\build_android.ps1` is signed with the debug certificate
of the computer that built it. Android does not update it with an APK that has
another signature: remove the application first, which also deletes its history. This is also true
for the files of GitHub, because every run there has an own debug certificate.

The camera permission is requested when the QR scanner is opened. A picture from
the gallery works without it. Android 13 and later asks for notifications when the
mail check is turned on; without them the results are still listed in the application.

`AI-Guardian-Android.aab` is the format of Google Play and cannot be installed directly.

## Chromebook

ChromeOS is not a platform of its own for Flutter. A Chromebook uses one of the other versions:

- the [browser version](#browser), which needs nothing
- the Android version. Without Google Play this needs the switch **Settings**, **About ChromeOS**,
  **Linux development environment**, **Develop Android apps**, **Enable ADB debugging**, and then
  `adb connect arc` and `adb install AI-Guardian-Android.apk` in the Linux terminal. A Chromebook
  managed by a school or a company usually does not allow it.

The Android version follows the size of the window and can be used with a keyboard and a mouse.

## iPhone and iPad

Requirements: iOS or iPadOS 14 or later.

Apple allows no application without a signature. Until the project has a paid account, there are
two ways:

- **The browser version**, which everybody can use: open the [address](#browser) in Safari, press
  **Share**, and choose **Add to Home Screen**. It then opens like an application. The icon keeps
  its own data, apart from Safari, so connect the server only after opening it.
- **From a Mac with Xcode**, only for your own device and for 7 days, see
  [Signing for iPhone, iPad, and Mac](IOS_SIGNING.md). TestFlight is described there too.

## Browser

Open the address of the server in Chrome, Edge, Firefox, or Safari. Nothing is installed. The
checks run in the browser itself, so they work at once, also without a token. To use the server:

1. Press **Connect a server** on the overview.
2. Paste the invitation, or enter only the token: the address is already there.
3. Press **Save and check**.

A browser gives a page less than a program gets:

- The history, the settings, and the token belong to this browser profile and disappear when its
  data is deleted; Safari does this by itself after 7 days without a visit, unless the page is on
  the home screen. With a server the history stays there.
- A browser has no protected storage. The token is encrypted, but the key lies next to it. Do not
  save a token on a computer that you share.
- The camera works only over HTTPS and after your permission. A picture with a code always works.
- New mail is checked only while the page is open.
- No browser shows a page the programs that are running, so there is no process check.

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
