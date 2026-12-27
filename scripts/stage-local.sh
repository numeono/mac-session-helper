#!/bin/bash
# Build and verify a local archive without registering, launching or installing it.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
export SIGNING_IDENTITY=-
zsh build.sh local
app='build/local/Mac Session Helper.app'
python3 scripts/verify-bundle.py "$app" local
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
folder="build/staged"
mkdir -p "$folder"
work=$(mktemp -d build/stage.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
archive="Mac-Session-Helper-$version-local-$(uname -m).zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$work/$archive"
ditto -x -k "$work/$archive" "$work/unpacked"
python3 scripts/verify-bundle.py "$work/unpacked/Mac Session Helper.app" local
mv "$work/$archive" "$folder/$archive"
(cd "$folder" && shasum -a 256 "$archive" > "$archive.sha256" && shasum -a 256 -c "$archive.sha256")
# Leave a ZIP only. Finder should never resolve a test copy instead of the
# installed helper or register another AutoFill app from the build folder.
mv "$app" "$work/source.app"
echo "$PWD/$folder/$archive"
