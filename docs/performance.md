# PortCat resource measurements

[English README](../README.md) · [中文说明](../README.zh-CN.md)

## Results for 0.2.0

One local run on Apple Silicon, macOS 27.0.1, Rust 1.100.1, Apple Clang 21, Swift 6.3 and SDK 26.5. The build targets macOS 13. The measurement used one local HTTP server on loopback and left other desktop processes running. The current profile starts that server with the Rust test helper. Values will vary across systems, display scales, input methods and the number of visible services.

| arm64 file | Bytes | KiB |
| --- | ---: | ---: |
| Host with Rust core, CLI and AppKit UI | 161,152 | 157.4 |
| WidgetKit executable | 154,288 | 150.7 |
| Application icon, 10 renditions through 1024 pixels | 195,524 | 190.9 |
| Widget mark | 2,225 | 2.2 |
| Info.plist files and signature manifests | 7,797 | 7.6 |
| MIT license | 1,077 | 1.1 |
| **Application, sum of file lengths** | **522,063** | **509.8** |
| **Compressed application ZIP** | **295,520** | **288.6** |

File lengths exclude filesystem allocation overhead. The CLI symlink points to the host executable. Documentation images, test fixtures, compilers and development files stay outside the app. ZIP sizes can vary slightly across builds.

For comparison, 0.1.0 occupied 156.7 KiB with a smaller icon and no widget. The full 0.2.0 bundle exceeds the initial 256 KiB target. Lossless recompression saved 54,495 bytes on the new app icon. The build compares macOS's decoded images at every size before and after compression.

| State | Physical footprint | Resident size | Peak footprint | CPU time in 4.5 s |
| --- | ---: | ---: | ---: | ---: |
| Release, menu item only before first open | 7.88 MiB | 37.77 MiB | 8.36 MiB | 0.9 ms |
| Release, popover open at launch | 18.27 MiB | 69.66 MiB | 25.50 MiB | 27.4 ms |
| Test build, 10 s after 3 opens and closes | 16.27 MiB | 69.91 MiB | 26.19 MiB | — |
| Packaged host, idle after one widget request | 8.05 MiB | 37.88 MiB | 8.80 MiB | < 0.1 ms |

A normal launch opens the popover. The first row is a separate cold launch with `--menu`. The measurements cover the host process. The profile uses locally signed temporary copies with separate bundle IDs and no extension registration so that test listeners stay off the user's desktop. macOS manages the WidgetKit process separately. These measurements exclude the cost of running the widget provider.

The third row uses a release-optimized test executable with the same UI and extra lifecycle assertions. At 0.85 s after the last close the footprint was still 21.45 MiB. The test checks that the controller has gone away, the timer is invalidated, and the local key monitor is removed. Loaded frameworks and caches can remain resident. The early 6 MiB idle target was missed.

The last row is a separate check of the installed bundle. A sandboxed reader running the widget's Swift code requested a fresh sample from the menu bar app and rendered all three sizes. The host had five visible ports and no development server. It had never opened the popover. CPU time for the next idle measurement rounded to zero at 0.1 ms precision.

For the smallest idle cost, enable **Settings → Quit when panel closes**. The process exits when the popover closes, including the menu item. The widget keeps its last timestamped reading. Launch PortCat again to update it. The CLI also works on its own.

## How to reproduce

Use a logged-in session with an active display. After installing the [development tools](../CONTRIBUTING.md), run these commands from the project root and leave the popover open during measurement.

```sh
PC_CYCLES=3 PC_SETTLE=10 make profile
find dist/PortCat.app -type f -exec stat -f '%z %N' {} \;
stat -f '%z %N' dist/PortCat-$(uname -m).zip
```

To compare several fresh launches, add `PC_RUNS=3` to the profile command. The script reports individual readings and their median. Measurements taken while the display is asleep cannot establish visible-window memory or keyboard focus and are excluded.

The release probe launches the app binary with the bundle's environment and reads `proc_pid_rusage` at 1.0 and 5.5 seconds. The table uses the final snapshot and the difference in process CPU time. `tests/memory.c` reports the system's physical footprint, resident size including shared pages and lifetime peak. Each MiB is 1,048,576 bytes. PortCat's footer reports the matched services' own resource use in decimal units. Each PID is counted once.

The first CPU measurement uses two readings about 250 ms apart. While the panel is open in live mode, a two-second timer with 350 ms tolerance schedules a scan. Only one panel refresh can be in flight. The list updates counters in place when its rows stay the same. Dismissal stops this timer. The next opening takes a fresh snapshot.

On launch, the app asks WidgetKit whether the user has a PortCat widget before taking a startup reading for it. WidgetKit can request one pair of readings while the popover is closed. All sizes share the same cached result, and the host rate-limits automatic requests to one every 30 seconds. The timeline normally asks for the next update in 15 minutes. There is no widget polling timer or helper daemon.

## 中文摘要

本次 Apple 芯片实测中，应用文件合计 509.8 KiB，其中主程序 157.4 KiB、小组件可执行文件 150.7 KiB、应用图标 190.9 KiB。只显示菜单栏图标且从未展开时，主进程的物理内存占用为 7.88 MiB。常规启动 5.5 秒后，展开面板的主进程为 18.27 MiB。测试版本连续开合 3 次，最后一次收起 10 秒后为 16.27 MiB。以上测试使用独立的应用标识。另用打包后的应用实际响应一次沙盒读取请求，传出 5 个端口的数据后，主进程空闲占用为 8.05 MiB。所有读数均未计入系统单独调度的小组件进程。RSS 包含共享页，表中单独列出。

面板收起后停止定时扫描，系统仍可为小组件按需请求数据。勾选「设置 → 收起面板时退出」可让主进程退出，小组件保留上次读数。
