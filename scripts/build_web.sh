#!/usr/bin/env bash
# Builds the version for browsers. The server hands it out from backend/web; the same
# files are in build/AI-Guardian-Web.zip. On Windows start it from Git Bash.
source "$(dirname "$0")/common.sh"

for python in python3 python; do
  "$python" -c "" 2>/dev/null && break
done
"$python" -c "" || fail "Python 3 is missing. Install it from https://www.python.org/downloads/"
prepare

# Without --csp and --no-web-resources-cdn the page would need permissions that the
# server does not give: to create code while it runs and to load it from other sites.
flutter build web --release --csp --no-web-resources-cdn
cd build/web
# Drawing engines that this build never uses, and files for developers.
rm -f canvaskit/skwasm* canvaskit/wimp* canvaskit/*.symbols canvaskit/chromium/*.symbols \
  flutter.js flutter_service_worker.js .last_build_id
expect "$PWD" index.html start.css flutter_bootstrap.js main.dart.js version.json manifest.json \
  canvaskit/canvaskit.wasm canvaskit/chromium/canvaskit.wasm \
  scanner/zxing.js scanner/zxing_reader.wasm assets/assets/data/security_rules.json \
  assets/packages/flutter_local_notifications_web/web/notifications_service_worker.js

cd "$root"
# deploy_cloud_run.ps1 compares it with the current sources.
git rev-parse HEAD:apps/mobile > apps/mobile/build/web/source.txt 2>/dev/null ||
  echo unknown > apps/mobile/build/web/source.txt
rm -rf backend/web
cp -R apps/mobile/build/web backend/web
"$python" -c "import shutil; shutil.make_archive('build/AI-Guardian-Web', 'zip', 'backend/web')"
# The server sends the packed files, a quarter of the size, to every browser.
find backend/web -type f -size +1k ! -name '*.png' -exec gzip -9 -k -n {} +
echo "backend/web: $(find backend/web -type f ! -name '*.gz' | wc -l | tr -d ' ') files of version $version"
finish AI-Guardian-Web.zip
