# Signing for iPhone, iPad, and Mac

Apple decides with a signature which programs may start. This repository holds no certificate, and
none was made up: the finished files are unsigned, or on a Mac signed only for themselves.

| Without a paid account | With the [Apple Developer Program](https://developer.apple.com/programs/), 99 USD a year |
| --- | --- |
| Mac: everybody can use the program after confirming its first start | It starts without a warning |
| iPhone, iPad: only from Xcode, on your own device, for 7 days | TestFlight and the App Store |
| The browser version works on every iPhone and iPad | The same |

Joining costs money and needs the identity of a person or a company, so only the owner of the
project can decide about it. No script pays, registers, or uploads anything.

## Your own iPhone, without paying

You need a Mac with Xcode and Flutter, see the [Build guide](BUILD_GUIDE.md).

1. In Xcode open **Settings**, **Accounts** and add your Apple Account.
2. Run `flutter pub get` in `apps/mobile` and open `ios/Runner.xcworkspace`.
3. Under **Runner**, **Signing & Capabilities** choose your **Personal Team**. If Xcode says that
   `com.aiguardian.mobile` is taken, enter another identifier, but do not commit it.
4. Connect the iPhone and switch on **Settings**, **Privacy & Security**, **Developer Mode** on it.
5. Run `flutter run --release`.

After 7 days repeat the last step; the history stays.

## TestFlight and the App Store

1. Join the Apple Developer Program. **Membership details** shows the team ID of ten characters.
2. Register the identifier `com.aiguardian.mobile` under
   [Identifiers](https://developer.apple.com/account/resources/identifiers/list). It cannot be
   changed after the first publication, so confirm it before.
3. Create the application in [App Store Connect](https://appstoreconnect.apple.com).
4. Add the account in Xcode under **Settings**, **Accounts**.
5. Build on the Mac:

   ```bash
   IOS_TEAM_ID=ABCDE12345 scripts/build_ios.sh
   ```

   Xcode creates the certificate and the profile. The result is `build/AI-Guardian-iOS.ipa`.
   The team ID is no secret; the script keeps it in a file that Git ignores.
6. Upload the file with [Transporter](https://apps.apple.com/app/transporter/id1450874784) and
   invite testers under **TestFlight**.

The unsigned archive of GitHub, `AI-Guardian-iOS.xcarchive.zip`, can be signed too: extract it on a
Mac, open it with Xcode, and choose **Distribute App**.

What the project already has: icons, a launch screen, the reasons for the camera, the pictures,
and the local network in Ukrainian and English, the answer about encryption (only the usual one,
`ITSAppUsesNonExemptEncryption`), and **Delete my data** in the settings. What the owner still has
to provide: the public address of the [Privacy policy](PRIVACY_POLICY.md), the answers about
collected data, pictures for the store, and an access for the people at Apple who test it. Google
must confirm the sign-in to Gmail before strangers can use it, see
[Google sign-in for everybody](GOOGLE_PRODUCTION.md).

Raise the number after `+` in `apps/mobile/pubspec.yaml` before every upload.

## Mac

1. In Xcode open **Settings**, **Accounts**, **Manage Certificates** and add a
   **Developer ID Application** certificate.
2. Save the access for the check by Apple once. The command asks for an app-specific password from
   [account.apple.com](https://account.apple.com) and keeps it in the keychain:

   ```bash
   xcrun notarytool store-credentials ai-guardian --apple-id <Apple Account> --team-id ABCDE12345
   ```

3. Build:

   ```bash
   MACOS_SIGN_IDENTITY="Developer ID Application: Name (ABCDE12345)" \
     MACOS_NOTARY_PROFILE=ai-guardian scripts/build_macos.sh
   ```

The script signs every part with the protected runtime, sends the disk image to Apple, waits for
the answer, and attaches it. Check the result with
`spctl --assess --type open --context context:primary-signature --verbose build/AI-Guardian-macOS.dmg`.

The program is not meant for the Mac App Store: programs there run in a sandbox, which hides the
running programs from the process check.

This way with a real certificate has not been tried, because the project has none.
