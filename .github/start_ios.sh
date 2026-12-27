#!/usr/bin/env bash
# Runs the device tests in the simulator of an iPhone, then starts the application there
# and on an iPad. A simulator has no camera and runs no checks in the background.
set -euo pipefail
mkdir -p pictures
simulator() {
  xcrun simctl list devices available | grep "^ *$1" | grep -oE '[0-9A-F-]{36}' | head -1
}
phone=$(simulator iPhone)
tablet=$(simulator iPad)
xcrun simctl list devices available | grep -E "$phone|$tablet"

boot() {
  xcrun simctl boot "$1" 2>/dev/null || true
  xcrun simctl bootstatus "$1" -b > /dev/null
}
boot "$phone"
cd apps/mobile
# shellcheck disable=SC2086
flutter test integration_test -d "$phone" $TEST_DEFINES
flutter build ios --simulator --debug
cd ../..

for device in "iphone $phone" "ipad $tablet"; do
  read -r name number <<< "$device"
  boot "$number"
  xcrun simctl install "$number" apps/mobile/build/ios/iphonesimulator/Runner.app
  xcrun simctl launch "$number" com.aiguardian.mobile
  sleep 20
  xcrun simctl io "$number" screenshot "pictures/ios-$name.png"
  # Fails when the application is not running any more.
  xcrun simctl terminate "$number" com.aiguardian.mobile
done
