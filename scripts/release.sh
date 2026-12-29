#!/bin/bash
# Prepare local downloads on macOS or combine the two macOS builds on Linux.
# This script never uses Git, makes network requests or publishes files.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf '%s\n' "$*" >&2; exit 1; }

# Both platforms have awk. Native builds also check Cargo metadata against
# the host, widget and command-line versions in tests/bundle.sh.
version=$(awk -F '"' '
    /^\[/ { package = ($0 == "[package]") }
    package && /^[[:space:]]*version[[:space:]]*=/ { print $2; exit }
' Cargo.toml)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Invalid package version"
tag="v$version"

check_tag() {
    [[ "$1" == "$tag" ]] || fail "Expected tag $tag, got $1"
    for plist in resources/Info.plist widget/Info.plist; do
        [[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$version" ]] ||
            fail "Version mismatch in $plist"
    done
    local notes="docs/releases/$tag.md"
    if [[ ! -f "$notes" ]] || ! grep -q '[^[:space:]]' "$notes"; then
        fail "Missing or empty release notes in $notes"
    fi
    echo "Release notes: $notes"
}

case "${1-}" in
    --check-tag)
        [[ $# == 2 ]] || fail "Expected a tag"
        check_tag "$2"
        exit 0
        ;;
    --from-artifacts)
        [[ $# == 2 && -d "$2" ]] || fail "Expected an artifact directory"
        source_dir=$2
        architectures=(arm64 x86_64)
        ;;
    "")
        [[ $# == 0 ]] || fail "Unexpected argument"
        source_dir=dist
        architectures=("$(uname -m)")
        check_tag "$tag"
        [[ "$(plutil -extract CFBundleShortVersionString raw dist/PortCat.app/Contents/Info.plist)" == "$version" ]] ||
            fail "Packaged app version mismatch"
        ;;
    *) fail "Usage: $0 [--check-tag TAG | --from-artifacts DIRECTORY]" ;;
esac

output="$PWD/dist/github"
mkdir -p "$output"
stage=$(mktemp -d "$output/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/files"
# Ubuntu and recent macOS include sha256sum. Older Macs provide shasum.
if command -v sha256sum >/dev/null; then
    hash=(sha256sum)
else
    hash=(shasum -a 256)
fi

add_archive() {
    local src="PortCat-$1" name="PortCat-$version-$1" digest
    [[ -f "$source_dir/$src" && -s "$source_dir/$src" && -f "$source_dir/$src.sha256" ]] ||
        fail "Missing or empty archive or checksum for $src"
    cp "$source_dir/$src" "$stage/files/$name"
    digest=$("${hash[@]}" < "$stage/files/$name")
    digest=${digest%% *}
    [[ "$(<"$source_dir/$src.sha256")" == "$digest  $src" ]] ||
        fail "Checksum mismatch for $src"
    printf '%s  %s\n' "$digest" "$name" >> "$stage/files/SHA256SUMS.txt"
}

for arch in "${architectures[@]}"; do
    add_archive "$arch.dmg"
    add_archive "$arch.zip"
done
add_archive source.zip
(cd "$stage/files" && "${hash[@]}" -c SHA256SUMS.txt)

if [[ $# == 0 ]]; then
    xcrun swiftc -parse-as-library -warnings-as-errors scripts/SocialPreview.swift -o "$stage/preview"
    "$stage/preview" "$stage/social-preview.png"
    mv "$stage/social-preview.png" "$output/"
    echo "Repository social preview: $output/social-preview.png"
fi
mkdir -p "$output/$tag"
mv "$stage/files/"* "$output/$tag/"
echo "Prepared downloads in $output/$tag"
