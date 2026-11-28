import Cocoa
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = DockStore()
    private var settings = DockSettings.load()
    private var panel: FloatingDockPanel?
    private var dock: RightSideDockView?
    private var prefsController: PreferencesWindowController?
    private var accessibilityGuide: AccessibilityGuideWindowController?
    private var statusBarController: StatusBarController?
    private var settingsSaveWork: DispatchWorkItem?
    private let hotKeyManager = HotKeyManager()
    private let systemDockDragMonitor = SystemDockDragMonitor()
    private let snapPreview = SnapPreviewOverlay()
    private var suppressAutoPosition = false

    private var collapseTimer: Timer?
    private var scheduledCollapseDeadline: TimeInterval?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var lastMouseProcessTime: TimeInterval = 0
    private var trailingMouseWork: DispatchWorkItem?
    private var visibility = DockVisibility()
    private var dockScreen: NSScreen?
    private var collapsed = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.preference = settings.language
        NSApp.setActivationPolicy(.accessory)
        installStandardEditingMenu()

        let dock = RightSideDockView(store: store, settings: settings)
        let panel = FloatingDockPanel(contentRect: dock.frame)
        panel.contentView = dock
        self.dock = dock
        self.panel = panel

        dock.onLayoutChange = { [weak self] in
            guard let self, !self.suppressAutoPosition else { return }
            self.positionPanel()
        }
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
        dock.updatePositionFromMenu = { [weak self] newEdge, newAlign in
            guard let self else { return }
            var updated = self.settings
            if let newEdge { updated.edge = newEdge }
            if let newAlign { updated.verticalAlignment = newAlign }
            self.applySettings(updated, animatePosition: true)
        }
        dock.onPanelDragMoved = { [weak self] barFrame in
            self?.handlePanelDragMoved(barFrame: barFrame)
        }
        dock.onPanelDragEnded = { [weak self] barFrame in
            self?.handlePanelDragEnded(barFrame: barFrame)
        }
        dock.openPreferences = { [weak self] previous in
            self?.showPreferences(restoringFocusTo: previous)
        }

        hotKeyManager.onTrigger = { [weak self] in
            guard let self else { return }
            self.visibility.toggleByHotkey(
                autoHideEnabled: self.settings.autoHide,
                currentlyCollapsed: self.collapsed
            )
            self.updatePointerMonitors()
            self.updateVisibility()
        }
        hotKeyManager.register(settings.hotkey)
        configureStatusBar()
        configureSystemDockDragMonitor()

        positionPanel()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        updatePointerMonitors()
        updateVisibility()

        // Pre-build the Settings window and warm the installed-apps cache once idle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.makePreferencesControllerIfNeeded()
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
            _ = InstalledApp.scan()
        }
    }

    /// Installs standard App & Edit menus (invisible in `.accessory` mode) so `⌘V`, `⌘C`,
    /// `⌘X`, `⌘A`, `⌘Z`, `⌘W`, `⌘,`, and `⌘Q` work inside search fields, dialogs, and Settings.
    private func installStandardEditingMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let prefsItem = appMenu.addItem(withTitle: tr("设置…", "Settings…"), action: #selector(openPreferencesShortcut), keyEquivalent: ",")
        prefsItem.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: tr("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: tr("退出 RightSideDock", "Quit RightSideDock"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: tr("编辑", "Edit"))
        editMenu.addItem(withTitle: tr("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: tr("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: tr("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: tr("复制", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: tr("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: tr("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func openPreferencesShortcut() {
        showPreferences(restoringFocusTo: AppFocus.frontmostOtherApp())
    }

    private func applySettings(
        _ updated: DockSettings,
        fromPreferences: Bool = false,
        animatePosition: Bool = false
    ) {
        var normalized = updated
        normalized.clamp()
        let old = settings
        settings = normalized
        L10n.preference = settings.language
        scheduleSettingsSave()
        if normalized.hotkey != old.hotkey {
            hotKeyManager.register(settings.hotkey)
        }
        let languageChanged = (normalized.language != old.language)
        if languageChanged {
            InstalledApp.invalidateCache()
            installStandardEditingMenu()
            dock?.refreshLocalizedChrome()
            dock?.rebuildIcons()
            accessibilityGuide?.rebuildForLanguageChange()
            DispatchQueue.global(qos: .utility).async { _ = InstalledApp.scan() }
        }
        suppressAutoPosition = true
        dock?.applySettings(settings)
        suppressAutoPosition = false
        statusBarController?.updateIcon(for: settings.edge)
        if !fromPreferences {
            prefsController?.refresh(with: settings)
        }
        positionPanel(animated: animatePosition)
        updatePointerMonitors()
        updateVisibility()
    }

    /// Slider drags publish many changes per second; coalesce the UserDefaults writes.
    private func scheduleSettingsSave() {
        settingsSaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.settingsSaveWork = nil
            self.settings.save(to: self.store.defaults)
        }
        settingsSaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let pending = settingsSaveWork {
            pending.cancel()
            settings.save(to: store.defaults)
        }
    }

    /// Builds the Settings window ahead of time (when idle) so the first open is instant.
    private func makePreferencesControllerIfNeeded() {
        guard prefsController == nil else { return }
        let controller = PreferencesWindowController(
            settings: settings,
            onSettingsChanged: { [weak self] newSettings in
                self?.applySettings(newSettings, fromPreferences: true)
            },
            onExportBackup: { [weak self] hostWindow in
                self?.exportBackup(from: hostWindow)
            },
            onImportBackup: { [weak self] hostWindow in
                self?.importBackup(from: hostWindow)
            },
            onOpenAccessibilityGuide: { [weak self] in
                self?.showAccessibilityGuide()
            }
        )
        controller.onVisibilityChanged = { [weak self] _ in
            self?.updateVisibility()
        }
        prefsController = controller
    }

    private func showPreferences(restoringFocusTo previous: NSRunningApplication? = nil) {
        makePreferencesControllerIfNeeded()
        prefsController?.refresh(with: settings)
        prefsController?.present(restoringFocusTo: previous)
    }

    private func exportBackup(from hostWindow: NSWindow) {
        let savePanel = NSSavePanel()
        savePanel.title = tr("导出 RightSideDock 配置", "Export RightSideDock Configuration")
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
        openPanel.title = tr("导入 RightSideDock 配置", "Import RightSideDock Configuration")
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
                self.dock?.invalidateIconCache()
                self.dock?.rebuildIcons()
                self.applySettings(backup.settings)
            } catch {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = tr("无法导入配置文件", "Cannot Import Configuration")
                alert.informativeText = error.localizedDescription
                alert.beginSheetModal(for: hostWindow)
            }
        }
    }

    // MARK: Top Menu Bar Status Icon

    private func configureStatusBar() {
        let controller = StatusBarController()
        controller.updateIcon(for: settings.edge)
        controller.currentSettings = { [weak self] in self?.settings ?? DockSettings() }
        controller.isCollapsed = { [weak self] in self?.collapsed ?? false }
        controller.onToggleVisibility = { [weak self] in
            guard let self else { return }
            self.visibility.toggleByHotkey(
                autoHideEnabled: self.settings.autoHide,
                currentlyCollapsed: self.collapsed
            )
            self.updatePointerMonitors()
            self.updateVisibility()
        }
        controller.onOpenAddPopover = { [weak self] in
            guard let self else { return }
            if self.collapsed {
                self.visibility.toggleByHotkey(
                    autoHideEnabled: self.settings.autoHide,
                    currentlyCollapsed: true
                )
                self.updateVisibility()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.dock?.handleMoreClick()
            }
        }
        controller.onUpdatePosition = { [weak self] newEdge, newAlign in
            guard let self else { return }
            var updated = self.settings
            if let newEdge { updated.edge = newEdge }
            if let newAlign { updated.verticalAlignment = newAlign }
            self.applySettings(updated, animatePosition: true)
        }
        controller.onToggleAutoHide = { [weak self] in
            guard let self else { return }
            self.settings.autoHide.toggle()
            self.applySettings(self.settings)
        }
        controller.onOpenPreferences = { [weak self] in
            self?.showPreferences(restoringFocusTo: AppFocus.frontmostOtherApp())
        }
        statusBarController = controller
    }

    // MARK: System Main Dock -> RightSideDock Drag (Keep Original Icon in Main Dock)

    private func configureSystemDockDragMonitor() {
        systemDockDragMonitor.isPointInsideOwnPanel = { [weak self] pt in
            guard let self, !self.collapsed, let panel = self.panel else { return false }
            let pad = DockSettings.outerShadowPadding
            return panel.frame.insetBy(dx: pad, dy: pad).contains(pt)
        }
        systemDockDragMonitor.shouldAcceptDropAtPoint = { [weak self] pt in
            guard let self, !self.collapsed, let panel = self.panel else { return false }
            return panel.frame.insetBy(dx: 4, dy: 4).contains(pt)
        }
        systemDockDragMonitor.onDragMoved = { [weak self] screenPoint, _ in
            guard let self else { return }
            if self.needsPointerTracking {
                self.handlePointerEvent()
            }
            guard !self.collapsed, let panel = self.panel, let dock = self.dock else {
                self.dock?.clearSystemDockDropPreview()
                return
            }
            if panel.frame.insetBy(dx: 4, dy: 4).contains(screenPoint) {
                dock.updateSystemDockDropPreview(atScreenPoint: screenPoint)
            } else {
                dock.clearSystemDockDropPreview()
            }
        }
        systemDockDragMonitor.onDragEnded = { [weak self] screenPoint, session, crossedThreshold in
            guard let self, let panel = self.panel, let dock = self.dock else { return }
            dock.clearSystemDockDropPreview()
            guard crossedThreshold, !self.collapsed,
                  panel.frame.insetBy(dx: 4, dy: 4).contains(screenPoint) else { return }
            switch session {
            case let .resolved(entry, _):
                dock.acceptSystemDockDrop(entry, atScreenPoint: screenPoint)
            case .needsPermission:
                self.showAccessibilityGuide()
            }
        }
        systemDockDragMonitor.start()
    }

    private func showAccessibilityGuide() {
        if accessibilityGuide == nil {
            let guide = AccessibilityGuideWindowController()
            guide.onAuthorized = { [weak self] in
                self?.prefsController?.refreshAccessibilityStatus()
            }
            guide.onVisibilityChanged = { [weak self] _ in
                self?.updateVisibility()
            }
            accessibilityGuide = guide
        }
        accessibilityGuide?.present(autoOpenSettings: true)
    }

    // MARK: Drag-to-Snap Panel Movement (referenced to the Dock bar's midpoint)

    private func targetScreen(forBarFrame barFrame: NSRect) -> NSScreen? {
        let screens = NSScreen.screens
        let barCenter = NSPoint(x: barFrame.midX, y: barFrame.midY)
        if let idx = DockSettings.closestScreenIndex(for: barCenter, screenFrames: screens.map(\.frame)) {
            return screens[idx]
        }
        return dockScreen ?? resolveTargetScreen()
    }

    private func handlePanelDragMoved(barFrame: NSRect) {
        guard let panel, let targetScreen = targetScreen(forBarFrame: barFrame) else { return }
        let snapped = DockSettings.snappedPosition(forBarFrame: barFrame, in: targetScreen.visibleFrame)
        var previewSettings = settings
        previewSettings.edge = snapped.edge
        previewSettings.verticalAlignment = snapped.alignment
        let clampedHeight = min(barFrame.height, targetScreen.visibleFrame.height)
        let targetFrame = previewSettings.openFrame(visibleFrame: targetScreen.visibleFrame, height: clampedHeight)
        let pad = DockSettings.outerShadowPadding
        snapPreview.show(visualRect: targetFrame.insetBy(dx: pad, dy: pad), below: panel)
    }

    private func handlePanelDragEnded(barFrame: NSRect) {
        snapPreview.hide()
        let screens = NSScreen.screens
        guard let targetScreen = targetScreen(forBarFrame: barFrame) else {
            positionPanel(animated: true)
            return
        }
        let snapped = DockSettings.snappedPosition(forBarFrame: barFrame, in: targetScreen.visibleFrame)
        var updated = settings
        updated.edge = snapped.edge
        updated.verticalAlignment = snapped.alignment
        if updated.screenMode != .mouse {
            if targetScreen === screens.first {
                updated.screenMode = .primary
            } else if let id = targetScreen.displayID {
                updated.screenMode = .specific(displayID: id, name: targetScreen.localizedName)
            }
        }
        collapsed = false
        panel?.ignoresMouseEvents = false
        applySettings(updated, animatePosition: true)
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

    private func positionPanel(animated: Bool = false) {
        guard let screen = resolveTargetScreen(), let panel, let dock else { return }
        if dock.panelDragActive, !animated { return }
        dockScreen = screen
        let height = dock.panelHeight(maximum: screen.visibleFrame.height)
        var frame = openFrame(on: screen, height: height)
        if collapsed {
            frame.origin.x = collapsedOriginX(on: screen)
        }
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = max(0.16, settings.animationDuration)
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(frame, display: true)
                panel.animator().alphaValue = collapsed ? 0 : 1
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }

    // MARK: Event-Driven Auto-Hide & One-Shot Collapse Timer (Zero Idle Polling)

    private var needsPointerTracking: Bool {
        settings.autoHide || settings.screenMode == .mouse
    }

    private func updatePointerMonitors() {
        guard needsPointerTracking else {
            collapseTimer?.invalidate()
            collapseTimer = nil
            scheduledCollapseDeadline = nil
            trailingMouseWork?.cancel()
            trailingMouseWork = nil
            if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
            if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
            globalMouseMonitor = nil
            localMouseMonitor = nil
            return
        }
        guard globalMouseMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseUp, .rightMouseUp, .otherMouseUp
        ]
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            self?.handlePointerEvent()
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handlePointerEvent()
            return event
        }
    }

    /// Coalesces high-frequency mouse streams to <= 60 Hz with a guaranteed trailing check
    /// so flicking the pointer straight to the screen edge never misses the final position.
    private func handlePointerEvent() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastMouseProcessTime >= 0.016 {
            trailingMouseWork?.cancel()
            trailingMouseWork = nil
            lastMouseProcessTime = now
            updateVisibility()
        } else if trailingMouseWork == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.trailingMouseWork = nil
                self.lastMouseProcessTime = ProcessInfo.processInfo.systemUptime
                self.updateVisibility()
            }
            trailingMouseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016, execute: work)
        }
    }

    private func scheduleCollapseTimer(deadline: TimeInterval?, now: TimeInterval) {
        guard let deadline, !collapsed else {
            collapseTimer?.invalidate()
            collapseTimer = nil
            scheduledCollapseDeadline = nil
            return
        }
        if let current = scheduledCollapseDeadline, abs(current - deadline) < 0.005, collapseTimer != nil {
            return
        }
        collapseTimer?.invalidate()
        scheduledCollapseDeadline = deadline
        let delay = max(0.01, deadline - now + 0.01)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.collapseTimer = nil
            self.scheduledCollapseDeadline = nil
            self.updateVisibility()
        }
        timer.tolerance = min(0.05, delay * 0.15)
        RunLoop.main.add(timer, forMode: .common)
        collapseTimer = timer
    }

    private func updateVisibility() {
        guard let panel, let dock else { return }
        if dock.panelDragActive {
            scheduleCollapseTimer(deadline: nil, now: 0)
            return
        }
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
        }

        let pointerInZone = edgeStrip.contains(pointer) || (!collapsed && dockAndBuffer.contains(pointer))
        let interactionOpen = dock.hasOpenInteraction
            || (prefsController?.isWindowShown == true)
            || (accessibilityGuide?.isWindowShown == true)
        let now = ProcessInfo.processInfo.systemUptime

        let hide = visibility.shouldCollapse(
            enabled: settings.autoHide,
            collapseDelay: settings.collapseDelay,
            pointerInZone: pointerInZone,
            interactionOpen: interactionOpen,
            mousePressed: NSEvent.pressedMouseButtons != 0,
            now: now
        )
        setCollapsed(hide, on: screen)
        scheduleCollapseTimer(deadline: visibility.pendingCollapseTime, now: now)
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
