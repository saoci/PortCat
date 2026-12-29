.PHONY: app dmg package verify release check ui widgets profile preview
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
	python3 -B scripts/release.py

check: app
	python3 -B tests/bundle.py dist/PortCat.app
	python3 -B tests/release.py
	cargo fmt --all --check
	cargo clippy --locked --offline --all-targets --all-features -- -D warnings
	cargo test --locked --offline
	PORTCAT=dist/portcat python3 tests/live.py

ui:
	python3 -B tests/desktop.py

widgets: app
	python3 -B tests/widget.py
	./tests/widget-views.sh

profile: app
	python3 tests/desktop.py --profile

preview: ui widgets
	mkdir -p docs/images
	cp target/portcat.png docs/images/
	cp target/renders/light.png target/renders/dark.png target/renders/zh-light.png target/renders/zh-dark.png docs/images/
	cp target/widgets/*-light-medium.png target/widgets/*-dark-medium.png docs/images/
