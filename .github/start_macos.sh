#!/usr/bin/env bash
# Installs the program from its disk image, starts it and closes it again:
#   bash .github/start_macos.sh <disk image> <picture>
set -euo pipefail
image=$1 picture=$2
mkdir -p "$(dirname "$picture")"
app="/Applications/AI Guardian.app"
hdiutil attach -quiet -nobrowse -mountpoint /tmp/ai-guardian "$image"
ditto "/tmp/ai-guardian/AI Guardian.app" "$app"
hdiutil detach -quiet /tmp/ai-guardian
codesign --verify --deep --strict --verbose=2 "$app"
codesign --display --verbose=2 --entitlements - "$app"

open "$app"
for _ in $(seq 40); do pgrep -x 'AI Guardian' && break; sleep 1; done
sleep 12
screencapture -x "$picture"
running=$(pgrep -x 'AI Guardian') || { echo "The program ended by itself." >&2; exit 1; }
echo "$(uname -m), memory: $(ps -o rss= -p "$running" | awk '{ print int($1 / 1024) " MB" }')"
osascript -e 'tell application "System Events" to get {name, size} of windows of process "AI Guardian"' ||
  echo "This computer does not let a script look at windows."

# A second start only shows the window that is open.
open "$app"
sleep 2
[ "$(pgrep -x 'AI Guardian')" = "$running" ]

# Flutter asks the application first, answers "User canceled", and quits a moment later.
osascript -e 'quit app "AI Guardian"' || true
for _ in $(seq 15); do pgrep -x 'AI Guardian' > /dev/null || break; sleep 1; done
if pgrep -x 'AI Guardian'; then echo "The program did not close." >&2; exit 1; fi
if ls ~/Library/Logs/DiagnosticReports/AI\ Guardian* 2>/dev/null; then
  head -60 ~/Library/Logs/DiagnosticReports/AI\ Guardian*
  exit 1
fi
ls ~/Library/Application\ Support/com.aiguardian.desktop
echo "Started and closed."
