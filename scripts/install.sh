#!/bin/zsh
# Builds the app, installs it in /Applications (replacing an older copy) and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh
osascript -e 'quit app "VeniVidiVici"' >/dev/null 2>&1 || true
rm -rf /Applications/VeniVidiVici.app
cp -R build/VeniVidiVici.app /Applications/VeniVidiVici.app
open /Applications/VeniVidiVici.app
