#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
umask 077
mode="${1:-local}"
[[ "$mode" == local || "$mode" == release ]] || { print -u2 'Usage: zsh build.sh [local|release]'; exit 2; }
mkdir -p build
stage=$(mktemp -d "$PWD/build/bundle.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
name='Mac Session Helper.app'
app="$stage/$name"
child="$app/Contents/Helpers/Sensitive Fields AutoFill.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$child/Contents/MacOS" "$child/Contents/Resources"
cp assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp assets/AppIcon.icns "$child/Contents/Resources/AppIcon.icns"
cp Sources/Info.plist "$app/Contents/Info.plist"
cp AutoFill/Info.plist "$child/Contents/Info.plist"
compiler=(swiftc -suppress-warnings -O -target "$(uname -m)-apple-macosx14.0")
identity="${SIGNING_IDENTITY:--}"
sign=(codesign --force --options runtime --sign "$identity")
extra=()
if [[ "$mode" == release ]]; then
    [[ -n "$identity" && "$identity" != '-' ]] || { print -u2 'A stable Apple signing identity is required for releases.'; exit 2; }
    : "${UPDATE_REPOSITORY:?Choose the GitHub owner/repository for the future release feed}"
    : "${UPDATE_PUBLIC_KEY:?Supply the public key for this app’s signed update feed}"
    python3 scripts/configure-updates.py "$app/Contents/Info.plist" "$UPDATE_REPOSITORY" "$UPDATE_PUBLIC_KEY"
    dep=$(scripts/prepare-sparkle.sh)
    sign+=(--timestamp)
    extra=(-D SIGNED_UPDATES -F "$dep" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
    fw="$app/Contents/Frameworks/Sparkle.framework"
    ditto "$dep/Sparkle.framework" "$fw"
    # Sign inside out with the host team so hardened library validation stays on.
    version="$fw/Versions/B"
    for nested in "$version"/XPCServices/*.xpc "$version/Updater.app" "$version/Autoupdate" "$fw"; do
        "${sign[@]}" --preserve-metadata=entitlements "$nested"
    done
else
    sign+=(--timestamp=none)
fi
"${compiler[@]}" -D MAC_AUTOFILL Shared/*.swift AutoFill/*.swift -o "$child/Contents/MacOS/MacAutoFill"
"${sign[@]}" "$child"
"${compiler[@]}" "${extra[@]}" Shared/*.swift Sources/*.swift -o "$app/Contents/MacOS/MacSessionHelper" -framework IOKit
"${sign[@]}" "$app"
codesign --verify --strict --deep "$app"
if [[ "$mode" == release ]]; then
    codesign --verify --strict -R='anchor apple generic and identifier "local.mads.MacSessionHelper"' "$app"
    codesign --verify --strict -R='anchor apple generic and identifier "com.madsfeiring.sensitivefields.mac-autofill"' "$child"
fi
destination="$PWD/build/$mode/$name"
mkdir -p "${destination:h}"
[[ ! -e "$destination" ]] || mv "$destination" "$stage/previous.app"
mv "$app" "$destination"
print -r -- "$destination"
