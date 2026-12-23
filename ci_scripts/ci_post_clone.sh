#!/bin/bash
# Xcode Cloud runs this script before each build. It sets the build number itself.
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH"

if [ -n "$CI_TAG" ]; then
  sed -i '' "s/^MARKETING_VERSION =.*/MARKETING_VERSION = ${CI_TAG#v}/" Skip.env
fi

# Xcode refuses to run the build plugin of Skip until the user trusts it in a dialog.
defaults write com.apple.dt.Xcode IDESkipPackagePluginFingerprintValidatation -bool YES
defaults write com.apple.dt.Xcode IDESkipMacroFingerprintValidation -bool YES
