#!/bin/zsh
# Builds the app signed with a Developer ID, has Apple notarise it, and leaves
# build/VeniVidiVici.app and build/VeniVidiVici.zip ready to publish.
# Needs the Apple developer team, signed in under Xcode, Settings, Accounts:
#   TEAM_ID=XXXXXXXXXX scripts/notarize.sh
# Xcode makes the Developer ID certificate the first time, and sends the app with that account,
# so no password is asked for.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${TEAM_ID:?Set TEAM_ID to the Apple developer team id}"
command -v xcodegen >/dev/null || { echo "xcodegen is required: brew install xcodegen"; exit 1; }

out=build/devid
rm -rf "$out"
xcodegen generate --quiet

xcodebuild -project VeniVidiVici.xcodeproj -scheme VeniVidiVici -configuration Release \
  -derivedDataPath "$out/DerivedData" -archivePath "$out/VeniVidiVici.xcarchive" \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_IDENTITY="Apple Development" \
  ENABLE_HARDENED_RUNTIME=YES -allowProvisioningUpdates archive | grep -E "error:|warning:|ARCHIVE" || true
app="$out/VeniVidiVici.xcarchive/Products/Applications/VeniVidiVici.app"
[[ -d "$app" ]] || { echo "The archive was not made."; exit 1; }

# Debug symbols carry the paths of the machine that built the app: leave them out. The export signs again.
strip -S -x "$app/Contents/MacOS/VeniVidiVici" 2>/dev/null

cat > "$out/Options.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>developer-id</string>
	<key>destination</key>
	<string>upload</string>
	<key>teamID</key>
	<string>$TEAM_ID</string>
	<key>signingStyle</key>
	<string>automatic</string>
</dict>
</plist>
PLIST

xcodebuild -exportArchive -archivePath "$out/VeniVidiVici.xcarchive" -exportPath "$out/upload" \
  -exportOptionsPlist "$out/Options.plist" -allowProvisioningUpdates | grep -E "error|EXPORT" || true

echo "Waiting for Apple to notarise the app…"
for attempt in {1..60}; do
  if xcodebuild -exportNotarizedApp -archivePath "$out/VeniVidiVici.xcarchive" -exportPath "$out/notarized" \
    2>&1 | grep -q "EXPORT SUCCEEDED"; then
    break
  fi
  sleep 20
done
[[ -d "$out/notarized/VeniVidiVici.app" ]] || { echo "Apple did not notarise the app in time. Look in Xcode, Organizer."; exit 1; }

rm -rf build/VeniVidiVici.app build/VeniVidiVici.zip
cp -R "$out/notarized/VeniVidiVici.app" build/VeniVidiVici.app
xcrun stapler validate build/VeniVidiVici.app
spctl --assess --type execute -vv build/VeniVidiVici.app
ditto -c -k --keepParent build/VeniVidiVici.app build/VeniVidiVici.zip
echo "Notarised: build/VeniVidiVici.app and build/VeniVidiVici.zip"
