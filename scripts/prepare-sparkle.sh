#!/bin/bash
# Check the pinned digest on both network downloads and cached archives.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
version=2.10.1
expected=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
dest="$PWD/.dependencies/Sparkle-$version"
mkdir -p .dependencies
work=$(mktemp -d "$PWD/.dependencies/unpack.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
archive="$dest.tar.xz"
if [[ ! -f "$archive" ]]; then
    curl --proto '=https' --proto-redir '=https' --fail --location --silent --show-error \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" \
        -o "$work/archive"
    printf '%s  %s\n' "$expected" "$work/archive" | shasum -a 256 --check --status
    mv "$work/archive" "$archive"
fi
printf '%s  %s\n' "$expected" "$archive" | shasum -a 256 --check --status
mkdir "$work/framework"
tar -xf "$archive" -C "$work/framework"
codesign --verify --deep --strict "$work/framework/Sparkle.framework"
if [[ -e "$dest" ]]; then mv "$dest" "$work/old"; fi
mv "$work/framework" "$dest"
echo "$dest"
