#!/bin/zsh
# Builds the release app into build/VeniVidiVici.app.
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null || { echo "xcodegen is required: brew install xcodegen"; exit 1; }

xcodegen generate --quiet
xcodebuild -project VeniVidiVici.xcodeproj -scheme VeniVidiVici -configuration Release \
  -derivedDataPath build/DerivedData build | grep -E "error:|warning:|BUILD" || true

rm -rf build/VeniVidiVici.app
cp -R build/DerivedData/Build/Products/Release/VeniVidiVici.app build/VeniVidiVici.app

# Debug symbols carry the paths of the machine that built the app: leave them out, then sign again.
strip -S -x build/VeniVidiVici.app/Contents/MacOS/VeniVidiVici 2>/dev/null

# With a Developer ID certificate in the keychain the app is signed with it. Without one it gets a local
# signature, good for the Mac that built it. For a copy other Macs open without a warning: scripts/notarize.sh.
identity=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ { print $2; exit }')
if [[ -n "$identity" ]]; then
  codesign --force --options runtime --timestamp --sign "$identity" build/VeniVidiVici.app
  echo "Built build/VeniVidiVici.app, signed with a Developer ID"
else
  codesign --force --sign - build/VeniVidiVici.app
  echo "Built build/VeniVidiVici.app"
fi
