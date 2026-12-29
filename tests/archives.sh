#!/bin/sh
# Verify copies extracted from both release formats and rebuild the source ZIP.
set -eu
cd "$(dirname "$0")/.."
arch=$(uname -m)
stage=$(mktemp -d "$PWD/target/verify.XXXXXX")
mounted=0
cleanup() {
    if [ "$mounted" -eq 1 ]; then hdiutil detach -quiet "$stage/image" || return; fi
    rm -rf "$stage"
}
trap cleanup EXIT
(cd dist && shasum -a 256 -c "PortCat-$arch.dmg.sha256" "PortCat-$arch.zip.sha256" PortCat-source.zip.sha256)
check_app() {
    codesign --verify --deep --strict "$1"
    ./tests/bundle.sh "$1"
    extension=Contents/PlugIns/PortCatWidget.appex/Contents/MacOS/PortCatWidget
    cmp "$1/$extension" "dist/PortCat.app/$extension"
    cmp "$1/Contents/Resources/PortCatIcon.icns" dist/PortCat.app/Contents/Resources/PortCatIcon.icns
    exe="$1/Contents/MacOS/PortCat"
    cmp "$exe" dist/portcat
    test "$("$exe" --version)" = "$(dist/portcat --version)"
    rows=$("$exe" list --json)
    printf '{"rows":%s}\n' "$rows" | plutil -extract rows raw -expect array - >/dev/null
}
ditto -x -k "dist/PortCat-$arch.zip" "$stage/zip"
check_app "$stage/zip/PortCat.app"
PORTCAT="$stage/zip/PortCat.app/Contents/MacOS/PortCat" cargo test --locked --offline --test live
hdiutil verify -quiet "dist/PortCat-$arch.dmg"
mkdir "$stage/image"
hdiutil attach -readonly -nobrowse -noautoopen -quiet -mountpoint "$stage/image" "dist/PortCat-$arch.dmg"
mounted=1
test "$(readlink "$stage/image/Applications")" = "/Applications"
# Run only the local build, outside the mounted volume.
ditto "$stage/image/PortCat.app" "$stage/from-image/PortCat.app"
hdiutil detach -quiet "$stage/image"
mounted=0
check_app "$stage/from-image/PortCat.app"
ditto -x -k dist/PortCat-source.zip "$stage/source"
(cd "$stage/source/PortCat" && make check)
printf 'Verified ZIP, disk image, widgets, icons, source rebuild and loopback tests.\n'
