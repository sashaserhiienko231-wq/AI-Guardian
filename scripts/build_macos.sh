#!/usr/bin/env bash
# Builds the application for every Mac, Apple Silicon and Intel: build/AI-Guardian-macOS.dmg
#
# Without a certificate the application is only signed for itself ("ad hoc"), and macOS
# warns before the first start. With an Apple Developer account:
#   MACOS_SIGN_IDENTITY="Developer ID Application: Name (TEAMID)"  signs it,
#   MACOS_NOTARY_PROFILE=<profile of "xcrun notarytool store-credentials">  lets Apple check it.
source "$(dirname "$0")/common.sh"

[ "$(uname)" = Darwin ] || fail "A Mac application can only be built on a Mac."
need xcodebuild "Install Xcode from the App Store."
need pod "Install CocoaPods: https://guides.cocoapods.org/using/getting-started.html"
prepare

flutter build macos --release
app="$PWD/build/macos/Build/Products/Release/AI Guardian.app"
expect "$app/Contents" "MacOS/AI Guardian" Info.plist Resources/AppIcon.icns \
  Frameworks/App.framework/Resources/flutter_assets/assets/data/security_rules.json
for part in "MacOS/AI Guardian" Frameworks/App.framework/App; do
  kinds=$(lipo -archs "$app/Contents/$part")
  [[ $kinds == *arm64* && $kinds == *x86_64* ]] || fail "$part works only on $kinds."
done

if [ -n "${MACOS_SIGN_IDENTITY:-}" ]; then
  sign() { codesign --force --timestamp --options runtime --sign "$MACOS_SIGN_IDENTITY" "$@"; }
  find "$app/Contents/Frameworks" -depth \( -name '*.framework' -o -name '*.dylib' \) -print0 |
    while IFS= read -r -d '' part; do sign "$part"; done
  sign --entitlements macos/Runner/Release.entitlements "$app"
fi
codesign --verify --deep --strict "$app"
if codesign --display --entitlements - "$app" 2>/dev/null | grep get-task-allow > /dev/null; then
  fail "This build lets debuggers read its memory, see macos/Runner/Configs/Release.xcconfig."
fi

image="$root/build/AI-Guardian-macOS.dmg"
folder=$(mktemp -d)
ditto "$app" "$folder/AI Guardian.app"
ln -s /Applications "$folder/Applications"
[ -n "${MACOS_NOTARY_PROFILE:-}" ] || cp macos/README.txt "$folder/"
hdiutil create -quiet -volname "AI Guardian" -srcfolder "$folder" -format UDZO -ov "$image"
rm -rf "$folder"
hdiutil verify -quiet "$image"

if [ -n "${MACOS_SIGN_IDENTITY:-}" ]; then
  codesign --timestamp --sign "$MACOS_SIGN_IDENTITY" "$image"
fi
if [ -n "${MACOS_NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$image" --keychain-profile "$MACOS_NOTARY_PROFILE" --wait
  xcrun stapler staple "$image"
elif [ -n "${MACOS_SIGN_IDENTITY:-}" ]; then
  echo "Signed, but not checked by Apple: MACOS_NOTARY_PROFILE is not set."
else
  echo "Not signed with a Developer ID: macOS warns before the first start."
fi
finish AI-Guardian-macOS.dmg
