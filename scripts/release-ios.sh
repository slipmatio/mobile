#!/bin/bash
# Builds the iOS app and uploads it to TestFlight: scripts/release-ios.sh <version> <build number>
# Needs APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID and ASC_PRIVATE_KEY_PATH in the environment.
set -eo pipefail
cd "$(dirname "$0")/.."
OUT=.build/release-ios
rm -rf "$OUT"
mkdir -p "$OUT"

# Do not sign the archive with automatic signing. That makes a new development certificate on each CI
# machine, and Apple limits their number.
xcodebuild archive -workspace Project.xcworkspace -scheme "Slipmat App" -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath .build/Darwin/DerivedData \
  -archivePath "$OUT/Slipmat.xcarchive" -skipPackagePluginValidation -skipMacroValidation -quiet \
  SKIP_ACTION=none MARKETING_VERSION="$1" CURRENT_PROJECT_VERSION="$2" \
  CODE_SIGNING_ALLOWED=NO

# The export signs the app again, with the entitlements that it finds in this signature.
codesign --sign - --entitlements Darwin/Entitlements.plist \
  "$OUT/Slipmat.xcarchive/Products/Applications/Slipmat.app"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>upload</string>
    <key>teamID</key>
    <string>$APPLE_TEAM_ID</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$OUT/Slipmat.xcarchive" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates \
  -authenticationKeyPath "$ASC_PRIVATE_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
