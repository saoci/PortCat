# <img src="docs/images/portcat.png" width="56" align="center" alt=""> PortCat

**What’s on port 3000?** Click the cat in your Mac’s menu bar to see the project, runtime and PID. Open the site, reveal the folder or stop the right process.

[简体中文](README.zh-CN.md) · [Install](#install) · [CLI](#terminal) · [Measurements](docs/performance.md) · [Contributing](CONTRIBUTING.md)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/dark.png">
    <img src="docs/images/light.png" width="384" alt="PortCat showing a Vite project on port 5173, Next.js, Rust, PostgreSQL and Redis">
  </picture>
</p>

The native Mac popover and CLI share one Rust scanner. The complete Apple Silicon app is **about 0.5 MiB**, including three widget sizes. In a [local measurement](docs/performance.md), the menu bar process used **7.88 MiB** before the first open and **18.27 MiB** with the panel open. Port discovery runs locally without probing your servers. Screenshots use example projects.

## Install

**macOS 13 or later.** Open the [0.2.0 preview](docs/releases/v0.2.0.md) in the repository's Releases section. Download `PortCat-0.2.0-arm64.dmg` for Apple Silicon or `PortCat-0.2.0-x86_64.dmg` for Intel. Open the disk image and drag PortCat to Applications. Each ZIP contains the same app as its matching DMG.

The preview is ad-hoc signed, without a Developer ID signature or Apple notarization. [macOS may block the download from opening](https://support.apple.com/en-us/102445). You can also compile it locally.

### Build from source

Install Rust 1.88+, Python 3 and recent Apple Command Line Tools with Swift and the macOS 14 SDK or later. From the project directory, run

```sh
make app
open dist/PortCat.app
```

After the tools are installed, the build works offline. It requires no third-party Rust crates or Python packages.

## Using PortCat

The popover opens at launch. Click the menu bar cat to toggle it, click outside to dismiss it, or right-click the cat to quit. There is no Dock icon. Use **Settings → Language** to choose English, Simplified Chinese or the system preference.

To start with just the menu bar cat when you sign in, move the app to Applications and enable **Settings → Open at login**. This is off by default. If macOS requests approval, allow PortCat in **System Settings → General → Login Items**.

- **Choose ports.** PortCat opens on **Dev ports** when it finds development services. Switch to **All ports** to see other programs. With no dev services, PortCat shows all ports and hides the selector. Each new popover starts with the automatic choice.
- **Find a server.** Type a project, runtime, folder, PID or port. Try `vite 5173` to combine terms. Search works within the selected scope.
- **Jump to a project.** Click the arrow to open a web service. For other sockets, the copy icon copies the address. Use **…** to copy the PID, port or path, reveal the folder in Finder, or open it in an installed editor.
- **Check resource use.** The footer totals the matching processes, counting each PID once. The row menu shows individual CPU and memory. CPU appears after two samples. One busy core equals 100%.
- **Stop a service.** Review the name, port and PID in the confirmation dialog. A signal applies to the whole process and may close other ports it owns. PortCat rechecks ownership, process lifetime and the listener before sending SIGTERM. It never escalates to SIGKILL.
- **Keep it quiet.** Closing the popover stops periodic scans. Click **Live** to pause them or enable **Quit when panel closes** in Settings to exit the menu bar app and leave the widget on its last reading.

| In the popover | Action |
|---|---|
| ⌘F | Focus search |
| ↑ / ↓ and Return | Choose a row and open or copy its address |
| ⌘C | Copy selected text or the current service address |
| ⌘O | Show the current working directory in Finder |
| ⌘R | Refresh immediately |
| Esc | Clear the search, then close |
| ⌘Q | Quit PortCat |

## Desktop and Notification Center widgets

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/en-dark-medium.png">
    <img src="docs/images/en-light-medium.png" width="344" alt="PortCat medium widget with a timestamp, three development ports and CPU and memory totals">
  </picture>
</p>

Open `PortCat.app` once. On macOS 14 or later, Control-click the desktop, choose **Edit Widgets**, search for **PortCat** and pick a size. On macOS 13, use **Edit Widgets** at the bottom of Notification Center. To remove a widget, Control-click it and choose **Remove Widget**. [Apple's widget guide](https://support.apple.com/guide/mac-help/mchl52be5da5/mac)

Small shows the port count and resource totals. Medium adds the first three services and their ports. Large lists up to seven with per-process CPU and memory. Totals cover the entire automatic scope. Temporary searches and scope changes in the popover stay local to that panel.

Check the timestamp or click the widget to open the live popover. **Settings → Refresh widget** requests a fresh reading. PortCat normally requests a new timeline after 15 minutes. [WidgetKit schedules updates](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date/). When the app quits, the widget keeps the last available reading and marks it as old after 30 minutes.

## Terminal

The CLI works independently of the menu bar. After building, try `./dist/portcat list --dev`. If you installed the app in Applications, define this alias in your shell.

```sh
alias portcat='/Applications/PortCat.app/Contents/MacOS/PortCat'
```

```sh
portcat list --dev
portcat list --json "vite 5173"
portcat info 3000
portcat watch --dev
portcat open 5173
portcat --menu
```

To stop a service, use `portcat stop 3000` in an interactive terminal. Check the process details before confirming. If several processes share a port, inspect them with `info` and choose a specific row in the popover.

## What PortCat can see

Discovery uses macOS process and socket metadata. It lists TCP listeners visible to the current account. A PID and port with multiple sockets are grouped into one row. UDP, established connections and other accounts are outside this view. System protections may hide some processes or directories.

Tool names and web links are best-effort guesses. A green dot means a socket is listening. Discovery sends no probes or requests. The project folder is the process working directory. For selected runtimes, the classifier inspects a bounded argument prefix in memory and clears its temporary buffer. It stores no scan history, telemetry or command lines. JSON includes local paths, so review it before sharing.

On a widget request or a manual update, the app replaces a single local snapshot in a separate preferences suite. It includes the time, language, scope, count, totals and up to seven names, ports and resource readings. The widget gets no paths, PIDs, process arguments or search terms from this snapshot. Names can come from the final directory component and may be visible when screen sharing.

[MIT license](LICENSE) · [Implementation and tests](CONTRIBUTING.md) · [Security reports](CONTRIBUTING.md#security-reports)
