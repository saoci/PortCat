#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p target dist
stage=$(mktemp -d "$PWD/target/source.XXXXXX")
trap 'rm -rf "$stage"' EXIT
dest="$stage/PortCat"
# Use an explicit list even before the first commit and in extracted source
# trees. Do not sweep local signing files, test data or notes into a release.
for file in \
    .cargo/config.toml .clang-format .gitattributes .gitignore \
    .github/ISSUE_TEMPLATE/bug_report.yml .github/ISSUE_TEMPLATE/feature_request.yml \
    .github/pull_request_template.md .github/workflows/ci.yml \
    Cargo.toml Cargo.lock build.rs Makefile LICENSE README.md README.zh-CN.md \
    CONTRIBUTING.md docs/performance.md docs/releases/v[0-9]*.md \
    docs/images/portcat.png docs/images/light.png docs/images/dark.png \
    docs/images/zh-light.png docs/images/zh-dark.png \
    docs/images/en-light-medium.png docs/images/en-dark-medium.png \
    docs/images/zh-light-medium.png docs/images/zh-dark-medium.png \
    src/bridge.rs src/classify.rs src/cli.rs src/darwin.rs src/lib.rs src/main.rs src/runtime.rs \
    native/App.m native/Face.m native/Icons.m native/Popover.m native/PortCat.h \
    native/Reload.swift native/Views.h native/Views.m native/Widget.m native/proc.c \
    resources/Info.plist widget/Feed.swift widget/Info.plist widget/PortCatWidget.swift \
    widget/Widget.entitlements widget/WidgetContent.swift \
    scripts/Icon.m scripts/bundle.sh scripts/CompactIcon.swift scripts/dmg.sh \
    scripts/source.sh scripts/release.sh scripts/SocialPreview.swift \
    tests/Render.m tests/WidgetFeedCheck.swift tests/WidgetViews.swift tests/archives.sh \
    tests/bundle.sh tests/Desktop.swift tests/live.rs tests/memory.c tests/release.sh tests/ui/fixture.rs \
    tests/support/loopback.rs tests/support/mod.rs \
    tests/widget-views.sh
do
    case "$file" in
        docs/releases/*)
            # Skip draft notes and the unexpanded glob in a development tree.
            printf '%s\n' "$file" | grep -Eq '^docs/releases/v[0-9]+\.[0-9]+\.[0-9]+\.md$' || continue
            ;;
    esac
    if [ ! -f "$file" ] || [ -L "$file" ]; then
        echo "Missing or linked source file: $file" >&2
        exit 1
    fi
    mkdir -p "$dest/$(dirname "$file")"
    cp "$file" "$dest/$file"
done
ditto -c -k --norsrc --keepParent "$dest" "$stage/PortCat-source.zip"
mv "$stage/PortCat-source.zip" dist/
(cd dist && shasum -a 256 PortCat-source.zip > PortCat-source.zip.sha256)
