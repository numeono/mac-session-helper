#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p build
stage=$(mktemp -d build/icon.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/AppIcon.iconset"
swiftc Shared/SessionMark.swift scripts/Icon.swift -o "$stage/render"
"$stage/render" "$stage/AppIcon.iconset"
iconutil -c icns "$stage/AppIcon.iconset" -o "$stage/AppIcon.icns"
cp "$stage/AppIcon.iconset/icon_512x512@2x.png" assets/AppIcon.png
cp "$stage/AppIcon.icns" assets/AppIcon.icns
