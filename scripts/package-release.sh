#!/bin/bash
# Produce a signed archive + feed locally. This never publishes or installs.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
if [[ -z "${SIGNING_IDENTITY:-}" || "$SIGNING_IDENTITY" == '-' ]]; then
    echo 'Choose a stable Apple signing identity before packaging.' >&2
    exit 2
fi
: "${UPDATE_REPOSITORY:?Set the GitHub owner and repository before packaging}"
account=mac-session-helper-updates
tools="$(scripts/prepare-sparkle.sh)/bin"
UPDATE_PUBLIC_KEY=$("$tools/generate_keys" --account "$account" -p)
export UPDATE_PUBLIC_KEY
zsh build.sh release
app='build/release/Mac Session Helper.app'
python3 scripts/verify-bundle.py "$app" release
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
dest="build/packages/$version-$(uname -m)"
[[ ! -e "$dest" ]] || { echo 'A local package already exists for this version and architecture.' >&2; exit 1; }
mkdir -p build/packages
work=$(mktemp -d build/packages/temporary.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
archive="Mac-Session-Helper-$version-$(uname -m).zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$work/$archive"
"$tools/generate_appcast" --account "$account" --maximum-deltas 0 \
    --download-url-prefix "https://github.com/$UPDATE_REPOSITORY/releases/download/v$version/" "$work"
"$tools/sign_update" --account "$account" --verify "$work/appcast.xml"
python3 scripts/verify-feed.py "$work/appcast.xml" "$work/$archive" "$app/Contents/Info.plist" "$UPDATE_REPOSITORY"
mv "$work" "$dest"
echo "Local release files only: $PWD/$dest"
