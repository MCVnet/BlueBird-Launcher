#!/bin/bash
set -euo pipefail

name="$1"
version="$2"
arch="$3"
pending="$(cd "$(dirname "$0")" && pwd -P)"
output="$(dirname "$pending")"
app="$pending/BlueBird $name.app"
basename="BlueBird-$name-$version-macos-$arch.dmg"
image="$pending/$basename"
identity=BE525E00957DADD9C99EE2CA083E0F8F31BE797A
requirement='=anchor apple generic and certificate leaf[subject.OU] = AK9K7H6TS4 and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'

if [[ -f "$output/$basename" && -f "$output/$basename.sha256" ]]; then
    (cd "$output" && shasum -c "$basename.sha256")
    exit
fi
work="$pending/$name-packaging"
mkdir "$work"
mount=''
trap 'if [[ -n "$mount" ]]; then hdiutil detach -quiet "$mount" || exit; fi; rm -rf -- "$work"' EXIT

wait_for_approval() {
    local submission="$1" log="$2" id
    id="$(jq -er .id "$submission")"
    xcrun notarytool wait "$id" --keychain-profile BLUEBIRD --timeout 20m --output-format json
    xcrun notarytool log "$id" --keychain-profile BLUEBIRD "$log"
    jq -c '{status,statusSummary,issues}' "$log"
    jq -e '.status == "Accepted"' "$log" >/dev/null
}

wait_for_approval "$pending/$name-submission.json" "$pending/$name-notary-log.json"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --all-architectures --deep --strict -R "$requirement" "$app"
/usr/bin/syspolicy_check distribution "$app"

if [[ ! -s "$pending/$name-dmg-submission.json" ]]; then
    mkdir "$work/volume"
    ditto "$app" "$work/volume/$(basename "$app")"
    ln -s /Applications "$work/volume/Applications"
    hdiutil create -quiet -format UDZO -volname "BlueBird $name" -srcfolder "$work/volume" "$work/$basename"
    codesign --timestamp --sign "$identity" "$work/$basename"
    mv "$work/$basename" "$image"
    xcrun notarytool submit "$image" --keychain-profile BLUEBIRD --output-format json > "$work/submission.json"
    jq -e '.id' "$work/submission.json" >/dev/null
    mv "$work/submission.json" "$pending/$name-dmg-submission.json"
fi

wait_for_approval "$pending/$name-dmg-submission.json" "$pending/$name-dmg-notary-log.json"
xcrun stapler staple "$image"
xcrun stapler validate "$image"
codesign --verify --strict -R "$requirement" "$image"
hdiutil verify "$image"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$work/mount" "$image"
mount="$work/mount"
payload="$mount/$(basename "$app")"
xcrun stapler validate "$payload"
codesign --verify --all-architectures --deep --strict -R "$requirement" "$payload"
/usr/bin/syspolicy_check distribution "$payload"
hdiutil detach -quiet "$mount"
mount=''
(cd "$pending" && shasum -a 256 "$basename") > "$work/$basename.sha256"
cp -n "$image" "$output/$basename"
cp -n "$work/$basename.sha256" "$output/$basename.sha256"
(cd "$output" && shasum -c "$basename.sha256")
