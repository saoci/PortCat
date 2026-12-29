.PHONY: app dmg package verify release check test-server ui-build ui widgets profile preview
export CARGO_TARGET_DIR := $(CURDIR)/target

app:
	./scripts/bundle.sh

dmg: app
	./scripts/dmg.sh

package: dmg
	./scripts/source.sh

verify: package
	./tests/archives.sh

# Prepare local files only. The maintainer chooses when to publish.
release: verify
	./scripts/release.sh

check: app
	./tests/bundle.sh dist/PortCat.app
	./tests/release.sh
	cargo fmt --all --check
	cargo clippy --locked --offline --all-targets --all-features -- -D warnings
	PORTCAT="$(CURDIR)/dist/portcat" cargo test --locked --offline

test-server:
	cargo build --locked --offline --example loopback

ui-build: test-server
	cargo build --release --locked --offline --features ui-check --target-dir target/check

ui: ui-build
	xcrun swift -warnings-as-errors tests/Desktop.swift ui

widgets: app test-server
	xcrun swiftc -application-extension -warnings-as-errors -parse-as-library \
		widget/Feed.swift tests/WidgetFeedCheck.swift -o target/widget-reader
	xcrun swift -warnings-as-errors tests/Desktop.swift widgets
	./tests/widget-views.sh

profile: app ui-build
	xcrun clang -O2 tests/memory.c -framework CoreGraphics -o target/memory
	xcrun swift -warnings-as-errors tests/Desktop.swift profile

preview: ui widgets
	mkdir -p docs/images
	cp target/portcat.png docs/images/
	cp target/renders/light.png target/renders/dark.png target/renders/zh-light.png target/renders/zh-dark.png docs/images/
	cp target/widgets/*-light-medium.png target/widgets/*-dark-medium.png docs/images/
