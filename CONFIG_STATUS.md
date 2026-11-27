# RightSideDock 当前配置

记录日期 2026-11-24（北京时间）。以运行进程、当前工作区源码和本机 `RightSideDock` 偏好域为准。

## 本机配置

- 当前正在运行工作区中的 `RightSideDock`，进程 PID 为 `67314`，启动于当天 05:09:57。
- 系统为 macOS 15.8.3（24H241），可执行文件为 arm64。
- 偏好域为 `RightSideDock`，对应 `~/Library/Preferences/RightSideDock.plist`。运行进程未显示 `RIGHT_SIDE_DOCK_DEFAULTS_SUITE` 覆盖。
- 自动隐藏已开启（`DockAutoHide = true`）。
- 下表按 `DockEntries` 的持久化顺序排列，路径为已保存的回退路径。运行时优先按 Bundle ID 查找应用。

| 顺序 | 应用 | Bundle ID | 保存路径 |
| --- | --- | --- | --- |
| 1 | Gemini | `com.google.GeminiMacOS` | `/Applications/Gemini.app` |
| 2 | Muse | `com.meta.endo` | `/Applications/Muse.app` |
| 3 | Marvis | `com.tencent.mac.marvis` | `/Applications/Marvis.app` |
| 4 | MiniMax Code | `com.minimax.agent.cn` | `/Applications/MiniMax Code.app` |
| 5 | MiniMax Design | `com.minimax.hub` | `/Applications/MiniMax Design.app` |
| 6 | T3 Code (Beta) | `com.t3tools.t3code` | `/Applications/T3 Code (Beta).app` |
| 7 | Clash Verge | `io.github.clash-verge-rev.clash-verge-rev` | `/Applications/Clash Verge.app` |
| 8 | ChatGPT | `com.openai.codex` | `/Applications/ChatGPT.app` |
| 9 | Adobe Illustrator | `com.adobe.illustrator` | `/Applications/Adobe Illustrator 2027/Adobe Illustrator.app` |
| 10 | Ardot | `com.tencent.cocraft` | `/Applications/Ardot.app` |

## 当前源码

> 2026-11-28 更新：项目已初始化 Git（编译产物 `RightSideDock` 已加入 `.gitignore`）。本次新增：
> - 打开 `⋯` 搜索弹窗时临时激活本应用，确保搜索框可输入；弹窗关闭后把焦点交还给原前台应用。
> - Dock 固定在主显示器（菜单栏所在屏），不再随 `NSScreen.main` 在多屏间跳动。
> - 找不到的应用以半透明图标显示，点击后弹窗询问是否移除。
> - 右键菜单新增「退出 RightSideDock」。
> - 正在运行的应用在图标右侧显示小白点；可从 Finder 拖入 `.app` 添加，或把文件拖到图标上用该应用打开。
> - 新增 `build.sh`：生成 `RightSideDock.app`（不显示在系统 Dock，ad-hoc 签名），`--install` 安装到 `~/Applications` 并启动；`.app` 版右键菜单提供「登录时启动」。`.app` 与裸二进制共用 `RightSideDock` 偏好域，已有的应用列表不会丢。
> - **v1.0.0 更新（Stage D–G）**：源码按模块拆分至 `Sources/*.swift`（兼容旧版 `DockEntries` 与 `DockAutoHide` 配置无缝升级）；新增拖出移除动画、自适应低功耗监听、专属图标、运行中应用管理菜单、再次点击隐藏、全局热键（默认 `⌃⌥D`）、固定文件夹/网址/分隔线、图形化「设置…」窗口、JSON 配置导入导出，以及 `README.md` / `CHANGELOG.md` / `./build.sh --release` 发行包构建。
> - 下方「文件指纹」为 2026-11-24 旧快照，已过时，以 Git 提交为准。

- 单文件 Swift/AppKit，编译命令为 `swiftc main.swift -o RightSideDock`。
- 副 Dock 位于主屏幕可见区域右侧，垂直居中。可视宽度 60 pt，右边距 16 pt，圆角 20 pt，使用 `.hudWindow` 材质。
- 底部 `⋯` 可搜索并添加应用，图标右键菜单可移除应用或切换自动隐藏。搜索扫描 `/Applications`、`/System/Applications` 和 `~/Applications`。
- 自动隐藏开启时，指针移出感应区后延迟 0.35 秒收起，动画时长 0.18 秒。屏幕右侧边缘可唤出，弹窗或菜单打开时会保持展开。
- 本次快照读取了源码与偏好，未重新编译或进行界面验证。

## 文件指纹（SHA-256）

- `main.swift` · `19de3e4534d9587a35e628fec2e750d8b13a2cb98281ed4ce31ee7843e174387`
- `RightSideDock` · `49b0d154a0fb662f26011ccf8399a88aa9d6a14a9f336103e105fe987b56d8d3`
