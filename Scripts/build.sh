#!/bin/bash
# Build without third-party dependencies or a signing account.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/cache dist
work="$(mktemp -d "$PWD/.build/Package.XXXXXX")"
app="$work/RelayShelf.app"
bin="$app/Contents/MacOS/RelayShelf"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
/usr/bin/plutil -lint Resources/Info.plist
version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
minimum="$(/usr/bin/plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/RelayShelf.icns LICENSE "$app/Contents/Resources/"
sdk="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"
for arch in arm64 x86_64; do
    echo "Building $arch"
    dest="$work/$arch"
    mkdir "$dest"
    flags=(-parse-as-library -swift-version 6 -O -whole-module-optimization -sdk "$sdk"
           -target "$arch-apple-macosx$minimum" -module-cache-path "$PWD/.build/cache"
           -file-prefix-map "$PWD=." -debug-prefix-map "$PWD=.")
    /usr/bin/xcrun swiftc "${flags[@]}" -module-name RelayCore -emit-module \
        -emit-module-path "$dest/RelayCore.swiftmodule" -emit-object -o "$dest/RelayCore.o" \
        Sources/RelayCore/*.swift
    /usr/bin/xcrun swiftc "${flags[@]}" -module-name RelayShelf -I "$dest" \
        -framework SwiftUI -framework AppKit -framework UserNotifications Sources/RelayShelf/*.swift "$dest/RelayCore.o" \
        -o "$dest/RelayShelf"
done
/usr/bin/lipo -create "$work/arm64/RelayShelf" "$work/x86_64/RelayShelf" -output "$bin"
/usr/bin/lipo "$bin" -verify_arch arm64
/usr/bin/lipo "$bin" -verify_arch x86_64
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict --deep "$app"
name="RelayShelf-$version-macOS-universal.zip"
(cd "$work" && /usr/bin/ditto -c -k --norsrc --noextattr --keepParent RelayShelf.app "$name")
/usr/bin/unzip -tq "$work/$name"
mv "$work/$name" dist/
(cd dist && /usr/bin/shasum -a 256 "$name" > SHA256SUMS.txt && /usr/bin/shasum -a 256 -c SHA256SUMS.txt)
echo "Archive: dist/$name"
echo "Local build: $app"
