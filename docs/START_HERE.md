# Start Here

## Use the application

- Windows: extract `AI-Guardian-Windows.zip` and open `ai_guardian.exe`.
- Mac: open `AI-Guardian-macOS.dmg` and drag the program to Applications.
- Linux: open the `.AppImage`, or install the `.deb` or the `.rpm`.
- Android and Chromebook: copy `AI-Guardian-Android.apk` to the device and open it.
- iPhone, iPad, and everything else: open the address of the server in the browser.

Links, messages, QR codes, passwords, and lessons work without a server.
[Installation](INSTALLATION.md) tells where the files are and has the details.

## Add your own server

```powershell
scripts\setup.ps1
scripts\start_backend.ps1
```

Open `http://127.0.0.1:8000/docs` to see the API, then enter
`http://127.0.0.1:8000` in the settings of the application on the same computer.
[Configuration](CONFIGURATION.md) explains tokens, a phone in the same network,
and the providers. In short:

- Gemini: put your key into `GEMINI_API_KEY` in `.env`, save the file, and press
  "Check the Gemini API connection" in the settings of the application.
- Gmail: follow [Gmail setup](GMAIL_SETUP.md).
- Google Safe Browsing: create a key, put it into `GOOGLE_SAFE_BROWSING_API_KEY`, and press the
  round arrow on its card, see [Configuration](CONFIGURATION.md#google-safe-browsing).

## The server in the cloud

It works while your computer is off, for all your devices and for friends.
[The server in the cloud](CLOUD_DEPLOYMENT.md) explains everything; the usual commands are:

```powershell
scripts\cloud_people.ps1 -Invite olena
scripts\deploy_cloud_run.ps1
```

## Tests

```powershell
scripts\run_all_tests.ps1
```

## Builds

```powershell
scripts\build_android.ps1
scripts\build_windows.ps1
```

The other systems are in the [Build guide](BUILD_GUIDE.md).
