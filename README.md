# RightSideDock

**[官网 · Website](https://clarkdt.github.io/RightSideDock/) · [简体中文](#中文介绍) · [English](#english-documentation)**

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

### 功能一览

- **随手拖入**：可直接从 **聚焦搜索（Spotlight `⌘Space`）**、**系统主 Dock**（保留原图标）、Finder 或浏览器把应用、文件夹和网址拖进副 Dock；也能把文件拖到图标上打开，或把图标拖出栏外移除。
- **随叫随到**：支持边缘自动隐藏或 `⌃⌥D` 一键收起/唤出，平时不占桌面，不抢前台窗口焦点。
- **六大停靠位**：按住顶部横条拖动，即可吸附到屏幕左/右侧的偏上、居中或偏下，支持多显示器。
- **置顶常驻区**：右键可将最常用的软件固定在顶部，不随下方列表滚动。
- **文件夹弹窗**：点击固定的文件夹直接浏览内容，支持列表与缩略图网格预览（默认自动选择）。
- **轻量原生**：纯 AppKit 编写，零第三方依赖，不占用主 Dock 与 `⌘Tab` 切换器。
- **自由配置**：可调节尺寸、间距、悬停放大与快捷键，支持 JSON 导入导出备份；目前支持中文与英文。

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

### Features

- **Drag & drop from anywhere**: Drag apps straight from **Spotlight (`⌘Space`)**, the **macOS main Dock** (keeps the original icon), or Finder; drop folders and URLs to pin them, drop files onto icons to open, or drag icons out to remove.
- **Hide & summon anytime**: Edge auto-hide or a quick `⌃⌥D` shortcut keeps it out of your way until you need it—without stealing focus.
- **6 snap positions**: Drag the top handle to dock on the Left or Right (Top, Center, or Bottom) across displays.
- **Pinned top section**: Right-click any item to keep it anchored at the top while the rest of the list scrolls underneath.
- **Quick folder browser**: Click a pinned folder to browse in List or QuickLook Grid view (Auto by default).
- **Native & lightweight**: Pure AppKit, zero dependencies, invisible to `⌘Tab`.
- **Customizable**: Tune icon size, spacing, hover magnification, and shortcuts, with JSON backup export/import. Supports Chinese & English.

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
│   ├── UpdateChecker.swift             # Zero-dependency GitHub Releases update checker
│   └── SelfTest.swift                  # Automated headless test suite (`./RightSideDock --self-test`)
└── tools/
    └── make_icon.swift                 # Procedural vector generator for AppIcon.icns
```

## 常见问题 · FAQ

**Q：与 ExtraDock 等同类工具相比有什么区别？**  
如果你在寻找 **ExtraDock 的免费开源替代方案（Free & Open-Source ExtraDock Alternative）**，RightSideDock 走的是**开箱即用、克制精简**的路线：没有繁琐的配置流程、没有花哨冗余的多栏堆砌，也完全免费（MIT 开源）。装好即可直接从聚焦搜索或主 Dock 拖入常用应用与文件夹，双击顶部横条可随时开启/关闭自动隐藏，专注把一条原生侧边副 Dock 做到顺手轻量。

> Looking for a **free, open-source ExtraDock alternative** for macOS? RightSideDock is designed to be minimal, restrained, and ready out of the box—built with pure native AppKit (zero dependencies, MIT licensed) without heavy configuration or paywalls.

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

---

## 联系与反馈 · Contact

- **GitHub Issues**：https://github.com/ClarkDT/RightSideDock/issues
- **Email**：[tangzengchen@gmail.com](mailto:tangzengchen@gmail.com)

---

## License

Released under the [MIT License](LICENSE).
