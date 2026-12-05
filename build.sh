#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
set -euo pipefail

root="$(cd "$(dirname "$0")" && pwd)"
output="${1:-$root/build/SKey.app}"
if [[ "$output" != *.app || -e "$output" ]]; then
    printf '%s\n' 'Choose a new output path ending in .app.' >&2
    exit 1
fi
mkdir -p "$(dirname "$output")"
scratch="$(mktemp -d "$(dirname "$output")/.skey-build.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
app="$scratch/SKey.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp "$root/Info.plist" "$app/Contents/Info.plist"
cp "$root/resources/SussyDev.png" "$app/Contents/Resources/"
cp "$root/LICENSE" "$app/Contents/Resources/"
iconset="$scratch/SKey.iconset"
mkdir "$iconset"
for base in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
        size=$((base * scale))
        sips -z "$size" "$size" "$root/resources/SussyDev.png"             --out "$iconset/icon_${base}x${base}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/SKey.icns"
for arch in arm64 x86_64; do
    xcrun swiftc -O -swift-version 5 -target "$arch-apple-macosx12.0"         "$root"/src/*.swift -o "$scratch/SKey-$arch"
done
lipo -create "$scratch/SKey-arm64" "$scratch/SKey-x86_64" -output "$app/Contents/MacOS/SKey"
# A stable certificate keeps the Accessibility permission across rebuilds (scripts/setup-signing.sh).
identity="${SKEY_SIGN_IDENTITY:-SKey Local Signing}"
signer="-"
hash="$( (security find-certificate -c "$identity" -Z 2>/dev/null || true) | awk '/SHA-1 hash:/ { print $3; exit }')"
if [[ -n "$hash" ]] && codesign --force --sign "$hash" "$app" 2>/dev/null &&
   codesign --verify --strict "$app" 2>/dev/null; then
    signer="$identity"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
printf 'Signed with: %s\n' "$([[ "$signer" == "-" ]] && echo 'ad-hoc (Accessibility must be granted again after each build)' || echo "$signer")" >&2
mv "$app" "$output"
printf '%s\n' "$output"
