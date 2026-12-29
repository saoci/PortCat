#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mark=dist/PortCat.app/Contents/PlugIns/PortCatWidget.appex/Contents/Resources/PortCatMark.png
stage=$(mktemp -d "$PWD/target/widget-test.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/WidgetViews.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" target/widgets
cp "$mark" "$app/Resources/"
cp resources/Info.plist "$app/Info.plist"
plutil -replace CFBundleIdentifier -string dev.portcat.widget-views "$app/Info.plist"
plutil -remove CFBundleURLTypes "$app/Info.plist"
xcrun swiftc -DWIDGET_CHECK -parse-as-library -warnings-as-errors -whole-module-optimization \
    widget/*.swift tests/WidgetViews.swift -o "$app/MacOS/PortCat"
codesign -f -s - --timestamp=none "$stage/WidgetViews.app"
"$app/MacOS/PortCat"
