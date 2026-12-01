import Cocoa
import ServiceManagement

/// Native macOS menu bar (status bar) icon and quick-control menu for RightSideDock.
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    var currentSettings: (() -> DockSettings)?
    var isCollapsed: (() -> Bool)?
    var onToggleVisibility: (() -> Void)?
    var onOpenAddPopover: (() -> Void)?
    var onUpdatePosition: ((DockEdge?, DockVerticalAlignment?) -> Void)?
    var onToggleAutoHide: (() -> Void)?
    var onOpenPreferences: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        menu.delegate = self
        statusItem.menu = menu
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.toolTip = "RightSideDock"
            button.setAccessibilityLabel(tr("RightSideDock 菜单栏控制", "RightSideDock Menu Bar Controls"))
        }
        updateIcon(for: .right)
    }

    func updateIcon(for edge: DockEdge) {
        statusItem.button?.image = Self.makeTemplateIcon(edge: edge)
    }

    /// Draws an 18×18 pt crisp monochrome template icon: a rounded screen outline with a
    /// docked side pill that mirrors the current left/right edge.
    static func makeTemplateIcon(edge: DockEdge) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Outer rounded screen frame
            let frameRect = NSRect(x: 1.75, y: 3.0, width: 14.5, height: 12.0)
            let framePath = NSBezierPath(roundedRect: frameRect, xRadius: 2.8, yRadius: 2.8)
            framePath.lineWidth = 1.35
            framePath.stroke()

            // Side Dock pill inside the frame
            let pillW: CGFloat = 2.6
            let pillH: CGFloat = 7.4
            let pillX: CGFloat = edge == .right
                ? frameRect.maxX - 2.1 - pillW
                : frameRect.minX + 2.1
            let pillY = frameRect.midY - pillH / 2
            let pillRect = NSRect(x: pillX, y: pillY, width: pillW, height: pillH)
            NSBezierPath(roundedRect: pillRect, xRadius: pillW / 2, yRadius: pillW / 2).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        let settings = currentSettings?() ?? DockSettings()
        let collapsed = isCollapsed?() ?? false

        let toggleTitle = collapsed
            ? tr("展开副 Dock", "Show Side Dock")
            : tr("收起副 Dock", "Hide Side Dock")
        let toggleSuffix = settings.hotkey.map { "  (\($0.displayString))" } ?? ""
        let toggleVis = menu.addItem(
            withTitle: toggleTitle + toggleSuffix,
            action: #selector(toggleVisibilityClicked),
            keyEquivalent: ""
        )
        toggleVis.target = self

        menu.addItem(.separator())

        let addItem = menu.addItem(
            withTitle: tr("添加应用 / 文件夹 / 网址…", "Add App / Folder / URL…"),
            action: #selector(openAddClicked),
            keyEquivalent: ""
        )
        addItem.target = self

        let posTitle = tr("停靠位置", "Dock Position")
        let posItem = NSMenuItem(title: posTitle, action: nil, keyEquivalent: "")
        let posSubmenu = NSMenu(title: posTitle)
        for edge in [DockEdge.left, .right] {
            let item = posSubmenu.addItem(withTitle: edge.title, action: #selector(selectEdge(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = edge.rawValue
            item.state = settings.edge == edge ? .on : .off
        }
        posSubmenu.addItem(.separator())
        for align in DockVerticalAlignment.allCases {
            let item = posSubmenu.addItem(withTitle: align.title, action: #selector(selectAlignment(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = align.rawValue
            item.state = settings.verticalAlignment == align ? .on : .off
        }
        posItem.submenu = posSubmenu
        menu.addItem(posItem)

        let autoHide = menu.addItem(withTitle: tr("自动隐藏", "Auto-Hide"), action: #selector(toggleAutoHideClicked), keyEquivalent: "")
        autoHide.target = self
        autoHide.state = settings.autoHide ? .on : .off

        if Bundle.main.bundleIdentifier != nil {
            let login = menu.addItem(withTitle: tr("登录时启动", "Launch at Login"), action: #selector(toggleLoginItemClicked), keyEquivalent: "")
            login.target = self
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }

        menu.addItem(.separator())

        let prefs = menu.addItem(withTitle: tr("设置…", "Settings…"), action: #selector(openPrefsClicked), keyEquivalent: ",")
        prefs.target = self

        let checkUpdates = menu.addItem(withTitle: tr("检查更新…", "Check for Updates…"), action: #selector(checkUpdatesClicked), keyEquivalent: "")
        checkUpdates.target = self

        let quit = menu.addItem(withTitle: tr("退出 RightSideDock", "Quit RightSideDock"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
    }

    @objc private func toggleVisibilityClicked() { onToggleVisibility?() }
    @objc private func openAddClicked() { onOpenAddPopover?() }
    @objc private func toggleAutoHideClicked() { onToggleAutoHide?() }
    @objc private func openPrefsClicked() { onOpenPreferences?() }
    @objc private func checkUpdatesClicked() { UpdateChecker.shared.checkForUpdates() }

    @objc private func selectEdge(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let edge = DockEdge(rawValue: raw) else { return }
        onUpdatePosition?(edge, nil)
    }

    @objc private func selectAlignment(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let align = DockVerticalAlignment(rawValue: raw) else { return }
        onUpdatePosition?(nil, align)
    }

    @objc private func toggleLoginItemClicked() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSLog("RightSideDock: login item: %@", error.localizedDescription)
        }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
