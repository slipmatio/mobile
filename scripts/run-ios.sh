#!/bin/bash
# Builds the debug app, installs it in the booted simulator and starts it.
set -eo pipefail
cd "$(dirname "$0")/.."
xcodebuild -workspace Project.xcworkspace -scheme "Slipmat App" -configuration Debug \
  -destination "generic/platform=iOS Simulator" -derivedDataPath .build/Darwin/DerivedData -quiet \
  build SKIP_ACTION=none
xcrun simctl install booted .build/Darwin/DerivedData/Build/Products/Debug-iphonesimulator/Slipmat.app
xcrun simctl launch --terminate-running-process booted io.slipmat.mobile.dev
