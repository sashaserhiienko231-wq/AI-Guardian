#!/usr/bin/env bash
# Builds the application for iPhone and iPad.
#
# Without an Apple Developer account the result is not signed, and no device accepts it:
#   build/AI-Guardian-iOS.xcarchive.zip   the archive for Xcode, which can sign it later
#   build/AI-Guardian-iOS-unsigned.ipa    the application alone
# With IOS_TEAM_ID=<ten characters> and the account in Xcode the archive is signed, and
# build/AI-Guardian-iOS.ipa is ready for TestFlight. See docs/IOS_SIGNING.md.
source "$(dirname "$0")/common.sh"

[ "$(uname)" = Darwin ] || fail "An iPhone application can only be built on a Mac."
need xcodebuild "Install Xcode from the App Store."
need pod "Install CocoaPods: https://guides.cocoapods.org/using/getting-started.html"
prepare

archive="$PWD/build/ios/archive/Runner.xcarchive"
rm -rf "$archive" build/ios/ipa
if [ -n "${IOS_TEAM_ID:-}" ]; then
  options=$(mktemp).plist
  sed "s/@TEAM@/$IOS_TEAM_ID/" ios/ExportOptions.plist > "$options"
  echo "DEVELOPMENT_TEAM = $IOS_TEAM_ID" > ios/Flutter/Signing.xcconfig
  flutter build ipa --release --export-options-plist "$options"
  rm -f "$options"
else
  rm -f ios/Flutter/Signing.xcconfig
  flutter build ipa --release --no-codesign
fi
app="$archive/Products/Applications/Runner.app"
expect "$app" Runner Info.plist Assets.car uk.lproj/InfoPlist.strings \
  Frameworks/App.framework/flutter_assets/assets/data/security_rules.json
[ "$(lipo -archs "$app/Runner")" = arm64 ] || fail "The application is not built for iPhones."

ditto -c -k --keepParent "$archive" "$root/build/AI-Guardian-iOS.xcarchive.zip"
if [ -n "${IOS_TEAM_ID:-}" ]; then
  cp build/ios/ipa/*.ipa "$root/build/AI-Guardian-iOS.ipa"
  finish AI-Guardian-iOS.xcarchive.zip AI-Guardian-iOS.ipa
else
  folder=$(mktemp -d)
  mkdir "$folder/Payload"
  ditto "$app" "$folder/Payload/Runner.app"
  ditto -c -k --keepParent "$folder/Payload" "$root/build/AI-Guardian-iOS-unsigned.ipa"
  rm -rf "$folder"
  echo "Not signed: IOS_TEAM_ID is not set."
  finish AI-Guardian-iOS.xcarchive.zip AI-Guardian-iOS-unsigned.ipa
fi
