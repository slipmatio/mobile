#!/bin/bash
# Builds the debug app, installs it in the running emulator and starts it.
set -eo pipefail
cd "$(dirname "$0")/.."
gradle -p Android --quiet assembleDebug
adb install -r .build/Android/app/outputs/apk/debug/app-debug.apk
adb shell am force-stop io.slipmat.mobile
adb shell am start -W -n io.slipmat.mobile/slipmat.module.MainActivity
