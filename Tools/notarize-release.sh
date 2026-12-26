#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s [--plan] APP RELEASE_NAME VERSION BUILD OUTPUT_DIR\n' "$0" >&2
    printf 'Distribution requires BLUEBIRD_SIGN_IDENTITY and BLUEBIRD_NOTARY_PROFILE.\n' >&2
    exit 2
}

plan=false
if [[ "${1:-}" == --plan ]]; then
    plan=true
    shift
fi
[[ $# == 5 ]] || usage

source_app="$1"
release_name="$2"
version="$3"
build="$4"
output="$5"
[[ "$source_app" == *.app && -d "$source_app" ]] || usage
[[ "$release_name" =~ ^BlueBird-[A-Za-z]+$ ]] || usage
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ && "$build" =~ ^[0-9]+$ ]] || usage

read_plist() { /usr/libexec/PlistBuddy -c "Print $1" "$2/Contents/Info.plist"; }
bundle_id="$(read_plist CFBundleIdentifier "$source_app")"
case "$release_name:$bundle_id" in
    BlueBird-Launcher:net.mcvnet.bluebird.launcher|BlueBird-Folder:local.bluebird.folder|\
    BlueBird-Sync:net.mcvnet.bluebird.sync|BlueBird-Warble:de.mcvnet.BlueBirdWarble|BlueBird-Lastcall:net.mcvnet.bluebird.lastcall) ;;
    *) printf 'Unexpected bundle identifier for %s: %s\n' "$release_name" "$bundle_id" >&2; exit 1 ;;
esac
executable="$(read_plist CFBundleExecutable "$source_app")"
[[ "$executable" =~ ^[A-Za-z0-9._-]+$ && -x "$source_app/Contents/MacOS/$executable" ]] || usage
slices="$(xcrun lipo -archs "$source_app/Contents/MacOS/$executable")"
case "$slices" in
    arm64|x86_64) architecture="$slices" ;;
    'arm64 x86_64'|'x86_64 arm64') architecture=universal ;;
    *) printf 'Unsupported architectures: %s\n' "$slices" >&2; exit 1 ;;
esac
filename="$release_name-$version-macos-$architecture.dmg"

# These bundles ship their helpers as flat executables, without embedded bundles.
nested_bundle="$(find "$source_app/Contents" -type d \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' -o -name '*.bundle' \) -print -quit)"
if [[ -n "$nested_bundle" ]]; then
    printf 'Embedded code bundle needs individual signing: %s\n' "$nested_bundle" >&2
    exit 1
fi

if $plan; then
    codesign --verify --deep --strict "$source_app"
    printf '%s (%s %s → %s %s) → %s/%s\n' "$bundle_id" \
        "$(read_plist CFBundleShortVersionString "$source_app")" "$(read_plist CFBundleVersion "$source_app")" \
        "$version" "$build" "$output" "$filename"
    exit 0
fi

identity="${BLUEBIRD_SIGN_IDENTITY:?Set BLUEBIRD_SIGN_IDENTITY to a Developer ID Application identity in Keychain}"
profile="${BLUEBIRD_NOTARY_PROFILE:?Set BLUEBIRD_NOTARY_PROFILE to an existing notarytool Keychain profile}"
identities="$(security find-identity -v -p codesigning)"
if [[ -z "$identity" || "$identity" == '-' ]] ||
    ! printf '%s\n' "$identities" | grep -F "$identity" | grep -q 'Developer ID Application:'; then
    printf 'No valid Developer ID Application identity found for the selected signing identity.\n' >&2
    exit 1
fi
xcrun --find notarytool >/dev/null
xcrun --find stapler >/dev/null
mkdir -p "$output"
output="$(cd "$output" && pwd -P)"
if [[ -e "$output/$filename" || -e "$output/$filename.sha256" ]]; then
    printf 'Release output already exists: %s\n' "$output/$filename" >&2
    exit 1
fi

stage="$(mktemp -d "$output/.bluebird-notary.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/volume"
app="$stage/volume/$(basename "$source_app")"
ditto "$source_app" "$app"
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $version" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleVersion $build" "$app/Contents/Info.plist"

while IFS= read -r -d '' item; do
    if [[ "$item" != "$app/Contents/MacOS/$executable" && "$(file -b "$item")" == Mach-O* ]]; then
        codesign --force --options runtime --timestamp --preserve-metadata=entitlements --sign "$identity" "$item"
    fi
done < <(find "$app/Contents" -type f -print0)
codesign --force --options runtime --timestamp --preserve-metadata=entitlements --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
# A local preflight is diagnostic; Apple's submitted-artifact verdict and
# the stapled bundle's distribution assessment are the release gates.
if ! /usr/bin/syspolicy_check notary-submission "$app"; then
    printf 'Local preflight reported a warning. Checking the signed bundle with Apple Notary Service.\n' >&2
fi

# Staple the app itself so the updater can assess the extracted bundle.
ditto -c -k --keepParent "$app" "$stage/app.zip"
xcrun notarytool submit "$stage/app.zip" --keychain-profile "$profile" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
/usr/bin/syspolicy_check distribution "$app"

ln -s /Applications "$stage/volume/Applications"
hdiutil create -quiet -format UDZO -volname "$(basename "$source_app" .app)" -srcfolder "$stage/volume" "$stage/$filename"
codesign --timestamp --sign "$identity" "$stage/$filename"
xcrun notarytool submit "$stage/$filename" --keychain-profile "$profile" --wait
xcrun stapler staple "$stage/$filename"
xcrun stapler validate "$stage/$filename"
hdiutil verify "$stage/$filename"
(cd "$stage" && shasum -a 256 "$filename" > "$filename.sha256")
mv -n "$stage/$filename" "$stage/$filename.sha256" "$output/"
printf '%s\n' "$output/$filename"
