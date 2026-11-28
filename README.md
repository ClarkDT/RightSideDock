# RightSideDock

**[简体中文](#中文介绍) · [English](#english-documentation)**

![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue)
![Architecture](https://img.shields.io/badge/arch-Apple%20Silicon%20%7C%20Intel-success)
![Framework](https://img.shields.io/badge/built%20with-Pure%20AppKit-orange)
![Dependencies](https://img.shields.io/badge/dependencies-zero-brightgreen)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

| 浅色模式桌面 · Light Mode | 深色模式桌面 · Dark Mode |
| :---: | :---: |
| ![RightSideDock Light Mode Desktop](docs/screenshots/real-light-desktop.jpg) | ![RightSideDock Dark Mode Desktop](docs/screenshots/real-dark-desktop.jpg) |
| **应用搜索与快捷添加 · App Picker (`⋯`)** | **智能文件夹浏览 · Folder Browser** |
| ![RightSideDock App Picker](docs/screenshots/real-app-picker.jpg) | ![RightSideDock Folder Popover](docs/screenshots/real-folder-popover.jpg) |
| **设置界面 · 浅色中文 (Settings Light / 中文)** | **设置界面 · 深色英文 (Settings Dark / English)** |
| ![RightSideDock Settings Light](docs/screenshots/light-mode.png) | ![RightSideDock Settings Dark](docs/screenshots/dark-mode.png) |

---

<a id="中文介绍"></a>

## 中文介绍

### 为什么做 RightSideDock？

**AI 时代，macOS 底部的主 Dock 栏早已不堪重负。**  
ChatGPT、Claude、AI 编辑器、终端、设计工具、笔记与各类高频软件越装越多，底部 Dock 越挤越小，找一个常用工具常常要扫半天。

**RightSideDock** 就是为你准备的**第二条轻量侧边 Dock**：
- **把常用软件拆分出来**：将高频 AI 工具、生产力软件、常用项目文件夹和快捷网址独立放到屏幕侧边，彻底给底部主 Dock 减负；
- **随时隐藏，随叫随到**：不需要时自动贴边隐藏或按 **`⌃⌥D`** 一键收起，需要时鼠标移近边缘或快捷键瞬间唤出，完全不打断当前窗口焦点；
- **不止右侧，六大位置自由停靠**：不仅支持默认右侧，还支持自由拖拽或菜单一键停靠在 **屏幕左 / 右两侧的「偏上 · 居中 · 偏下」** 共 6 个位置，多显示器同样完美适配。

> 纯原生 Swift + AppKit 构建，**零第三方依赖**，后台辅助模式运行（`LSUIElement`），不占用系统主 Dock 与 `⌘Tab` 切换器。

### 核心亮点

- **全场景丝滑拖拽，所见即所得**
  - **从聚焦搜索（Spotlight `⌘Space`）直接拖入**：在苹果聚焦搜索里搜到任意软件，直接拖出来松手即可固定到副 Dock 指定位置；
  - **从系统主 Dock 直接拖入**：直接按住底部主 Dock 的应用拖到副 Dock，自动按落点槽位插入，并**完整保留主 Dock 原图标**不被移除；
  - **拖入文件夹、应用与网址**：直接把桌面或 Finder 里的常用文件夹、`.app` 软件、浏览器地址栏链接拖进副 Dock 即可固定；也可以把任意文件拖到副 Dock 的应用图标上直接打开；
  - **拖拽排序、换边与移除**：从 `⋯` 搜索列表直接连续拖放多个应用上栏；栏内长按上下拖拽重排；拖出栏外松手带消失动画移除；按住顶部横条拖动即可跨屏吸附到左/右任意位置。
- **原生级通透毛玻璃质感**
  - 采用 `NSVisualEffectView (.hudWindow)` 搭配双层光学描边（外侧微暗轮廓线 + 内侧高光折射边），自动适配浅色与深色模式。
  - 非激活悬浮面板设计（`.nonactivatingPanel`），点击或悬停不打断当前前台窗口输入焦点。
- **顶部常驻置顶区 + 平滑渐隐滚动区**
  - 右键任意条目即可 **「置顶 / 取消置顶」**。置顶应用固定在顶部独立区域，上下滚动列表时始终静止清晰、不进入模糊渐隐遮罩；只有置顶分隔线下方的普通区域参与滚动与 `smoothstep` 边缘羽化渐隐。
- **丰富的固定条目类型**
  - **应用程序（`.app`）**：点击底部 `⋯` 实时检索（支持**中文名、英文名、全拼、拼音首字母、Bundle ID**），支持直接从搜索列表拖拽上栏连续添加，也支持从 Finder 或 **macOS 系统主 Dock 直接拖入**（拖入时自动保留主 Dock 原图标不被误删）。
  - **智能文件夹浏览**：支持点击弹出多层级目录气泡，内置 **自动 / 列表 / 预览（3 列 QuickLook 缩略图网格）** 三种显示模式。「自动」模式会根据文件夹内图片/视频/PDF 占比与文件数量自动匹配最佳视图，也支持右键或弹窗顶部随时手动切换。
  - **网址快捷方式 & 分组分隔线**：支持拖入浏览器链接或手动添加网址（自动绘制专属矢量图标），支持插入可拖拽的极细分组分隔线。
- **顺手直觉的窗口与位置交互**
  - **自由拖拽换边吸附**：按住顶部短横条或栏内空白处即可跨屏拖动，基于栏体中点实时显示半透明吸附预览，松手平滑停靠至 **左 / 右侧** 及 **偏上 / 居中 / 偏下**，支持多显示器固定或跟随鼠标屏幕。
  - **智能窗口唤醒与隐藏**：点击已在前台的应用可快捷隐藏（类似 `⌘H`，可开关）；若目标应用窗口处于最小化状态，点击自动智能还原最小化窗口。
  - **零空闲轮询自动隐藏 + 全局热键**：纯事件驱动 + 单次延迟定时器，静止状态 **0 CPU 轮询唤醒**；内置无需辅助功能权限的 Carbon 全局热键（默认 **`⌃⌥D`**）与顶部菜单栏快捷控制图标。
- **中英双语实时切换 & 逐项恢复默认**
  - 内置 **跟随系统 / 中文 / English** 三档语言切换，无需重启应用即可实时刷新全部菜单、弹窗、应用列表与设置窗口。
  - 现代分栏卡片式「设置」窗口，每一行可调参数均配备独立的 `↺` 单项恢复默认按钮与分栏一键重置，并支持将完整布局与设置 **导出 / 导入为 `.json` 备份文件**。

### 系统要求

- **macOS 13.0 (Ventura)** 或更高版本（原生支持 Apple Silicon 与 Intel）
- 从源码构建仅需安装 Xcode Command Line Tools：`xcode-select --install`

### 快速安装与构建

#### 方式一：下载 Release 压缩包直接运行
前往本仓库的 **[Releases](../../releases)** 页面下载最新 `RightSideDock-v1.3.0-macos-arm64.zip`，解压后将 `RightSideDock.app` 拖入 `~/Applications` 或 `/Applications` 即可。

> **首次打开提示（Gatekeeper）**
> 本开源项目采用本地 Ad-hoc 签名（未绑定付费 Apple Developer ID 公证）。若首次打开提示“无法验证开发者 / 已损坏”，在终端执行一次以下命令即可正常打开：
> ```bash
> xattr -cr /Applications/RightSideDock.app   # 若放在 ~/Applications 请替换为对应路径
> open /Applications/RightSideDock.app
> ```

#### 方式二：从源码一键编译安装（推荐）

```bash
git clone https://github.com/ClarkDT/RightSideDock.git
cd RightSideDock
./build.sh --install
```

`build.sh` 会自动完成原生架构编译、运行 80+ 项无界面自动化自测（`--self-test`）、矢量绘制生成 `AppIcon.icns`、组装签名 `RightSideDock.app` 并安装至 `~/Applications` 启动。

### 常用操作速查

| 操作 | 说明 |
| --- | --- |
| 点击底部 `⋯` | 搜索添加应用（支持中英/拼音，可点击或连续拖拽上栏）、添加文件夹/网址/分隔线、打开设置 |
| 右键任意图标 → `置顶 / 取消置顶` | 将高频条目锁定在副 Dock 最上方常驻置顶区（不随下方列表滚动） |
| 右键文件夹 → `显示模式` | 在 **自动 / 列表 / 预览（缩略图网格）** 之间切换并持久化 |
| 按快捷键 `⌃⌥D` | 全局一键展开 / 收起副 Dock（可在设置中自定义录制或清除） |
| 按住顶部横条或空白处拖动 | 将副 Dock 吸附到屏幕左/右侧、偏上/居中/偏下或另一块显示器 |
| 从聚焦搜索（Spotlight `⌘Space`）拖出软件 | 搜到应用直接拖到副 Dock 指定槽位松手即可固定 |
| 从系统主 Dock 拖图标到副 Dock | 将应用复制到副 Dock 指定槽位，同时自动保留主 Dock 原图标 |
| 从桌面 / Finder 拖入文件夹或 `.app` | 直接固定文件夹或应用到对应槽位（拖文件到应用图标上则用该应用打开） |
| 将图标拖出副 Dock 外松手 | 带消失动画从副 Dock 移除该条目 |

---

<a id="english-documentation"></a>

## English Documentation

### Why RightSideDock?

**In the AI era, your macOS bottom Dock is overflowing.**  
Between AI assistants, AI code editors, terminals, design suites, and daily utilities, the native bottom Dock quickly gets cramped and cluttered.

**RightSideDock** gives you a clean **second floating Dock** on the side of your screen:
- **Declutter your main Dock**: Split your most-used AI tools, daily apps, project folders, and web shortcuts into a dedicated side Dock;
- **Hide anytime, summon instantly**: Tuck it away with zero-polling edge auto-hide or a quick **`⌃⌥D`** shortcut, and bring it back the moment you need it without stealing focus from your active window;
- **Flexible placement beyond the right edge**: Drag and snap it to **Left or Right — Top, Center, or Bottom** (6 positions) across any monitor.

> Built with **pure native AppKit and zero external dependencies**. Runs cleanly as an `LSUIElement` accessory app—never cluttering your native Dock or `⌘Tab` switcher.

### Key Features

- **Effortless Drag & Drop Everywhere**
  - **Drag Straight from Spotlight (`⌘Space`)**: Search for any app in macOS Spotlight and drag it directly onto your side Dock slot;
  - **Drag from the macOS Main Dock**: Pull apps directly out of the bottom Dock onto RightSideDock—your original main Dock icon stays intact;
  - **Drag Folders, Apps, URLs & Files**: Drop folders or `.app` bundles from Finder/Desktop, drag web links from your browser, drag multiple apps continuously from the `⋯` search popover, or drop files onto any Dock app icon to open them immediately;
  - **Drag to Reorder, Remove, or Snap**: Drag icons vertically to reorder, drag out of the Dock to remove with a poof animation, or grab the top handle to drag and snap the Dock across displays.
- **Native Translucent Glass Aesthetics**
  - Crafted with `NSVisualEffectView (.hudWindow)` and a dual-rim optical border (subtle outer dark keyline + inner specular highlight) that adapts seamlessly to Light and Dark Mode.
  - Non-activating floating panel (`.nonactivatingPanel`) — hovering or clicking never steals keyboard focus from your active window until needed.
- **Frozen Top Pinned Zone + Feathered Scroll Viewport**
  - Right-click any item to **Pin to Top / Unpin**. Pinned items stay locked in a stationary header above a subtle hairline divider, never scrolling away or entering the fade mask, while unpinned items below scroll smoothly with 8-stop `smoothstep` optical edge feathering.
- **Versatile Pinned Entries**
  - **Applications (`.app`)**: Click `⋯` to search installed apps instantly (by English name, localized Chinese name, Pinyin/initials, or Bundle ID), click or drag multiple apps straight onto specific Dock slots, drag `.app` bundles from Finder, or **drag directly out of the macOS main Dock** (preserving your original main Dock icon intact).
  - **Smart Folder Browser**: Click any pinned folder to browse subdirectories in a lightweight popover supporting **Auto / List / Grid (QuickLook Thumbnails)** modes. *Auto* mode intelligently selects Grid preview for media-rich or compact folders and List mode for large project directories.
  - **Web URLs & Section Dividers**: Drag URLs from your browser or add custom links with auto-generated monogram icons, and organize workflows with draggable hairline dividers.
- **Fluid Positioning & Window Management**
  - **Drag-to-Snap Positioning**: Grab the top handle or empty space to drag the Dock across monitors; snaps smoothly to **Left / Right Edge** and **Top / Center / Bottom** alignment based on the bar's midpoint with a live translucent preview.
  - **Smart Click-to-Hide & Unminimize**: Click the active frontmost app to hide it (`⌘H`-style, configurable), or click an app with minimized windows to automatically restore a minimized window.
  - **Zero-Polling Auto-Hide & Global Shortcut**: Event-driven edge reveal with a one-shot timer (**0% idle CPU polling**), paired with a permission-free Carbon global shortcut (**`⌃⌥D`** by default) and a mirrored menu bar status icon.
- **Live Bilingual UI (`English` / `中文` / `System`) & Per-Parameter Reset**
  - Switch between **System**, **中文**, and **English** live inside Settings — menus, popovers, app names, and the Settings window update instantaneously without restarting.
  - Every adjustable slider, toggle, and selector features its own inline **Reset to Default (`↺`)** button alongside one-click page resets and portable **JSON Export / Import** backups.

### Requirements

- **macOS 13.0 (Ventura)** or later (Universal compatible: native Apple Silicon `arm64` & Intel `x86_64`)
- Xcode Command Line Tools (`xcode-select --install`) if building from source

### Installation & Building from Source

```bash
# Clone, compile, run 80+ self-tests, bundle RightSideDock.app, install to ~/Applications & launch:
git clone https://github.com/ClarkDT/RightSideDock.git
cd RightSideDock
./build.sh --install

# Package a distributable .zip archive for Releases:
./build.sh --release
```

> **Note on macOS Gatekeeper (Prebuilt Release ZIP)**
> Release builds are ad-hoc signed without a paid Apple Developer ID notarization. If macOS displays an unverified developer prompt on first launch, run once in Terminal:
> ```bash
> xattr -cr ~/Applications/RightSideDock.app
> open ~/Applications/RightSideDock.app
> ```

### Project Architecture

```text
RightSideDock/
├── VERSION                             # Single source of truth for app version
├── build.sh                            # Native build, self-test runner, icon generator & packager
├── Sources/
│   ├── main.swift                      # Entry point, AppDelegate, multi-monitor positioning & auto-hide
│   ├── Localization.swift              # Zero-dependency live English / Simplified Chinese localization
│   ├── DockModels.swift                # Entry models (app / folder / URL / divider / pinned / folder mode)
│   ├── DockSettings.swift              # Appearance, position, hotkey settings & JSON backup codec
│   ├── DockStore.swift                 # UserDefaults persistence, bilingual app scanner & directory watcher
│   ├── DockVisibility.swift            # Pure event-driven auto-hide & hotkey pin state machine
│   ├── DockViews.swift                 # Translucent glass panel, frozen pinned zone, scroll feathering & menus
│   ├── PreferencesWindow.swift         # Split-sidebar Settings window with live language & per-row resets
│   ├── AppFocus.swift                  # Non-activating focus management & background window z-order lock
│   ├── SystemDockDrag.swift            # macOS main Dock drag-in monitor (retains original main Dock tile)
│   ├── AccessibilityGuideWindow.swift  # Drag-and-drop Accessibility onboarding assistant
│   ├── StatusBarController.swift       # Adaptive menu bar template icon & quick controls
│   ├── AppPicker.swift                 # Instant app search popover with multi-item drag-to-Dock
│   ├── FolderPopover.swift             # Hierarchical folder popover with Auto / List / QuickLook Grid modes
│   ├── HotKeyManager.swift             # Carbon RegisterEventHotKey manager & shortcut recorder control
│   └── SelfTest.swift                  # Automated headless test suite (`./RightSideDock --self-test`)
└── tools/
    └── make_icon.swift                 # Procedural vector generator for AppIcon.icns
```

## 支持与赞助 · Support

RightSideDock 免费开源、无广告、零遥测。如果它让你的日常工作更顺手，欢迎给仓库点一颗 **Star ⭐**，或请作者喝杯咖啡 ☕️：

<details open>
<summary><b>微信赞赏 / 支付宝扫码支持 · WeChat Pay & Alipay</b></summary>

<br>

| 微信赞赏 · WeChat Pay | 支付宝 · Alipay |
| :---: | :---: |
| <img src="Resources/sponsor-wechat.jpg" width="220" alt="WeChat Reward QR"> | <img src="Resources/sponsor-alipay.png" width="220" alt="Alipay QR"> |

</details>

- **Ko-fi (International)**：[![Support on Ko-fi](https://img.shields.io/badge/Ko--fi-Support%20RightSideDock-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/clarktang) (`https://ko-fi.com/clarktang`)  
  > *注：Ko-fi 海外收款通路目前正在配置处理中，即将正式开放（Note: Ko-fi international payment setup is currently in progress and will be available soon).*

---

## License

Released under the [MIT License](LICENSE).
