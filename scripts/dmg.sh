#!/bin/sh
# LZMA also compresses repeated high-resolution icon and signature data.
set -eu
cd "$(dirname "$0")/.."
stage=$(mktemp -d "$PWD/target/image.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/root"
ditto dist/PortCat.app "$stage/root/PortCat.app"
ln -s /Applications "$stage/root/Applications"
image="PortCat-$(uname -m).dmg"
hdiutil create -quiet -volname PortCat -fs HFS+ -srcfolder "$stage/root" \
    -format ULMO "$stage/$image"
hdiutil verify -quiet "$stage/$image"
mv "$stage/$image" "dist/$image"
(cd dist && shasum -a 256 "$image" > "$image.sha256")
stat -f '%z %N' "dist/$image"
