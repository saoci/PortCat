#!/bin/bash
# Exercise the same commands as the release workflow in an isolated project.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p target
stage=$(mktemp -d "$PWD/target/release-check.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage"/{scripts,resources,widget,docs/releases,incoming}
cp scripts/release.sh "$stage/scripts/"
cp resources/Info.plist "$stage/resources/"
cp widget/Info.plist "$stage/widget/"
cd "$stage"

reject() {
    local reason=$1
    shift
    if ./scripts/release.sh "$@" >error.log 2>&1; then
        echo "Unexpected release success for $*" >&2
        exit 1
    fi
    grep -Fq "$reason" error.log || { cat error.log >&2; exit 1; }
    test ! -e dist/github/v1.2.3
}

printf '[package]\nversion = "1.2.3-rc1"\n' > Cargo.toml
reject "Invalid package version" --check-tag v1.2.3-rc1
printf '[package]\nversion = "1.2.3"\n' > Cargo.toml
for tag in v1.2.4 v1.2.3-rc1 1.2.3 v../../notes ""; do
    reject "Expected tag v1.2.3" --check-tag "$tag"
done
plutil -replace CFBundleShortVersionString -string 1.2.3 resources/Info.plist
plutil -replace CFBundleShortVersionString -string 1.2.4 widget/Info.plist
reject "Version mismatch in widget/Info.plist" --check-tag v1.2.3
plutil -replace CFBundleShortVersionString -string 1.2.3 widget/Info.plist
reject "Missing or empty release notes" --check-tag v1.2.3
printf '  \n' > docs/releases/v1.2.3.md
reject "Missing or empty release notes" --check-tag v1.2.3
echo 'Test release' > docs/releases/v1.2.3.md
./scripts/release.sh --check-tag v1.2.3

pair() {
    local name="PortCat-$1"
    printf %s "$2" > "incoming/$name"
    (cd incoming && shasum -a 256 "$name" > "$name.sha256")
}
files=(arm64.dmg arm64.zip x86_64.dmg x86_64.zip source.zip)
for suffix in "${files[@]}"; do
    pair "$suffix" "$suffix"
done
touch incoming/unrelated.txt
rm incoming/PortCat-x86_64.dmg
reject "Missing or empty archive or checksum for PortCat-x86_64.dmg" --from-artifacts incoming
pair x86_64.dmg x86_64.dmg
echo changed > incoming/PortCat-arm64.zip
reject "Checksum mismatch for PortCat-arm64.zip" --from-artifacts incoming
pair arm64.zip arm64.zip
pair source.zip ""
reject "Missing or empty archive or checksum for PortCat-source.zip" --from-artifacts incoming
pair source.zip source.zip
sed -i '' 's/PortCat-source.zip/wrong.zip/' incoming/PortCat-source.zip.sha256
reject "Checksum mismatch for PortCat-source.zip" --from-artifacts incoming
pair source.zip source.zip

./scripts/release.sh --from-artifacts incoming
cd dist/github/v1.2.3
downloads=(*)
test "${#downloads[@]}" -eq 6
for suffix in "${files[@]}"; do
    name="PortCat-1.2.3-$suffix"
    printf %s "$suffix" | cmp - "$name"
    shasum -a 256 "$name" >> "$stage/expected.txt"
done
cmp "$stage/expected.txt" SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt >/dev/null
echo 'Verified release tags, notes, archive validation and manifest.'
