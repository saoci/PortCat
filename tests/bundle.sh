#!/bin/bash
# Validate a native app without starting an AppKit session.
set -euo pipefail
cd "$(dirname "$0")/.."
contents="${1:?expected a PortCat.app path}/Contents"
host="$contents/Info.plist"
extension="$contents/PlugIns/PortCatWidget.appex"
widget="$extension/Contents/Info.plist"
stage=$(mktemp -d "${TMPDIR:-/tmp}/portcat-bundle.XXXXXX")
trap 'rm -rf "$stage"' EXIT

field() { plutil -extract "$2" raw "$1"; }
expect() {
    if [[ "$1" != "$2" ]]; then
        printf 'Expected %s, got %s\n' "$2" "$1" >&2
        exit 1
    fi
}
check_png() {
    local dimensions
    dimensions=$(sips -g format -g pixelWidth -g pixelHeight "$1" |
        awk '/format:/{f=$2} /pixelWidth:/{w=$2} /pixelHeight:/{h=$2} END {print f, w, h}')
    expect "$dimensions" "png $2 $2"
}

version=$(cargo metadata --no-deps --locked --offline --format-version=1 |
    plutil -extract packages.0.version raw -)
expect "$(field "$host" CFBundleIdentifier)" dev.portcat.macos
expect "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes raw -expect array "$host")" 1
expect "$(field "$host" CFBundleURLTypes.0.CFBundleURLSchemes.0)" portcat
expect "$(field "$host" CFBundleShortVersionString)" "$version"
binary="$contents/MacOS/$(field "$host" CFBundleExecutable)"
expect "$("$binary" --version)" "PortCat $version"
cmp LICENSE "$contents/Resources/LICENSE.txt"

icon="$contents/Resources/$(field "$host" CFBundleIconFile)"
iconutil --convert iconset "$icon" --output "$stage/check.iconset"
for points in 16 32 128 256 512; do
    base="$stage/check.iconset/icon_${points}x${points}"
    check_png "$base.png" "$points"
    check_png "$base@2x.png" "$((points * 2))"
done

codesign --verify --deep --strict "$1"
codesign --verify --strict "$extension"
expect "$(field "$widget" CFBundleIdentifier)" dev.portcat.macos.widget
expect "$(field "$widget" NSExtension.NSExtensionPointIdentifier)" com.apple.widgetkit-extension
for key in CFBundleShortVersionString CFBundleVersion LSMinimumSystemVersion; do
    value=$(field "$host" "$key")
    expect "$(field "$widget" "$key")" "$value"
done
# Check the entire signed entitlement set, including the absence of extra rights.
codesign -d --entitlements - --xml "$extension" 2>/dev/null |
    plutil -convert xml1 -o "$stage/actual.plist" -
plutil -convert xml1 -o "$stage/expected.plist" - <<'JSON'
{
  "com.apple.security.app-sandbox": true,
  "com.apple.security.temporary-exception.shared-preference.read-only": [
    "dev.portcat.macos.widget-feed"
  ]
}
JSON
diff -u "$stage/expected.plist" "$stage/actual.plist"

widget_binary="$extension/Contents/MacOS/$(field "$widget" CFBundleExecutable)"
for path in "$binary" "$widget_binary"; do
    expect "$(lipo -archs "$path")" "$(uname -m)"
done
nm -gu "$widget_binary" | grep -w '_NSExtensionMain' >/dev/null
check_png "$extension/Contents/Resources/PortCatMark.png" 64
printf 'Verified PortCat %s, architecture, license, 10 icon sizes, WidgetKit and sandbox.\n' "$version"
