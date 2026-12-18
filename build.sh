#!/bin/bash
# Builds SafeLink Cleaner (a small app that contains the Mail extension).
#   ./build.sh            build into ./build
#   ./build.sh install    build, copy to /Applications and open it
# Needs Xcode or the Command Line Tools (xcode-select --install).
# Optional: SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)" ./build.sh install
set -euo pipefail
cd "$(dirname "$0")"

SIGN_IDENTITY="${SIGN_IDENTITY:--}"          # "-" = ad-hoc signature, valid on this Mac only
ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos12.0"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
APP="build/SafeLink Cleaner.app"
APPEX="$APP/Contents/PlugIns/SafeLinkCleanerExtension.appex"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APPEX/Contents/MacOS"

echo "== Testing the link rewriting"
xcrun swiftc -O -sdk "$SDK" -target "$TARGET" Shared/SafeLinkRewriter.swift Tests/main.swift -o build/selftest
./build/selftest

echo "== Building the app"
xcrun swiftc -O -parse-as-library -sdk "$SDK" -target "$TARGET" \
    App/SafeLinkCleanerApp.swift -o "$APP/Contents/MacOS/SafeLinkCleaner"
cp App/Info.plist "$APP/Contents/Info.plist"

echo "== Building the Mail extension"
xcrun swiftc -O -parse-as-library -application-extension \
    -module-name SafeLinkCleanerExtension -sdk "$SDK" -target "$TARGET" \
    -Xlinker -e -Xlinker _NSExtensionMain \
    Shared/SafeLinkRewriter.swift Extension/MailExtension.swift \
    -o "$APPEX/Contents/MacOS/SafeLinkCleanerExtension"
cp Extension/Info.plist "$APPEX/Contents/Info.plist"

echo "== Signing ($SIGN_IDENTITY)"
codesign --force --sign "$SIGN_IDENTITY" --entitlements sandbox.entitlements "$APPEX"
codesign --force --sign "$SIGN_IDENTITY" --entitlements sandbox.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "Built: $APP"

if [ "${1:-}" = "install" ]; then
    DEST="/Applications/SafeLink Cleaner.app"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    pluginkit -a "$DEST/Contents/PlugIns/SafeLinkCleanerExtension.appex" || true
    open "$DEST"
    echo "Installed. Now quit and reopen Mail, then tick SafeLink Cleaner in Mail > Settings > Extensions."
fi
