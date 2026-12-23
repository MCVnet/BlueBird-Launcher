#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
configuration=release
architectures=()
for option in "$@"; do
    case "$option" in
        --debug) configuration=debug ;;
        --universal) architectures=(--arch arm64 --arch x86_64) ;;
        *) printf 'Usage: %s [--debug] [--universal]\n' "$0" >&2; exit 2 ;;
    esac
done

app="dist/BlueBird Launcher.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/clang-cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
options=(--manifest-cache local --cache-path "$PWD/.build/cache" --disable-dependency-cache)
if [[ "${BLUEBIRD_SWIFTPM_UNSANDBOXED:-}" == 1 ]]; then
    options+=(--disable-sandbox)
fi

swift build "${options[@]}" -c "$configuration" ${architectures[@]+"${architectures[@]}"}
binary="$(swift build "${options[@]}" -c "$configuration" ${architectures[@]+"${architectures[@]}"} --show-bin-path)/BlueBirdLauncher"
install -m 755 "$binary" "$app/Contents/MacOS/BlueBirdLauncher"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
install -m 644 Resources/BlueBirdLauncher.icns "$app/Contents/Resources/BlueBirdLauncherIcon.icns"
install -m 644 Resources/MenuIcon.png "$app/Contents/Resources/"
for resource in AppIcons Brand Previews; do
    ditto "Resources/$resource" "$app/Contents/Resources/$resource"
done
codesign --force --sign "${BLUEBIRD_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
printf '%s\n' "$PWD/$app"
