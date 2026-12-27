#!/usr/bin/env bash
# Installs the finished APK in an emulator, starts it as on a phone and as on a
# Chromebook, then runs the device tests: start_android.sh <Android API>
set -euo pipefail
mkdir -p pictures
id=com.aiguardian.mobile
picture() { adb exec-out screencap -p > "pictures/android-$1.png"; }
start() {
  adb shell am force-stop $id
  adb shell am start -W -n $id/com.example.ai_guardian.MainActivity | grep -E 'Status|TotalTime'
  sleep 12
  adb shell pidof $id > /dev/null || { echo "The application ended by itself." >&2; exit 1; }
}

adb logcat -c || true
adb install AI-Guardian-Android.apk
start
picture "$1-phone"
echo "Memory: $(adb shell dumpsys meminfo $id | grep -m 1 'TOTAL' | awk '{ print int($2 / 1024) " MB" }')"

# A wide screen with a keyboard and a mouse.
adb shell wm size 1920x1200
adb shell wm density 160
start
picture "$1-wide"
adb shell wm size reset
adb shell wm density reset
# Programs of the emulator itself fail sometimes, and that says nothing.
if adb logcat -d | grep -E "Process: $id|ANR in $id|E/flutter|E flutter"; then
  adb logcat -d | grep -A 30 'FATAL EXCEPTION' || true
  echo "The application reported an error." >&2
  exit 1
fi

# The tests are signed by another certificate than the APK.
adb uninstall $id
cd apps/mobile
flutter test integration_test -d emulator-5554 \
  --dart-define=TEST_SERVER=http://10.0.2.2:8000 \
  --dart-define=TEST_TOKEN=only-for-the-tests-of-this-project
