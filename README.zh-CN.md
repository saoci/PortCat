# <img src="docs/images/portcat.png" width="56" align="center" alt=""> PortCat

**3000 端口到底是哪个项目在用？** 点一下 Mac 菜单栏里的小猫，就能看到项目名、运行环境和进程号，直接打开网页、找到项目目录或停止服务。

[English](README.md) · [安装](#安装) · [命令行](#命令行) · [体积和内存实测](docs/performance.md) · [参与开发](CONTRIBUTING.md)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/zh-dark.png">
    <img src="docs/images/zh-light.png" width="384" alt="PortCat 中文界面，展示 Vite、Next.js、Rust、PostgreSQL 和 Redis 五个示例服务">
  </picture>
</p>

原生菜单栏和命令行共用 Rust 端口扫描逻辑。Apple 芯片版含三种尺寸的小组件，整个应用约 **0.5 MiB**。[本机实测](docs/performance.md)中，主进程只显示菜单栏图标、首次展开前占用 **7.88 MiB**，展开面板时占用 **18.27 MiB**。扫描在本机进行，不向服务发请求。文中截图均使用示例数据。

## 安装

**需要 macOS 13 或更高版本。** 在仓库的 Releases 页面找到 [0.2.0 预览版](docs/releases/v0.2.0.md)。Apple 芯片的 Mac 下载 `PortCat-0.2.0-arm64.dmg`，Intel 机型下载 `PortCat-0.2.0-x86_64.dmg`。打开后将 PortCat 拖到「应用程序」。同架构的 ZIP 包内是相同的应用。

预览版使用本地临时签名，未经 Apple Developer ID 签名和公证。[macOS 可能阻止下载的应用运行](https://support.apple.com/zh-cn/102445)。也可以在本机从源码编译。

### 从源码编译

安装 Rust 1.88+、Python 3 和较新的 Apple 命令行工具（含 Swift 和 macOS 14 或更高版本的 SDK），然后在项目目录执行以下命令。

```sh
make app
open dist/PortCat.app
```

准备好开发工具后即可离线编译，无需第三方 Rust 或 Python 依赖。

## 使用

打开应用后，菜单栏面板会自动展开一次。点小猫可切换面板，点外部或按 Esc 可收起，右键点小猫可退出。PortCat 不占用程序坞。齿轮菜单里的「语言」可在中文、英文和跟随系统之间切换。

希望每次登录后都能在菜单栏看到小猫，可以勾选齿轮菜单的 **「登录时启动」**。默认关闭。通过登录项启动时，面板会保持收起。如果 macOS 要求批准，按提示前往「系统设置 → 通用 → 登录项」允许 PortCat。

- **自动选择范围**　有开发服务时默认显示「开发端口」，可以手动切换到「全部端口」。没有开发服务时直接显示「全部端口」并收起选择器。重新打开面板时自动判断。
- **查找服务**　输入项目名、目录、运行环境、PID 或端口号。用空格组合条件，例如 `vite 5173`。搜索只筛选当前范围。
- **打开和复制**　箭头可打开网页，复制图标可复制其他服务的地址。在「…」里还能复制端口号、PID 和路径，在访达里显示目录，或用已安装的编辑器打开。
- **查看占用**　底部显示筛选后的进程合计，同一进程只计一次。单个进程的 CPU 和内存显示在「…」里。CPU 需要两次采样，100% 对应占满一个核心。
- **停止进程**　确认后，PortCat 会重新核对用户、进程启动时间及监听信息，再发送 SIGTERM。停止进程会影响它的所有端口，软件不会自动强制结束进程。
- **节省资源**　收起弹出框即停止定时扫描。点「实时」可暂停自动刷新。勾选「收起面板时退出」后，关闭面板会同时退出菜单栏应用，小组件将保留上次读数。

| 弹出框内的快捷键 | 操作 |
|---|---|
| ⌘F | 聚焦搜索 |
| ↑ / ↓ 和回车 | 选择服务并打开网页或复制地址 |
| ⌘C | 复制选中的文本或当前服务地址 |
| ⌘O | 在访达中显示项目目录 |
| ⌘R | 立即刷新 |
| Esc | 先清空搜索，再收起弹出框 |
| ⌘Q | 退出 PortCat |

## 桌面与通知中心小组件

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/zh-dark-medium.png">
    <img src="docs/images/zh-light-medium.png" width="344" alt="PortCat 中号小组件，显示采样时间、三个开发端口、CPU 和内存合计">
  </picture>
</p>

先打开一次 `PortCat.app`。在 macOS 14 及以上版本，右键点桌面，选择「编辑小组件」，搜索 **PortCat** 并选择尺寸。macOS 13 可以从通知中心底部的「编辑小组件」添加。要移除时，右键点小组件，选择「移除小组件」。[Apple 使用说明](https://support.apple.com/zh-cn/guide/mac-help/mchl52be5da5/mac)

小号显示端口数、CPU 和内存合计，中号再列出前 3 个项目和端口，大号最多列出 7 项，附每个进程的占用。合计包含当前范围内的所有匹配进程。小组件按同一规则自动选择范围，不受面板临时筛选和搜索的影响。

小组件显示采样时间。点按可打开实时面板，齿轮菜单的「刷新小组件」可以请求更新。PortCat 通常每 15 分钟请求一次刷新，具体时间由 [WidgetKit](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date/) 安排。菜单栏应用退出后保留上次读数，超过 30 分钟会标注「上次」。

## 命令行

构建后可直接运行 `./dist/portcat list --dev`，无需启动图形界面。如已将应用放进「应用程序」，可在终端中设置别名。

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

要停止服务，在交互式终端运行 `portcat stop 3000`，核对进程信息后确认。多个进程共享同一端口时，请先用 `info` 查看，再从弹出框选定具体进程。

## 边界和隐私

PortCat 只列出当前账户可见的 TCP 监听端口。同一进程在同一端口上的多个套接字合并为一行。UDP、已经建立的连接和其他账户的服务不在此列表内。macOS 可能限制部分进程和目录信息的读取。

绿色圆点表示采样时正在监听，无法据此判断网页是否健康。框架和 HTTP 类型由本机元数据推断。项目目录取自进程当前工作目录。对部分运行环境，PortCat 会在内存中分析有限的启动参数，用完即清空临时缓冲区。它不会主动探测端口、上传遥测或保留扫描历史。JSON 包含本机路径，分享前请检查。

小组件请求数据或手动刷新时，应用会在本机独立的偏好设置中覆盖保存一份最新摘要，包含时间、语言、范围、数量、资源合计，以及最多 7 个名称、端口和资源读数。项目名可能来自目录名。小组件无法通过这份摘要读取完整路径、PID、启动参数或搜索内容。共享屏幕时请留意桌面上的项目名。

[MIT 许可证](LICENSE) · [实现和测试](CONTRIBUTING.md) · [报告安全问题](CONTRIBUTING.md#security-reports)
