# Contributing to PortCat

PortCat answers two questions quickly. Which project owns a listening port, and what can I do with it? A small download and an idle menu bar that leaves other work alone are part of the product.

## Local development

Use a standard user account on macOS 13 or later. Install Rust 1.88 or newer and recent Apple Command Line Tools with Swift and a macOS 14 or newer SDK. Tests use rustfmt and Clippy. The project has no third-party Cargo dependencies. The default build targets the host Mac. Development used Swift 6.3 and SDK 26.5.

| Command | What it does |
| --- | --- |
| `make app` | Builds and locally signs `dist/PortCat.app`, links `dist/portcat` and creates a ZIP |
| `make check` | Checks the app bundle, release packaging, Rust formatting, Clippy, unit tests and real TCP listeners |
| `make ui` | Checks AppKit layout, scope changes, login launch events and template icons, then writes `target/renders/` |
| `make widgets` | Tests a sandboxed reader and a real listener, verifies cached data and renders three widget sizes under `target/widgets/` |
| `make preview` | Runs UI and widget tests and updates the sample images and app icon in the READMEs |
| `make profile` | Samples the app, opens and closes the native popover, and checks widget links and on-demand exit |
| `make package` | Creates the application ZIP, installable disk image, source archive and SHA-256 sidecars |
| `make verify` | Recreates the packages, checks extracted apps and runs `make check` in the extracted source tree |
| `make release` | Runs verification and prepares versioned downloads, checksums and a GitHub social preview locally |

The CLI and desktop tests share a small Rust server in `tests/support/loopback.rs`. It binds only to `127.0.0.1` and reports the actual port once it is listening. The stop tests target only processes the tests started. The server stays out of the app bundle.

Use a logged-in graphical session for UI, widget and profiling work. Close your copy of PortCat first so the profile is easy to interpret. Keep the screen awake during profiling. The harness briefly displays its own menu item and popover and checks keyboard focus. Its temporary bundles isolate preferences, widget data and URL handling. The normal build excludes the `ui-check` feature.

## Preparing a release

Keep the version in Cargo and both property lists in sync. Increment both bundle build numbers together. Write the release notes in `docs/releases/vX.Y.Z.md`. The source archive includes versioned notes automatically. Add other new public files to the explicit list in `scripts/source.sh`. Update the demo screenshots with `make preview` when the UI changes.

For a local preview, run `make release` from a logged-in Mac. It builds for that Mac's architecture in `dist/github/v<version>/` and creates a separate [repository social preview](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/customizing-your-repositorys-social-media-preview) in `dist/github/social-preview.png`. It leaves Git and GitHub untouched.

The [macOS workflow](.github/workflows/ci.yml) handles three cases.

| Trigger | Result |
| --- | --- |
| Branch push or pull request | Runs `make check` on Apple Silicon. No artifacts are uploaded. |
| **Actions → macOS → Run workflow** | Runs `make verify` on Apple Silicon and Intel. Download **PortCat-macOS** from the run for 14 days. Manual runs never publish, even when launched against a tag. |
| Push a `v*` tag | Checks the tag against the app version, requires matching release notes, verifies both architectures and publishes a GitHub Release. Only the final job has write access. |

Once the workflow is on the default branch, use a [manual run](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) to inspect both DMGs, both app ZIPs, the source ZIP and `SHA256SUMS.txt`. In the extracted version directory, run `shasum -a 256 -c SHA256SUMS.txt`.

To publish the 0.2.0 preview, first commit and push the intended revision. At that revision, run

```sh
git tag v0.2.0
git push origin v0.2.0
```

The workflow marks `v0.2.0` as a public pre-release. Subsequent matching numeric tags create regular releases. The workflow uses the existing tag and does not overwrite a published release.

## Security reports

Keep vulnerability details out of public issues. Use **Security → Report a vulnerability** when available. Otherwise, ask for a private contact channel without sharing the details.

## Finding the right file

- `src/lib.rs` owns service identity, address formatting, filtering, CPU sampling and per-process totals. `src/classify.rs` infers frameworks from runtime names, executable paths and bounded arguments.
- `src/darwin.rs` enumerates current-user processes and TCP listeners. `native/proc.c` decodes Apple SDK structures and calls the operating system. Use SDK declarations for these layouts.
- `src/bridge.rs` and `native/PortCat.h` define the application boundary. A snapshot is immutable. The byte spans in a row live only until its callback returns. AppKit copies them before retaining a row.
- `native/App.m` owns the menu bar item and transient `NSPopover`. `native/Popover.m` owns the list, search, menus and refresh lifetime. `native/Views.m`, `Face.m` and `Icons.m` draw the rows and iconography.
- `scripts/Icon.m` renders the same vector mark at each macOS icon size. The build losslessly recompresses the embedded PNG streams and checks the decoded renditions with `iconutil` before signing.
- `native/Widget.m` answers empty, rate-limited requests from WidgetKit. `native/Reload.swift` asks WidgetKit for a new timeline. `widget/` contains the SwiftUI views, provider and sandboxed reader. Keep project paths, PIDs, search text and process arguments out of the feed.
- `src/main.rs` chooses the GUI or CLI. `src/cli.rs` handles terminal I/O and JSON. `src/runtime.rs` provides the system allocator and abort handler for the release executable.

## macOS integration

The widget is signed first, then the containing app. The command-line build uses the system extension entry point and links Swift's generated main. Open the signed host once to let macOS discover the extension. Check registration with `pluginkit -m -v -p com.apple.widgetkit-extension -i dev.portcat.macos.widget`.

The local build uses a [read-only shared preference entitlement](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html) for one separate suite. The sandboxed reader has no network or process-discovery role. Use a provisioned App Group if preparing a team-signed build for the App Store.

Only an explicit menu action changes [the main app's login item](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp). Tests read the current system state and check launch-event handling without changing login settings. A real sign-out and sign-in test requires a separate manual session.

## Before sending a change

Run `make check`. For a UI change, test both languages, light and dark appearances, long names, no matches, keyboard selection, scrolling, and the transition from many results to one. Keep preview images free of real project paths. For performance changes, include a comparable [measurement](docs/performance.md) and mention the machine and open services.

Use real loopback sockets bound to `127.0.0.1` in integration tests. Only confirm a stop for an isolated child the test created and verified. Preserve the pre-signal identity and ownership checks. Never log raw process arguments or environment variables. Redact local paths, process IDs and project names from issue reports when appropriate.

A new framework detector should include a positive example and a plausible false positive. Keep the generic service available under **All ports**. Discovery must work without sending requests to local services.
