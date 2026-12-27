#!/usr/bin/env bash
# Runs the device tests in the simulator of an iPhone, then starts the application there
# and on an iPad. A simulator has no camera and runs no checks in the background.
set -euo pipefail
id=com.aiguardian.mobile
app=apps/mobile/build/ios/iphonesimulator/Runner.app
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
build() { (cd apps/mobile && flutter build ios --simulator --debug "$@"); }
boot "$phone"

# "flutter test" begins to listen only after it has started the application. A slow
# computer misses the line that it waits for, and then it never ends (flutter/flutter,
# issue 181771). So the application runs the tests alone, and the log has the result.
log=pictures/ios-tests.log
# shellcheck disable=SC2086
build -t integration_test/app_test.dart $TEST_DEFINES
xcrun simctl install "$phone" "$app"
xcrun simctl spawn "$phone" log stream --style compact --predicate 'process == "Runner"' > "$log" &
for _ in $(seq 60); do [ -s "$log" ] && break; sleep 1; done
xcrun simctl launch "$phone" $id
for _ in $(seq 300); do
  grep -qE 'All tests passed|Some tests failed' "$log" && break
  sleep 2
done
kill %1
grep -oE '[0-9]+:[0-9]+ \+[0-9]+.*' "$log" || true
grep -q 'All tests passed' "$log" || { tail -300 "$log"; echo "The tests did not pass." >&2; exit 1; }
build

for device in "iphone $phone" "ipad $tablet"; do
  read -r name number <<< "$device"
  boot "$number"
  xcrun simctl install "$number" "$app"
  xcrun simctl launch "$number" $id
  sleep 20
  xcrun simctl io "$number" screenshot "pictures/ios-$name.png"
  # Fails when the application is not running any more.
  xcrun simctl terminate "$number" $id
  xcrun simctl shutdown "$number"
done
