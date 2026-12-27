#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
umask 077
mkdir -p build
stage=$(mktemp -d build/entry.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Entry Test.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.madsfeiring.tests.sessionentry</string>
<key>CFBundleExecutable</key><string>entry-test</string>
<key>CFBundleName</key><string>Entry Test</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
swiftc -D UI_TESTS Shared/{SessionMark,HelperPanel,SecureEntry,HelperDialog}.swift AutoFill/SetupView.swift Tests/Snapshot.swift Tests/AutoFill/ProtectedEntry.swift -o "$app/Contents/MacOS/entry-test"
codesign --force --sign - --options runtime "$app"
echo "Synthetic field test. Do not type. If inactive, activate $app in Finder."
"$app/Contents/MacOS/entry-test"
