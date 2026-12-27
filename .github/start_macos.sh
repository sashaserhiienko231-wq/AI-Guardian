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

close_program() {
  # Flutter asks the application first, answers "User canceled", and quits a moment later.
  osascript -e 'quit app "AI Guardian"' || true
  for _ in $(seq 15); do pgrep -x 'AI Guardian' > /dev/null || return 0; sleep 1; done
  echo "The program did not close." >&2
  exit 1
}
window() { # <question or order> [<value>]
  osascript -e "tell application \"System Events\" to $1 window 1 of process \"AI Guardian\" ${2:-}"
}

open "$app"
for _ in $(seq 40); do pgrep -x 'AI Guardian' && break; sleep 1; done
sleep 12
screencapture -x "$picture"
running=$(pgrep -x 'AI Guardian') || { echo "The program ended by itself." >&2; exit 1; }
echo "$(uname -m), memory: $(ps -o rss= -p "$running" | awk '{ print int($1 / 1024) " MB" }')"
window 'get {name, size} of'

# A second start only shows the window that is open.
open "$app"
sleep 2
[ "$(pgrep -x 'AI Guardian')" = "$running" ]

# The next window is as large as the last one and stands in the same place.
window 'set position of' 'to {100, 80}'
window 'set size of' 'to {800, 560}'
sleep 1
before=$(window 'get {position, size} of')
close_program
open "$app"
sleep 12
after=$(window 'get {position, size} of')
[ "$after" = "$before" ] || { echo "The window opened again at $after and not $before." >&2; exit 1; }
close_program
if ls ~/Library/Logs/DiagnosticReports/AI\ Guardian* 2>/dev/null; then
  head -60 ~/Library/Logs/DiagnosticReports/AI\ Guardian*
  exit 1
fi
ls ~/Library/Application\ Support/com.aiguardian.desktop
echo "Started and closed."
