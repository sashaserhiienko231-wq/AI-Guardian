# Android production keystore setup

No keystore or signing secret is included in this repository.

## Create a private keystore

Run in a trusted environment and keep the keystore outside the source tree:

```powershell
keytool -genkeypair -v `
  -keystore F:\secure\ai_guardian_upload.jks `
  -alias ai_guardian_upload `
  -keyalg RSA `
  -keysize 4096 `
  -validity 10000
```

Do not include passwords, private-key material, or the keystore itself in source
control, chat, screenshots, terminal output, or documentation.

## Environment configuration

Set four local environment variables in the build process:

```powershell
$env:AI_GUARDIAN_KEYSTORE='F:\secure\ai_guardian_upload.jks'
$env:AI_GUARDIAN_STORE_PASSWORD='<local-store-password>'
$env:AI_GUARDIAN_KEY_ALIAS='ai_guardian_upload'
$env:AI_GUARDIAN_KEY_PASSWORD='<local-key-password>'
```

Environment variables take precedence over the optional protected property file.

## Protected properties file

An optional `apps/mobile/android/key.properties` file may contain:

```text
storeFile=F:\\secure\\ai_guardian_upload.jks
storePassword=<local-store-password>
keyAlias=ai_guardian_upload
keyPassword=<local-key-password>
```

`android/key.properties` and `*.jks`/`*.keystore` are excluded by `.gitignore`.

## Build

```powershell
scripts\build_android_production.ps1
```

The script requires a real keystore and makes two files: `build/AI-Guardian-Android.apk` for a
direct installation and `build/AI-Guardian-Android.aab` for Google Play. Keep the keystore and its
passwords safe: without them a published application cannot be updated.

## Verify

```powershell
java -jar "$env:ANDROID_HOME\build-tools\36.1.0\lib\apksigner.jar" verify --verbose --print-certs `
  build\AI-Guardian-Android.apk
```

Debug builds use the Android debug certificate. `scripts\build_android.ps1` makes a
release build with the same certificate for testing on your own phone. It sets
`AI_GUARDIAN_ALLOW_DEBUG_SIGNING=true` for that single build; without the variable
Gradle stops a release build that has no production key.
