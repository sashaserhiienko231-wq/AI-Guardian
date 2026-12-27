# Shared by the build scripts for Linux, macOS, iOS and browsers.
# SKIP_TESTS=1 leaves out the tests, for example when they have just run.
set -euo pipefail
trap 'echo "The build stopped at line $LINENO of $(basename "$0")." >&2' ERR
cd "$(dirname "${BASH_SOURCE[0]}")/.."
root=$PWD

fail() {
  echo "Error: $*" >&2
  exit 1
}

# need <program> <how to get it>
need() {
  command -v "$1" >/dev/null || fail "$1 is missing. $2"
}

# Leaves the shell in the folder of the application.
prepare() {
  need flutter "Install Flutter 3.41.5: https://docs.flutter.dev/install"
  cd "$root/apps/mobile"
  flutter --version
  flutter pub get
  if [ -n "${SKIP_TESTS:-}" ]; then
    echo "The tests are left out (SKIP_TESTS)."
  else
    flutter analyze
    flutter test
  fi
  version=$(sed -n 's/^version: \([0-9.]*\).*/\1/p' pubspec.yaml)
  mkdir -p "$root/build"
}

# A build counts only when its files are there: expect <folder> <file>...
expect() {
  local folder=$1 file
  shift
  for file in "$@"; do
    [ -s "$folder/$file" ] || fail "The build has no $file in $folder."
  done
}

# Prints the size and the fingerprint of every finished file and keeps the latter.
finish() {
  cd "$root/build"
  local file sum
  for file in "$@"; do
    [ -s "$file" ] || fail "build/$file was not created."
    sum=$( (sha256sum "$file" 2>/dev/null || shasum -a 256 "$file") | cut -d ' ' -f 1)
    echo "$sum  $file" > "$file.sha256"
    echo "build/$file  $(du -h "$file" | cut -f 1)  SHA-256: $sum"
  done
}
