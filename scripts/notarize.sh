#!/bin/zsh
# Has Apple notarise build/VeniVidiVici.app, so it opens on any Mac without a warning,
# and leaves build/VeniVidiVici.zip ready to publish.
#
# Needs, once:
#   1. A "Developer ID Application" certificate: Xcode, Settings, Accounts, Manage Certificates, +.
#   2. A sign-in kept in the keychain under the name VeniVidiVici:
#        xcrun notarytool store-credentials VeniVidiVici --apple-id <your Apple ID> --team-id <your team>
#      It asks for an app-specific password, made at account.apple.com.
set -euo pipefail
cd "$(dirname "$0")/.."

profile="${1:-VeniVidiVici}"
app=build/VeniVidiVici.app
zip=build/VeniVidiVici.zip

[[ -d $app ]] || { echo "Build the app first: scripts/build-app.sh"; exit 1; }
codesign -dv $app 2>&1 | grep -q "Authority=Developer ID Application" || {
  echo "The app has no Developer ID signature. Create the certificate (see the top of this file) and run scripts/build-app.sh again."
  exit 1
}
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 || {
  echo "No sign-in named $profile in the keychain (see the top of this file)."
  exit 1
}

rm -f $zip
ditto -c -k --keepParent $app $zip
xcrun notarytool submit $zip --keychain-profile "$profile" --wait
xcrun stapler staple $app
# The ticket now travels inside the app: zip it again, so the download carries it.
rm -f $zip
ditto -c -k --keepParent $app $zip
spctl --assess --type execute -vv $app
echo "Notarised: $zip"
