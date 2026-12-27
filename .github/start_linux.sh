#!/usr/bin/env bash
# Starts a finished build the way a person does and closes it again:
#   xvfb-run -a bash .github/start_linux.sh <program> <picture>
set -euo pipefail
if [ -z "${OWN_SESSION:-}" ]; then
  OWN_SESSION=1 exec dbus-run-session -- bash "$0" "$@"
fi
program=$1 picture=$2
mkdir -p "$(dirname "$picture")"
HOME=$(mktemp -d)
export HOME
log="$HOME/log.txt"
echo -n test | gnome-keyring-daemon --unlock --components=secrets > /dev/null
openbox &
sleep 1

windows() { wmctrl -l | grep -c 'AI Guardian' || true; }
open_program() {
  "$program" > "$log" 2>&1 &
  app=$!
  for _ in $(seq 40); do
    [ "$(windows)" = 1 ] && return
    kill -0 $app || { cat "$log"; echo "The program ended by itself." >&2; exit 1; }
    sleep 1
  done
}
close_program() {
  wmctrl -c 'AI Guardian'
  for _ in $(seq 10); do kill -0 $app 2>/dev/null || break; sleep 1; done
  wait $app
}

open_program
sleep 8
import -window root "$picture"
cat "$log"
[ "$(windows)" = 1 ] || { echo "The program shows no window." >&2; exit 1; }
for process in /proc/[0-9]*; do
  [ "$(cat "$process/comm" 2>/dev/null)" = ai_guardian ] && grep VmRSS "$process/status"
done

# A second start only shows the window that is open.
timeout 20 "$program"
[ "$(windows)" = 1 ]

# The next window is as large as the last one.
wmctrl -r 'AI Guardian' -e 0,-1,-1,900,700
sleep 2
close_program
open_program
sleep 2
size=$(wmctrl -lG | awk '/AI Guardian/ { print $5 "x" $6 }')
[ "$size" = 900x700 ] || { echo "The window opened again with $size." >&2; exit 1; }
close_program
ls "$HOME/.local/share/com.aiguardian.desktop"
echo "Started and closed."
