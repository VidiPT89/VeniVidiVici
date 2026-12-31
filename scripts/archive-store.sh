#!/bin/zsh
# Archives the sandboxed app for the Mac App Store and exports the package to send,
# into build/store. Needs the Apple developer team: TEAM_ID=XXXXXXXXXX scripts/archive-store.sh
#
# The same code as the app built by scripts/build-app.sh: what changes is the signature, which
# closes the app in the sandbox (Store/VeniVidiVici.entitlements). Closed in it, the app offers
# only Ollama and leaves updates to the store.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${TEAM_ID:?Set TEAM_ID to the Apple developer team id}"
command -v xcodegen >/dev/null || { echo "xcodegen is required: brew install xcodegen"; exit 1; }

out=build/store
rm -rf "$out/VeniVidiVici.xcarchive" "$out/export"
xcodegen generate --quiet

xcodebuild -project VeniVidiVici.xcodeproj -scheme VeniVidiVici -configuration Release \
  -derivedDataPath "$out/DerivedData" -archivePath "$out/VeniVidiVici.xcarchive" \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_IDENTITY="Apple Development" \
  CODE_SIGN_ENTITLEMENTS=Store/VeniVidiVici.entitlements ENABLE_HARDENED_RUNTIME=YES \
  -allowProvisioningUpdates archive | grep -E "error:|warning:|ARCHIVE" || true
[[ -d "$out/VeniVidiVici.xcarchive" ]] || { echo "The archive was not made."; exit 1; }

cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>export</string>
	<key>teamID</key>
	<string>$TEAM_ID</string>
</dict>
</plist>
PLIST

xcodebuild -exportArchive -archivePath "$out/VeniVidiVici.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$out/ExportOptions.plist" -allowProvisioningUpdates | grep -E "error:|EXPORT" || true
ls "$out/export"/*.pkg >/dev/null 2>&1 || { echo "The package was not exported."; exit 1; }
echo "Archive: $out/VeniVidiVici.xcarchive"
echo "Package: $(ls "$out/export"/*.pkg)"
