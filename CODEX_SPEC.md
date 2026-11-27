# RightSideDock — Codex Implementation & Iteration Spec

## 1. Goal & Engineering Constraints
- Build a native macOS right-side secondary Dock using **AppKit** (`Cocoa`) in a **single-file `main.swift`** compiled directly via `swiftc` (`swiftc main.swift -o RightSideDock`).
- Do **not** convert into a complex multi-file `.xcodeproj` or mix SwiftUI unless explicitly asked; keep compile/run fast and self-contained.
- Keep `NSApp.setActivationPolicy(.accessory)` so it stays out of the standard Dock and App Switcher, and keep the floating panel non-activating (`canBecomeKey = false`, `canBecomeMain = false` on the Dock panel itself) so clicking an app icon does not steal focus awkwardly or break workflow rhythm.

## 2. Locked Visual & Layout Contract (Stage A Baseline)
- **Positioning**: Anchored to the right edge of `NSScreen.main?.visibleFrame` with a **16pt** right breathing margin (`rightMargin = 16`), vertically centered (`midY`), visual Dock width **60pt**, plus outer shadow padding (`14pt`) so shadows are not clipped.
- **Material & Corners**:
  - Outer container handles soft drop shadow (`shadowOpacity ~ 0.28`, `shadowRadius ~ 12`) without `masksToBounds`.
  - Inner `NSVisualEffectView` uses `.behindWindow` blending, `.hudWindow` material, `.active` state, **20pt** `cornerRadius`, `masksToBounds = true`, and subtle `0.5pt` light border (`white.withAlphaComponent(0.22)`).
- **Minimalist Controls**:
  - Vertical stack of app icon buttons (`40x40pt` hit area, `38x38pt` icon), subtle horizontal separator, and a compact low-contrast `⋯` (`ellipsis`) trigger button at the bottom (`24x20pt`, muted default alpha, brightens on hover, no heavy circular "+" button).
- **Known Pitfalls Fixed in Stage A**:
  - `CALayer` does **not** have `.animator()`; animate `layer.transform` or use `CABasicAnimation` / `NSAnimationContext` properly.
  - Ensure `appsStackView` has explicit vertical hugging/compression priorities (`required`) and `layoutSubtreeIfNeeded()` runs before reading `fittingSize.height`, otherwise the panel can stretch vertically or clip/shift icons.

## 3. Stage B Deliverables (Next Milestone)
Implement the functional layer cleanly on top of the verified visual shell:

1. **App Search & Add Popover (`NSPopover`)**:
   - Clicking `⋯` opens a lightweight `NSPopover` anchored to the left (`minX`) of `moreButton`.
   - Include a live search field (`NSSearchField`) and a scrollable list/table of installed `.app` bundles scanned from `/Applications`, `/System/Applications` (where applicable), and `~/Applications` (deduplicated by bundle identifier).
   - Selecting an app appends it to the Dock (avoiding duplicates) and persists the list.

2. **Persistence (`UserDefaults`)**:
   - Persist ordered array of app bundle identifiers (and fallback paths if needed) in `UserDefaults.standard`.
   - Provide a sensible default list on first launch if no saved list exists yet.
   - Support removing an app from the Dock (e.g., right-click context menu on an icon -> "从副 Dock 移除").

3. **Auto-Hide & Interaction-State Machine**:
   - Support toggling Auto-Hide cleanly (e.g., via right-click context menu on the Dock / status icon or preference key stored in `UserDefaults`).
   - When Auto-Hide is enabled, slide/position near the right edge when idle and reveal smoothly when the pointer enters the right-edge trigger zone or Dock frame.
   - **Critical interaction locks (prevent premature hiding)**:
     - `isPopoverOpen` (true while the `⋯` search popover or context menu is open)
     - `isDragActive` (true during active drag operations, e.g. dragging files/apps or rearranging)
     - `isPointerInsideDockOrHotZone` (true while cursor is over the Dock, buffer margin, or right-edge trigger strip)
   - Only collapse when Auto-Hide is ON and none of the hold/lock conditions are active.

## 4. Verification Checklist After Editing
1. Run `swiftc ~/Desktop/RightSideDock/main.swift -o ~/Desktop/RightSideDock/RightSideDock` and confirm zero compiler errors.
2. Kill any running `RightSideDock` instance (`killall RightSideDock 2>/dev/null || true`) and launch the new binary.
3. Verify:
   - Panel stays at 20pt corner radius and 16pt right margin without vertical stretching.
   - Clicking `⋯` opens the search popover cleanly to the left without distorting the Dock layout.
   - Adding/removing apps persists across restarts.
   - Auto-hide does not trigger while the popover is open, mouse is inside/near the Dock, or a drag state is active.

## 5. Stage C (Implemented 2026-11-28)
- **Focus handling**: the `⋯` popover temporarily activates the app (`NSApp.activate()`) so the search field accepts typing, then hands focus back to the previously frontmost app on close. Same for the missing-app alert.
- **Screen**: the dock is pinned to the primary (menu-bar) display (`NSScreen.screens.first`), not `NSScreen.main`.
- **Missing apps**: dimmed icon (`restingAlpha = 0.4`), click offers removal.
- **Menu**: right-click menu has 自动隐藏 / 登录时启动 (bundle only, via `SMAppService.mainApp`) / 退出.
- **Running indicator**: 4pt white dot on the screen-edge side of each running app, updated from `NSWorkspace` launch/terminate notifications. Dots are `PassthroughView` overlays in `iconDocument` constrained to the button, so the hover scale does not move them.
- **External drops**: dropping only `.app` bundles adds them; dropping other files onto an icon opens them with that app. `externalDragActive` keeps the dock expanded during the drag.
- **Packaging**: `./build.sh` builds `RightSideDock.app` (`LSUIElement`, ad-hoc signed, bundle ID `com.rightsidedock.app`); `./build.sh --install` copies it to `~/Applications` and launches it. The bundle reads/writes the same `RightSideDock` defaults domain as the raw binary.
- In sandboxed environments, compile with `SWIFTC_FLAGS="-module-cache-path /tmp/rsd-mc" ./build.sh`.

## 6. Stage D–G (Implemented 2026-11-28, v1.0.0)
- **Modular layout**: split single-file `main.swift` into focused AppKit modules under `Sources/*.swift` compiled directly via `swiftc -O Sources/*.swift -o RightSideDock` in `./build.sh` (still zero Xcode project or third-party dependencies). Single version source in `VERSION`.
- **Stage D (Polish & Stability)**:
  - Dragging any item >24pt outside the Dock panel removes it with a `PoofEffect` animation.
  - Adaptive pointer tracking: 0 Hz when auto-hide is off (and screen mode is not `.mouse`); `NSEvent` mouse monitors + 30 Hz near-edge / 4 Hz idle fallback when active.
  - `DirectoryWatcher` monitors `/Applications` and `~/Applications` so uninstalled/reinstalled items update automatically.
  - Running indicator dots animate alongside icons during drag-reorder.
  - Vector-rendered `AppIcon.icns` generated via `tools/make_icon.swift` and bundled into `RightSideDock.app`.
- **Stage E (Productivity)**:
  - Running app context menu: 显示 / 隐藏 / 置于前台 / 退出 / 强制退出（含确认） / 在 Finder 中显示.
  - Click-active-app-to-hide (`clickActiveToHide`, default `true`).
  - Carbon global hotkey (`HotKeyManager`, default `⌃⌥D`, customizable or clearable without Accessibility permission).
  - Pinned folders (`FolderPopoverController` hierarchical browser), pinned web URLs, and draggable grouping dividers.
- **Stage F (Preferences & Backup)**:
  - Native AppKit Preferences window (`PreferencesWindowController`) controlling icon size, spacing, margin, hover scale, left/right edge, top/center/bottom alignment, primary/mouse/specific display, auto-hide timing, hotkey recording, and JSON backup import/export (`DockBackup`).
  - Lossless migration of legacy v1 `DockEntries` (`{ bundleID, path }`) and `DockAutoHide` preferences.
- **Stage G (Open-Source Release)**:
  - Added `README.md`, `CHANGELOG.md`, `LICENSE` (MIT), `VERSION`, and `./build.sh --release` (`.zip` archive packaging).
