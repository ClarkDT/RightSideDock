# RightSideDock

轻量、原生的 macOS 侧边副 Dock（纯 AppKit 编写，零第三方依赖，不占用系统主 Dock 与 ⌘Tab 切换器）。

适用于将高频生产力工具（AI 助手、终端、代码编辑器、设计软件、常用项目文件夹与网址）与系统主 Dock 分离管理，随叫随到、不打断当前窗口焦点。

---

## 核心特性

- **极简毛玻璃视觉**：原生 `NSVisualEffectView (.hudWindow)` 材质，圆角与柔和投影分离渲染，不抢前台窗口键盘焦点。
- **丰富的固定条目**：
  - **应用程序（`.app`）**：底部 `⋯` 实时搜索（支持应用名与 Bundle ID）、从 Finder 拖入 `.app`，或**直接从 macOS 系统主 Dock 将图标拖过来“搬家”**（自动按落点槽位插入，释放主 Dock 空间）。
  - **常用文件夹**：点击弹出轻量层级目录浏览器（支持进入子目录、`⌘+点击` 在 Finder 中定位），也可将项目文件夹直接拖到编辑器图标上打开（按住 `⌥` 拖入则固定文件夹本身）。
  - **常用网址**：从浏览器地址栏拖入链接或通过 `⋯ → 网址…` 添加，自动生成专属图标。
  - **分组分隔线**：随时插入、拖拽移动或拖出移除分隔线，清晰归类不同工作流。
- **顺手的高效交互**：
  - **直接拖拽换边与对齐**：按住副 Dock 顶部横条或任意空白处即可自由拖动（带目标边缘半透明吸附预览），松手自动平滑吸附到屏幕**左/右侧**及**偏上/居中/偏下**位置，跨屏拖放可固定到对应显示器。
  - **清爽分层的右键菜单**：右键应用/文件夹/网址仅展示该条目的专属操作（按住 `⌥` 可将「退出」切换为「强制退出…」）；右键副 Dock 空白处或 `⋯` 展示全局菜单（含「停靠位置」快捷子菜单、自动隐藏、设置与退出）。
  - **再次点击隐藏**：点击当前已在最前面的应用图标时自动将其隐藏（类似 `⌘H`，可在设置中开关）。
  - **拖拽排序与拖出移除**：长按上下拖动即可丝滑重排（运行指示点同步动画）；拖出副 Dock 外松手即带消失动画移除。
  - **拖放文件打开**：将任意文件从 Finder 拖到副 Dock 的应用图标上即可用该应用打开。
- **零空闲轮询自动隐藏 & 全局热键**：
  - 纯事件驱动 + 单次延迟定时器，静止时 CPU 零轮询唤醒。
  - 内置原生 Carbon 全局热键（默认 **`⌃⌥D`**，无需授予“辅助功能”权限），一键展开固定或收起副 Dock。
- **全方位个性化设置与备份**：
  - 右键「设置…」支持清爽两页签管理：实时调节图标大小（`28–56 pt`）、间距、屏幕边距、悬停放大倍率。
  - 支持停靠在**屏幕右侧 / 屏幕左侧**，垂直**偏上 / 居中 / 偏下**，以及**主显示器 / 跟随鼠标所在屏幕 / 指定显示器**。
  - 支持将应用列表与全部参数一键**导出 / 导入为 `.json` 备份文件**，换机或分享配置即刻恢复。
  - 支持「登录时启动」（基于 macOS 13+ `SMAppService`）。

---

## 系统要求

- macOS 13.0（Ventura）或更高版本
- 若从源码构建：需安装 Xcode Command Line Tools（`xcode-select --install`）

---

## 快速安装与构建

### 方式一：从源码一键构建并安装（推荐）

```bash
git clone <repo-url> RightSideDock
cd RightSideDock
./build.sh --install
```

该脚本会：
1. 编译 `Sources/*.swift` 并运行内置 `--self-test` 自测套件；
2. 自动绘制并生成多分辨率 `AppIcon.icns`；
3. 组装并签名 `RightSideDock.app`，复制到 `~/Applications/RightSideDock.app` 后自动启动。

### 方式二：打包分享给朋友（生成 `.zip` 发行包）

```bash
./build.sh --release
```

会在项目根目录生成 `RightSideDock-v<版本号>-macos-<架构>.zip`，可直接发给朋友或上传至 GitHub Releases。

> **给朋友安装时的首次打开提示（Gatekeeper）**
> 本项目默认使用本地 Ad-hoc 签名，未绑定付费 Apple Developer 证书公证。朋友下载解压后若遇到系统提示“无法验证开发者 / 已损坏”，只需将 `RightSideDock.app` 放入 `~/Applications` 或 `/Applications` 后在终端执行一次：
> ```bash
> xattr -cr ~/Applications/RightSideDock.app
> open ~/Applications/RightSideDock.app
> ```
> 或在「系统设置 → 隐私与安全性」底部点击「仍要打开」即可。

---

## 常用操作速查

| 操作 | 说明 |
| --- | --- |
| 点击底部 `⋯` | 搜索添加应用、添加文件夹、添加网址、添加分隔线、打开设置 |
| 按快捷键 `⌃⌥D` | 全局展开 / 收起副 Dock（可在「设置…」中录制新热键或清除） |
| 按住顶部横条或空白处拖动 | 将副 Dock 直接移到屏幕左/右侧、偏上/居中/偏下或另一块显示器 |
| 拖拽图标上下移动 | 调整排列顺序 |
| 将图标拖出副 Dock 外松手 | 从副 Dock 移除该条目 |
| 从 Finder 拖文件到应用图标上 | 使用对应应用打开该文件 |
| 从系统主 Dock 拖图标到副 Dock 松手 | 将应用/文件夹/网址直接移入副 Dock 指定槽位（首次拖入会引导开启「辅助功能」权限） |
| 从 Finder 拖入 `.app` / 浏览器拖入网址 | 直接插入到副 Dock 对应槽位 |
| 按住 `⌥` 从 Finder 拖入文件夹（或拖到空白处） | 将文件夹固定到副 Dock |
| 右键点击某个图标 | 打开/浏览、显示/隐藏/置于前台、退出（按住 `⌥` 强制退出）、移除等条目专属操作 |
| 右键点击空白处或 `⋯` | 添加条目、切换停靠位置、自动隐藏、开机自启、打开设置、退出副 Dock |

---

## 项目结构

```text
RightSideDock/
├── VERSION                      # 单一版本号源（供 build.sh 与运行时校验）
├── build.sh                     # 编译、自测、图标生成、.app 打包与安装/发布脚本
├── Sources/
│   ├── main.swift               # 入口参数处理、AppDelegate、多屏与侧边定位、自适应监听
│   ├── DockModels.swift         # 条目模型（应用/文件夹/网址/分隔线）与旧版配置兼容解码
│   ├── DockSettings.swift       # 外观/位置/自动隐藏/热键配置模型与 JSON 导入导出备份
│   ├── DockStore.swift          # UserDefaults 持久化存储、已安装应用扫描与目录变更监听
│   ├── DockVisibility.swift     # 自动隐藏与热键锁定纯状态机
│   ├── DockViews.swift          # 毛玻璃悬浮面板、条目按钮、拖拽交互与上下文菜单
│   ├── PreferencesWindow.swift  # 原生图形化「设置…」窗口与备份入口
│   ├── AppFocus.swift           # 非激活面板与设置窗口的前后台焦点切换/归还辅助
│   ├── SystemDockDrag.swift     # 系统主 Dock 图标拖入识别（AXUIElement + 零开销按下过滤）
│   ├── AccessibilityGuideWindow.swift # 带可拖拽应用图标的悬浮「辅助功能」授权向导窗口
│   ├── StatusBarController.swift # 顶部系统菜单栏模板小图标与快捷控制菜单
│   ├── AppPicker.swift          # 「+」应用实时搜索（中英/拼音）与快捷添加弹窗
│   ├── FolderPopover.swift      # 固定文件夹的层级目录浏览弹窗
│   ├── HotKeyManager.swift      # Carbon 全局热键注册与快捷键录制按钮
│   └── SelfTest.swift           # 无界面自动化逻辑自测套件（`./RightSideDock --self-test`）
└── tools/
    └── make_icon.swift          # 纯代码矢量绘制生成 AppIcon.icns
```

---

## 开发与自测

```bash
# 仅构建并运行全部自测
./build.sh

# 单独运行自测或查看版本
./RightSideDock --self-test
./RightSideDock --version
```

---

## 许可证

[MIT License](LICENSE)
