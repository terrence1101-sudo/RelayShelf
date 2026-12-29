#!/bin/bash
# Run in a Mac login session. Only the embedded synthetic workspace is rendered.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build Docs Resources
binary="${1:-}"
if [[ -z "$binary" ]]; then
    swift build --product RelayShelf
    binary="$(swift build --show-bin-path)/RelayShelf"
fi
work="$(mktemp -d "$PWD/.build/Artwork.XXXXXX")"
iconset="$work/RelayShelf.iconset"
mkdir "$iconset"
"$binary" --artifacts "$work"
for size in 16 32 128 256 512; do
    /usr/bin/sips -z "$size" "$size" "$work/Icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    /usr/bin/sips -z "$double" "$double" "$work/Icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil --convert icns "$iconset" --output "$work/RelayShelf.icns"
cp "$work/RelayShelf.icns" Resources/
for shot in preview changes github; do
    /usr/bin/sips -Z 1600 "$work/$shot.png" --out "Docs/$shot.png" >/dev/null
done
echo "Inspect Docs/preview.png, Docs/changes.png and Docs/github.png before committing."
