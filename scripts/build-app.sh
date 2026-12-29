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
codesign --force --sign - build/VeniVidiVici.app
echo "Built build/VeniVidiVici.app"
