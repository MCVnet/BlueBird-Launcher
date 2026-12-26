#!/bin/bash
set -euo pipefail

fetch_releases() {
    local url="$1"
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        curl --fail --silent --show-error --retry 2 \
            --header "Authorization: Bearer $GITHUB_TOKEN" "$url"
    else
        curl --fail --silent --show-error --retry 2 "$url"
    fi
}

for app in Launcher Folder Sync Warble; do
    page=1
    total=0
    while true; do
        releases="$(fetch_releases \
            "https://api.github.com/repos/MCVnet/BlueBird-$app/releases?per_page=100&page=$page")"
        count="$(jq -er 'length' <<< "$releases")"
        stable="$(jq -er '[.[] | select(.draft == false and .prerelease == false)] | length' <<< "$releases")"
        total=$((total + stable))
        missing="$(jq -r '.[] | select(.draft == false and .prerelease == false)
            | select(any(.assets[]; .state == "uploaded" and (.name | endswith(".dmg"))
                and ((.digest // "") | test("^sha256:[0-9a-f]{64}$"))) | not)
            | .tag_name' <<< "$releases")"
        if [[ -n "$missing" ]]; then
            printf 'BlueBird %s: DMG oder SHA-256 fehlt bei %s\n' "$app" "$missing" >&2
            exit 1
        fi
        [[ "$count" == 100 ]] || break
        page=$((page + 1))
    done
    if [[ "$total" == 0 ]]; then
        printf 'BlueBird %s: Keine öffentliche stabile Version gefunden.\n' "$app" >&2
        exit 1
    fi
    printf 'BlueBird %s: %s archivierte Versionen mit DMG und SHA-256\n' "$app" "$total"
done
