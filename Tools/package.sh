#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="$PWD/dist/BlueBird Launcher.app"
codesign --verify --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
slice="$(lipo -archs "$app/Contents/MacOS/BlueBirdLauncher")"
case "$slice" in
    arm64|x86_64) architecture="$slice" ;;
    'arm64 x86_64'|'x86_64 arm64') architecture=universal ;;
    *) printf 'Unexpected architectures: %s\n' "$slice" >&2; exit 1 ;;
esac
image="$PWD/dist/BlueBird-Launcher-${version}-macos-${architecture}.dmg"
staging="$(mktemp -d)"
trap 'rm -rf -- "$staging"' EXIT
ditto "$app" "$staging/BlueBird Launcher.app"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -ov -format UDZO -volname "BlueBird Launcher" -srcfolder "$staging" "$image"
hdiutil verify "$image"
cd "$(dirname "$image")"
shasum -a 256 "$(basename "$image")" > SHA256SUMS.txt
printf '%s\n' "$image"
