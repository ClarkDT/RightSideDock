import Cocoa
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = DockStore()
    private var settings = DockSettings.load()
    private var panel: FloatingDockPanel?
    private var dock: RightSideDockView?
    private var prefsController: PreferencesWindowController?
    private let hotKeyManager = HotKeyManager()

    private var timer: Timer?
    private var currentPollInterval: TimeInterval = 0
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var visibility = DockVisibility()
    private var dockScreen: NSScreen?
    private var collapsed = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installStandardEditingMenu()

        let dock = RightSideDockView(store: store, settings: settings)
        let panel = FloatingDockPanel(contentRect: dock.frame)
        panel.contentView = dock
        self.dock = dock
        self.panel = panel

        dock.onLayoutChange = { [weak self] in self?.positionPanel() }
        dock.onInteractionChange = { [weak self] in self?.updateVisibility() }
        dock.onItemActivated = { [weak self] in
            self?.visibility.dismissHotkeyPin()
            self?.updateVisibility()
        }
        dock.toggleAutoHide = { [weak self] in
            guard let self else { return }
            self.settings.autoHide.toggle()
            self.applySettings(self.settings)
        }
        dock.openPreferences = { [weak self] in
            self?.showPreferences()
        }

        hotKeyManager.onTrigger = { [weak self] in
            guard let self else { return }
            self.visibility.toggleByHotkey(
                autoHideEnabled: self.settings.autoHide,
                currentlyCollapsed: self.collapsed
            )
            self.updatePollingTimer(nearEdge: true)
            self.updateVisibility()
        }
        hotKeyManager.register(settings.hotkey)

        positionPanel()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        updatePollingTimer()
        updateVisibility()
    }

    /// Installs standard App & Edit menus (invisible in `.accessory` mode) so `⌘V`, `⌘C`,
    /// `⌘X`, `⌘A`, `⌘Z`, `⌘W`, `⌘,`, and `⌘Q` work inside search fields, dialogs, and Settings.
    private func installStandardEditingMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let prefsItem = appMenu.addItem(withTitle: "设置…", action: #selector(openPreferencesShortcut), keyEquivalent: ",")
        prefsItem.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "退出 RightSideDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func openPreferencesShortcut() {
        showPreferences()
    }

    private func applySettings(_ updated: DockSettings) {
        var normalized = updated
        normalized.clamp()
        settings = normalized
        settings.save(to: store.defaults)
        hotKeyManager.register(settings.hotkey)
        dock?.applySettings(settings)
        prefsController?.refresh(with: settings)
        positionPanel()
        updatePollingTimer(nearEdge: true)
        updateVisibility()
    }

    private func showPreferences() {
        if prefsController == nil {
            let controller = PreferencesWindowController(
                settings: settings,
                onSettingsChanged: { [weak self] newSettings in
                    self?.applySettings(newSettings)
                },
                onExportBackup: { [weak self] hostWindow in
                    self?.exportBackup(from: hostWindow)
                },
                onImportBackup: { [weak self] hostWindow in
                    self?.importBackup(from: hostWindow)
                }
            )
            controller.onVisibilityChanged = { [weak self] _ in
                self?.updateVisibility()
            }
            prefsController = controller
        }
        prefsController?.present()
    }

    private func exportBackup(from hostWindow: NSWindow) {
        let savePanel = NSSavePanel()
        savePanel.title = "导出 RightSideDock 配置"
        savePanel.nameFieldStringValue = "RightSideDock-Backup.json"
        savePanel.allowedContentTypes = [.json]
        savePanel.beginSheetModal(for: hostWindow) { [weak self] response in
            guard let self, response == .OK, let url = savePanel.url else { return }
            do {
                let backup = DockBackup.make(entries: self.store.entries, settings: self.settings)
                try backup.encodedJSON().write(to: url, options: .atomic)
            } catch {
                let alert = NSAlert(error: error)
                alert.beginSheetModal(for: hostWindow)
            }
        }
    }

    private func importBackup(from hostWindow: NSWindow) {
        let openPanel = NSOpenPanel()
        openPanel.title = "导入 RightSideDock 配置"
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.allowedContentTypes = [.json]
        openPanel.beginSheetModal(for: hostWindow) { [weak self] response in
            guard let self, response == .OK, let url = openPanel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                let backup = try DockBackup.decodeJSON(data)
                self.store.replaceAll(with: backup.entries)
                self.dock?.rebuildIcons()
                self.applySettings(backup.settings)
            } catch {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "无法导入配置文件"
                alert.informativeText = error.localizedDescription
                alert.beginSheetModal(for: hostWindow)
            }
        }
    }

    // MARK: Multi-Screen & Edge Positioning (Stage F3, F4)

    private func resolveTargetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }
        switch settings.screenMode {
        case .primary:
            return screens.first
        case .mouse:
            let pointer = NSEvent.mouseLocation
            if let underMouse = screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) {
                return underMouse
            }
            return dockScreen ?? screens.first
        case let .specific(displayID, name):
            if let byID = screens.first(where: { $0.displayID == displayID }) {
                return byID
            }
            if let byName = screens.first(where: { $0.localizedName == name }) {
                return byName
            }
            return screens.first
        }
    }

    private func openFrame(on screen: NSScreen, height: CGFloat) -> NSRect {
        settings.openFrame(visibleFrame: screen.visibleFrame, height: height)
    }

    private func collapsedOriginX(on screen: NSScreen) -> CGFloat {
        settings.collapsedOriginX(visibleFrame: screen.visibleFrame)
    }

    @objc private func screenChanged() {
        positionPanel()
        updateVisibility()
    }

    private func positionPanel() {
        guard let screen = resolveTargetScreen(), let panel, let dock else { return }
        dockScreen = screen
        let height = dock.panelHeight(maximum: screen.visibleFrame.height)
        var frame = openFrame(on: screen, height: height)
        if collapsed {
            frame.origin.x = collapsedOriginX(on: screen)
        }
        panel.setFrame(frame, display: true)
    }

    // MARK: Adaptive Polling & Auto-Hide State Machine (Stage D2, F5)

    private var needsPointerTracking: Bool {
        settings.autoHide || settings.screenMode == .mouse
    }

    private func updatePollingTimer(nearEdge: Bool = true) {
        guard needsPointerTracking else {
            timer?.invalidate()
            timer = nil
            currentPollInterval = 0
            if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
            if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
            globalMouseMonitor = nil
            localMouseMonitor = nil
            return
        }
        if globalMouseMonitor == nil {
            let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseUp, .rightMouseUp]
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                self?.updateVisibility()
            }
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                self?.updateVisibility()
                return event
            }
        }
        let desired: TimeInterval = (settings.autoHide && (!collapsed || nearEdge)) ? (1.0 / 30.0) : 0.25
        guard abs(currentPollInterval - desired) > 0.001 || timer == nil else { return }
        timer?.invalidate()
        currentPollInterval = desired
        let timer = Timer(timeInterval: desired, repeats: true) { [weak self] _ in
            self?.updateVisibility()
        }
        timer.tolerance = desired * 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func updateVisibility() {
        guard let panel, let dock else { return }
        if settings.screenMode == .mouse, !dock.hasOpenInteraction,
           let target = resolveTargetScreen(), target !== dockScreen {
            positionPanel()
        }
        guard let screen = dockScreen ?? resolveTargetScreen() else { return }

        let pointer = NSEvent.mouseLocation
        let open = openFrame(on: screen, height: panel.frame.height)
        let visible = screen.visibleFrame
        let triggerW = settings.edgeTriggerWidth

        let dockAndBuffer: NSRect
        let edgeStrip: NSRect
        let nearEdge: Bool

        switch settings.edge {
        case .right:
            let physicalEdge = screen.frame.maxX
            dockAndBuffer = NSRect(
                x: open.minX,
                y: open.minY,
                width: max(open.width, physicalEdge - open.minX),
                height: open.height
            )
            edgeStrip = NSRect(
                x: physicalEdge - triggerW + 1,
                y: visible.minY,
                width: triggerW,
                height: visible.height
            )
            nearEdge = pointer.x >= open.minX - 120 && pointer.x <= physicalEdge + 20
        case .left:
            let physicalEdge = screen.frame.minX
            dockAndBuffer = NSRect(
                x: physicalEdge,
                y: open.minY,
                width: max(open.width, open.maxX - physicalEdge),
                height: open.height
            )
            edgeStrip = NSRect(
                x: physicalEdge,
                y: visible.minY,
                width: triggerW,
                height: visible.height
            )
            nearEdge = pointer.x >= physicalEdge - 20 && pointer.x <= open.maxX + 120
        }

        let pointerInZone = edgeStrip.contains(pointer) || (!collapsed && dockAndBuffer.contains(pointer))
        let interactionOpen = dock.hasOpenInteraction || (prefsController?.isWindowShown == true)

        let hide = visibility.shouldCollapse(
            enabled: settings.autoHide,
            collapseDelay: settings.collapseDelay,
            pointerInZone: pointerInZone,
            interactionOpen: interactionOpen,
            mousePressed: NSEvent.pressedMouseButtons != 0,
            now: ProcessInfo.processInfo.systemUptime
        )
        setCollapsed(hide, on: screen)
        if needsPointerTracking {
            updatePollingTimer(nearEdge: nearEdge)
        }
    }

    private func setCollapsed(_ collapsed: Bool, on screen: NSScreen) {
        guard let panel, self.collapsed != collapsed else { return }
        self.collapsed = collapsed
        var frame = openFrame(on: screen, height: panel.frame.height)
        if collapsed {
            frame.origin.x = collapsedOriginX(on: screen)
        }
        panel.ignoresMouseEvents = collapsed
        NSAnimationContext.runAnimationGroup { context in
            context.duration = settings.animationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = collapsed ? 0 : 1
        }
    }
}

if CommandLine.arguments.contains("--version") {
    let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? appDefaultVersion
    print("RightSideDock \(version)")
    exit(0)
}

if CommandLine.arguments.contains("--self-test") {
    exit(SelfTest.run() ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
