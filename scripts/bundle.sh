#!/bin/sh
# Build a native, ad-hoc signed application for this Mac.
set -eu
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=13.0
export CARGO_TARGET_DIR="$PWD/target"
cargo build --release --locked --offline
stage=$(mktemp -d "$CARGO_TARGET_DIR/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/PortCat.app"
extension="$app/Contents/PlugIns/PortCatWidget.appex"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/PortCat.iconset" dist
mkdir -p "$extension/Contents/MacOS" "$extension/Contents/Resources"
cp resources/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cp "$CARGO_TARGET_DIR/release/portcat" "$app/Contents/MacOS/PortCat"
cp widget/Info.plist "$extension/Contents/"
# ExtensionFoundation must initialize the extension context before Swift's main.
xcrun swiftc -target "$(uname -m)-apple-macosx$MACOSX_DEPLOYMENT_TARGET" \
    -application-extension -parse-as-library -warnings-as-errors -Osize -whole-module-optimization \
    -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -u -Xlinker _main \
    -Xlinker -dead_strip -Xlinker -x widget/*.swift -o "$extension/Contents/MacOS/PortCatWidget"
xcrun clang -Oz -fobjc-arc -Inative -framework AppKit -framework CoreGraphics \
    scripts/Icon.m native/Face.m -o "$stage/icon"
"$stage/icon" "$stage/PortCat.iconset" "$extension/Contents/Resources/PortCatMark.png"
iconutil --convert icns "$stage/PortCat.iconset" --output "$stage/original.icns"
icon="$app/Contents/Resources/PortCatIcon.icns"
xcrun swift -warnings-as-errors scripts/CompactIcon.swift "$stage/original.icns" "$icon"
# Ensure macOS decodes all sizes exactly as it did before recompression.
iconutil --convert iconset "$stage/original.icns" --output "$stage/original.iconset"
iconutil --convert iconset "$icon" --output "$stage/check.iconset"
diff -rq "$stage/original.iconset" "$stage/check.iconset"
cp "$stage/check.iconset/icon_128x128@2x.png" "$CARGO_TARGET_DIR/portcat.png"
plutil -lint "$app/Contents/Info.plist" "$extension/Contents/Info.plist" widget/Widget.entitlements
codesign --force --sign - --timestamp=none --entitlements widget/Widget.entitlements "$extension"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
archive="PortCat-$(uname -m).zip"
ditto -c -k --norsrc --keepParent "$app" "$stage/$archive"
if [ ! -d dist/PortCat.app ]; then
    mv "$app" dist/
elif ! diff -rq "$app" dist/PortCat.app >/dev/null; then
    # Preserve the host path for Launch Services and already placed widgets.
    # Leave an identical installed build untouched on repeated test runs.
    xcrun swift -e '
        import Foundation
        let installed = URL(fileURLWithPath: "dist/PortCat.app")
        let updated = URL(fileURLWithPath: CommandLine.arguments[1])
        _ = try FileManager.default.replaceItemAt(installed, withItemAt: updated,
                                                options: .usingNewMetadataOnly)
    ' "$app"
fi
codesign --verify --deep --strict dist/PortCat.app
mv "$stage/$archive" "dist/$archive"
ln -sf PortCat.app/Contents/MacOS/PortCat dist/portcat
(cd dist && shasum -a 256 "$archive" > "$archive.sha256")
printf 'Packaged file sizes (bytes)\n'
find dist/PortCat.app -type f -exec stat -f '%z %N' {} \;
stat -f '%z %N' "dist/$archive"
