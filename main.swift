import Cocoa
import ServiceManagement
import UniformTypeIdentifiers

// MARK: - 1. 悬停平滑放大图标按钮
private let dockReorderType = NSPasteboard.PasteboardType("com.rightsidedock.reorder")

final class DockIconButton: NSButton, NSDraggingSource {
    private var trackingArea: NSTrackingArea?
    private let hoverScale: CGFloat = 1.22
    private var isDragging = false
    /// Alpha used when not dragging (dimmed for apps that can no longer be found).
    var restingAlpha: CGFloat = 1 { didSet { if !isDragging { alphaValue = restingAlpha } } }
    var onDragStateChange: ((DockIconButton, Bool) -> Void)?
    /// Called when the icon is dropped well outside the dock (drag-out removal), with the screen point.
    var onDragOut: ((DockIconButton, NSPoint) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        guard let window, let id = identifier?.rawValue, let image else {
            super.mouseDown(with: event)
            return
        }

        highlight(true)
        defer { highlight(false) }
        let start = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let point = next.locationInWindow
            if next.type == .leftMouseUp {
                if bounds.contains(convert(point, from: nil)) { performClick(nil) }
                return
            }
            guard hypot(point.x - start.x, point.y - start.y) >= 5 else { continue }
            let item = NSPasteboardItem()
            item.setString(id, forType: dockReorderType)
            let draggingItem = NSDraggingItem(pasteboardWriter: item)
            let localPoint = convert(point, from: nil)
            draggingItem.setDraggingFrame(
                NSRect(x: localPoint.x - image.size.width / 2, y: localPoint.y - image.size.height / 2,
                       width: image.size.width, height: image.size.height),
                contents: image
            )
            isDragging = true
            animateScale(to: 1, animated: false)
            onDragStateChange?(self, true)
            let session = beginDraggingSession(with: [draggingItem], event: next, source: self)
            session.animatesToStartingPositionsOnCancelOrFail = true
            return
        }
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        isDragging = false
        onDragStateChange?(self, false)
        if operation == [], isOutsideDock(screenPoint) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.onDragOut?(self, screenPoint)
            }
        }
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        // Don't slide back to the dock when the drop will remove the icon.
        session.animatesToStartingPositionsOnCancelOrFail = !isOutsideDock(screenPoint)
    }

    private func isOutsideDock(_ screenPoint: NSPoint) -> Bool {
        guard let frame = window?.frame else { return false }
        return !frame.insetBy(dx: -24, dy: -24).contains(screenPoint)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if !isDragging { animateScale(to: hoverScale) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        animateScale(to: 1.0)
    }

    /// Visual feedback while files are dragged over this icon from another app.
    func setDropHighlight(_ on: Bool) {
        animateScale(to: on ? hoverScale : 1)
    }

    private func animateScale(to targetScale: CGFloat, animated: Bool = true) {
        guard let layer = self.layer else { return }
        let animation = CABasicAnimation(keyPath: "transform")
        animation.fromValue = layer.presentation()?.transform ?? layer.transform
        animation.duration = 0.16
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // AppKit's backing layer can use an anchor other than the view center.
        var transform = CATransform3DMakeScale(targetScale, targetScale, 1)
        transform.m41 = (1 - targetScale) * (0.5 - layer.anchorPoint.x) * layer.bounds.width
        transform.m42 = (1 - targetScale) * (0.5 - layer.anchorPoint.y) * layer.bounds.height
        layer.transform = transform
        if animated {
            layer.add(animation, forKey: "hoverScale")
        } else {
            layer.removeAnimation(forKey: "hoverScale")
        }
        CATransaction.commit()
    }
}

// MARK: - 2. 底部低调紧凑的「⋯」触发按钮（对应 HTML 原型规格）
final class MoreTriggerButton: NSButton {
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isBordered = false
        layer?.cornerRadius = 6
        layer?.backgroundColor = NSColor.clear.cgColor
        alphaValue = 0.45

        if let symbol = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "更多应用") {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .bold)
            image = symbol.withSymbolConfiguration(config)
            contentTintColor = .labelColor
        } else {
            title = "⋯"
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            animator().alphaValue = 0.95
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            animator().alphaValue = 0.45
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }
}

// MARK: - 3. 不抢主窗口焦点的悬浮面板
final class FloatingDockPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - 4. 右侧副 Dock 栏主体（20pt 圆角 + 投影与毛玻璃分离 + 底部 ⋯）
final class RightSideDockView: NSView, NSPopoverDelegate, NSMenuDelegate {
    private let shadowContainer = NSView()
    private let visualEffectView = NSVisualEffectView()
    private let appsStackView = NSStackView()
    private let iconScroll = NSScrollView()
    private let iconDocument = FlippedView()
    private var iconHeight: NSLayoutConstraint!
    private struct ReorderDrag {
        let button: DockIconButton
        var restoreIndex: Int
    }
    private var reorderDrag: ReorderDrag?
    private var dragLocation: NSPoint?
    private var dragScrollTimer: Timer?
    private let store = DockStore()
    private let popover = NSPopover()
    private var menuIsTracking = false
    private var missingIDs: Set<String> = []
    private var appFolderWatchers: [DirectoryWatcher] = []
    private var availabilityWork: DispatchWorkItem?
    private var runningDots: [String: NSView] = [:]
    private weak var dropTargetButton: DockIconButton?
    private var externalDragActive = false
    var onLayoutChange: (() -> Void)?
    var onInteractionChange: (() -> Void)?
    var toggleAutoHide: (() -> Void)?
    var isAutoHideEnabled: (() -> Bool)?
    var hasOpenInteraction: Bool {
        popover.isShown || menuIsTracking || reorderDrag != nil || externalDragActive
    }

    private let dividerView = NSBox()
    private let moreButton = MoreTriggerButton(frame: NSRect(x: 0, y: 0, width: 24, height: 20))

    private let cornerRadius: CGFloat = 20.0
    private let outerShadowPadding: CGFloat = 14.0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
        rebuildIcons()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        // 外层：负责柔和投影（不裁剪边界）
        shadowContainer.wantsLayer = true
        shadowContainer.translatesAutoresizingMaskIntoConstraints = false
        shadowContainer.layer?.cornerRadius = cornerRadius
        shadowContainer.layer?.backgroundColor = NSColor.clear.cgColor
        shadowContainer.layer?.shadowColor = NSColor.black.cgColor
        shadowContainer.layer?.shadowOpacity = 0.28
        shadowContainer.layer?.shadowRadius = 12.0
        shadowContainer.layer?.shadowOffset = NSSize(width: 0, height: -3)
        addSubview(shadowContainer)

        // 内层：负责真实毛玻璃采样与 20pt 圆角裁剪
        visualEffectView.wantsLayer = true
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.material = .hudWindow
        visualEffectView.state = .active
        visualEffectView.layer?.cornerRadius = cornerRadius
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.layer?.borderWidth = 0.5
        visualEffectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        shadowContainer.addSubview(visualEffectView)

        appsStackView.orientation = .vertical
        appsStackView.alignment = .centerX
        appsStackView.spacing = 11
        appsStackView.translatesAutoresizingMaskIntoConstraints = false
        appsStackView.setContentHuggingPriority(.required, for: .vertical)
        appsStackView.setContentCompressionResistancePriority(.required, for: .vertical)
        iconScroll.translatesAutoresizingMaskIntoConstraints = false
        iconScroll.drawsBackground = false
        iconScroll.documentView = iconDocument
        iconDocument.addSubview(appsStackView)
        registerForDraggedTypes([dockReorderType, .fileURL])
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            workspaceCenter.addObserver(self, selector: #selector(workspaceChanged(_:)), name: name, object: nil)
        }
        // Notice apps being installed, removed or moved so "missing" icons refresh by themselves.
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        appFolderWatchers = ["/Applications", home + "/Applications"].compactMap {
            DirectoryWatcher(path: $0) { [weak self] in self?.scheduleAvailabilityCheck() }
        }
        visualEffectView.addSubview(iconScroll)
        iconHeight = iconScroll.heightAnchor.constraint(equalToConstant: 0)
        iconHeight.isActive = true

        popover.behavior = .transient
        popover.delegate = self

        dividerView.boxType = .separator
        dividerView.translatesAutoresizingMaskIntoConstraints = false
        visualEffectView.addSubview(dividerView)

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.toolTip = "搜索并添加应用"
        moreButton.target = self
        moreButton.action = #selector(handleMoreClick)
        visualEffectView.addSubview(moreButton)

        NSLayoutConstraint.activate([
            shadowContainer.topAnchor.constraint(equalTo: topAnchor, constant: outerShadowPadding),
            shadowContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -outerShadowPadding),
            shadowContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: outerShadowPadding),
            shadowContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -outerShadowPadding),

            visualEffectView.topAnchor.constraint(equalTo: shadowContainer.topAnchor),
            visualEffectView.bottomAnchor.constraint(equalTo: shadowContainer.bottomAnchor),
            visualEffectView.leadingAnchor.constraint(equalTo: shadowContainer.leadingAnchor),
            visualEffectView.trailingAnchor.constraint(equalTo: shadowContainer.trailingAnchor),

            iconScroll.topAnchor.constraint(equalTo: visualEffectView.topAnchor, constant: 14),
            iconScroll.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor),
            iconScroll.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor),
            appsStackView.topAnchor.constraint(equalTo: iconDocument.topAnchor),
            appsStackView.leadingAnchor.constraint(equalTo: iconDocument.leadingAnchor),
            appsStackView.trailingAnchor.constraint(equalTo: iconDocument.trailingAnchor),

            dividerView.topAnchor.constraint(equalTo: iconScroll.bottomAnchor, constant: 10),
            dividerView.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: 15),
            dividerView.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor, constant: -15),

            moreButton.topAnchor.constraint(equalTo: dividerView.bottomAnchor, constant: 8),
            moreButton.centerXAnchor.constraint(equalTo: visualEffectView.centerXAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 24),
            moreButton.heightAnchor.constraint(equalToConstant: 20),
            moreButton.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor, constant: -10)
        ])
    }

    override func layout() {
        super.layout()
        shadowContainer.layer?.shadowPath = CGPath(
            roundedRect: shadowContainer.bounds, cornerWidth: cornerRadius,
            cornerHeight: cornerRadius, transform: nil
        )
    }

    func panelHeight(maximum: CGFloat) -> CGFloat {
        appsStackView.layoutSubtreeIfNeeded()
        let contentHeight = appsStackView.fittingSize.height
        // Shadow padding, section padding, separator and the more button.
        let chromeHeight: CGFloat = 28 + 14 + 10 + 5 + 8 + 20 + 10
        iconDocument.frame.size = NSSize(width: 60, height: contentHeight)
        iconHeight.constant = min(contentHeight, max(0, maximum - chromeHeight))
        layoutSubtreeIfNeeded()
        return chromeHeight + iconHeight.constant
    }

    private func rebuildIcons() {
        for view in appsStackView.arrangedSubviews {
            appsStackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        runningDots.values.forEach { $0.removeFromSuperview() }
        runningDots = [:]
        var missing: Set<String> = []
        defer { missingIDs = missing }
        for entry in store.entries {
            let url = entry.applicationURL
            let icon = (url.map { NSWorkspace.shared.icon(forFile: $0.path) }
                        ?? NSWorkspace.shared.icon(for: .applicationBundle)).copy() as? NSImage
            icon?.size = NSSize(width: 38, height: 38)
            let button = DockIconButton(frame: .zero)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.image = icon
            button.isBordered = false
            button.identifier = NSUserInterfaceItemIdentifier(entry.bundleID)
            let name = entry.displayName
            button.toolTip = url == nil ? "\(name)（未找到应用）" : name
            button.setAccessibilityLabel(name)
            button.restingAlpha = url == nil ? 0.4 : 1
            if url == nil { missing.insert(entry.bundleID) }
            button.target = self
            button.action = #selector(launchApp(_:))
            button.onDragStateChange = { [weak self] button, active in
                self?.setReorderDrag(for: button, active: active)
            }
            button.onDragOut = { [weak self] button, point in
                self?.removeByDragOut(button, at: point)
            }
            button.menu = dockMenu(removing: entry.bundleID)
            appsStackView.addArrangedSubview(button)
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 40),
                button.heightAnchor.constraint(equalToConstant: 40)
            ])
            addRunningDot(for: button, bundleID: entry.bundleID)
        }
        updateRunningIndicators()
        onLayoutChange?()
    }

    /// Small dot on the screen-edge side of an icon, like the system Dock on the right.
    private func addRunningDot(for button: DockIconButton, bundleID: String) {
        let dot = PassthroughView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 2
        dot.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.isHidden = true
        iconDocument.addSubview(dot)
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 4),
            dot.heightAnchor.constraint(equalToConstant: 4),
            dot.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            dot.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 3)
        ])
        runningDots[bundleID] = dot
    }

    @objc private func workspaceChanged(_ notification: Notification) {
        updateRunningIndicators()
        scheduleAvailabilityCheck()
    }

    /// Debounced: installers and Finder copies touch the folder many times.
    private func scheduleAvailabilityCheck() {
        availabilityWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshAvailability() }
        availabilityWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func refreshAvailability() {
        // Never rebuild icons out from under an active drag or menu.
        guard reorderDrag == nil, !externalDragActive, !menuIsTracking else {
            scheduleAvailabilityCheck()
            return
        }
        let missing = Set(store.entries.filter { $0.applicationURL == nil }.map(\.bundleID))
        if missing != missingIDs { rebuildIcons() }
    }

    private func removeByDragOut(_ button: DockIconButton, at screenPoint: NSPoint) {
        guard let id = button.identifier?.rawValue else { return }
        if let image = button.image { PoofEffect.show(image, at: screenPoint) }
        store.remove(id)
        rebuildIcons()
    }

    private func dot(for view: NSView) -> NSView? {
        view.identifier.flatMap { runningDots[$0.rawValue] }
    }

    private func updateRunningIndicators() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        for (id, dot) in runningDots { dot.isHidden = !running.contains(id) }
    }

    private func setReorderDrag(for button: DockIconButton, active: Bool) {
        if active {
            guard let index = appsStackView.arrangedSubviews.firstIndex(of: button) else { return }
            reorderDrag = ReorderDrag(button: button, restoreIndex: index)
            // Keep the source in the stack so it reserves a full slot.
            button.alphaValue = 0
            dot(for: button)?.alphaValue = 0
        } else {
            resetDropPreview()
            button.alphaValue = button.restingAlpha
            dot(for: button)?.alphaValue = 1
            reorderDrag = nil
        }
        onInteractionChange?()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        reorderDrag == nil ? externalDraggingUpdated(sender) : reorderDraggingUpdated(sender)
    }

    // MARK: External drags (Finder files / apps)

    private func draggedFileURLs(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    private func appEntries(in urls: [URL]) -> [DockEntry] {
        urls.compactMap { url in
            guard url.pathExtension.lowercased() == "app",
                  let id = Bundle(url: url)?.bundleIdentifier else { return nil }
            return DockEntry(bundleID: id, path: url.path)
        }
    }

    private func entry(for button: DockIconButton) -> DockEntry? {
        store.entries.first { $0.bundleID == button.identifier?.rawValue }
    }

    private func iconButton(at windowPoint: NSPoint) -> DockIconButton? {
        let clip = iconScroll.contentView
        guard clip.bounds.contains(clip.convert(windowPoint, from: nil)) else { return nil }
        let point = iconDocument.convert(windowPoint, from: nil)
        // Grow hit areas into the gaps so the highlight doesn't flicker between icons.
        return appsStackView.arrangedSubviews.lazy.compactMap { $0 as? DockIconButton }.first {
            self.iconDocument.convert($0.bounds, from: $0).insetBy(dx: -10, dy: -6).contains(point)
        }
    }

    private func preferredOperation(_ sender: NSDraggingInfo) -> NSDragOperation {
        let mask = sender.draggingSourceOperationMask
        return [NSDragOperation.copy, .generic, .link].first { mask.contains($0) } ?? []
    }

    /// Dropping only .app bundles adds them; dropping other files onto an icon opens them with that app.
    private func externalDraggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = draggedFileURLs(sender)
        guard !urls.isEmpty else { endExternalDrag(); return [] }
        if !externalDragActive {
            externalDragActive = true
            onInteractionChange?()
        }
        let apps = appEntries(in: urls)
        if !apps.isEmpty, apps.count == urls.count {
            setDropTarget(nil)
            let hasNew = apps.contains { app in !store.entries.contains { $0.bundleID == app.bundleID } }
            return hasNew ? preferredOperation(sender) : []
        }
        let target = iconButton(at: sender.draggingLocation)
        let canOpen = target.flatMap { entry(for: $0)?.applicationURL } != nil
        setDropTarget(canOpen ? target : nil)
        return canOpen ? preferredOperation(sender) : []
    }

    private func performExternalDrop(_ sender: NSDraggingInfo) -> Bool {
        defer { endExternalDrag() }
        let urls = draggedFileURLs(sender)
        let apps = appEntries(in: urls)
        if !apps.isEmpty, apps.count == urls.count {
            var added = false
            for app in apps { added = store.append(app) || added }
            if added { rebuildIcons() }
            return added
        }
        guard let target = iconButton(at: sender.draggingLocation),
              let appURL = entry(for: target)?.applicationURL else { return false }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: config) { _, error in
            if let error { NSLog("RightSideDock: %@", error.localizedDescription) }
        }
        return true
    }

    private func setDropTarget(_ button: DockIconButton?) {
        guard dropTargetButton !== button else { return }
        dropTargetButton?.setDropHighlight(false)
        button?.setDropHighlight(true)
        dropTargetButton = button
    }

    private func endExternalDrag() {
        setDropTarget(nil)
        guard externalDragActive else { return }
        externalDragActive = false
        onInteractionChange?()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        endExternalDrag()
    }

    // MARK: Internal reorder drags

    private func reorderDraggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let drag = reorderDrag, let id = drag.button.identifier?.rawValue,
              sender.draggingPasteboard.string(forType: dockReorderType) == id,
              (sender.draggingSource as? DockIconButton) === drag.button,
              iconScroll.contentView.bounds.contains(
                iconScroll.contentView.convert(sender.draggingLocation, from: nil)
              ) else {
            resetDropPreview()
            return []
        }

        dragLocation = sender.draggingLocation
        updateDropPreview(at: sender.draggingLocation)
        if dragScrollTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                self?.scrollDuringDrag()
            }
            RunLoop.main.add(timer, forMode: .common)
            dragScrollTimer = timer
        }
        return .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        resetDropPreview()
        endExternalDrag()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        draggingUpdated(sender) != []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if reorderDrag == nil { return performExternalDrop(sender) }
        guard draggingUpdated(sender) == .move, let drag = reorderDrag,
              let id = drag.button.identifier?.rawValue,
              let destination = appsStackView.arrangedSubviews.firstIndex(of: drag.button) else { return false }
        store.move(id, to: destination)
        reorderDrag?.restoreIndex = destination
        resetDropPreview()
        return true
    }

    private func updateDropPreview(at windowPoint: NSPoint) {
        guard let button = reorderDrag?.button else { return }
        let y = iconDocument.convert(windowPoint, from: nil).y
        let neighbors = appsStackView.arrangedSubviews.filter { $0 !== button }
        let destination = neighbors.firstIndex {
            iconDocument.convert($0.bounds, from: $0).midY > y
        } ?? neighbors.count
        movePreview(button, to: destination)
    }

    private func movePreview(_ button: DockIconButton, to destination: Int) {
        let rows = appsStackView.arrangedSubviews
        guard let source = rows.firstIndex(of: button), source != destination else { return }
        let affected = rows[min(source, destination)...max(source, destination)]
        // Animate the icons and their running dots together.
        let previousPositions: [(CALayer, CGFloat)] = affected.flatMap { view -> [(CALayer, CGFloat)] in
            guard view !== button else { return [] }
            let layers = [view.layer, dot(for: view)?.layer].compactMap { $0 }
            return layers.map { ($0, $0.presentation()?.position.y ?? $0.position.y) }
        }

        appsStackView.removeArrangedSubview(button)
        appsStackView.insertArrangedSubview(button, at: destination)
        layoutSubtreeIfNeeded()

        for (layer, previousY) in previousPositions {
            let animation = CABasicAnimation(keyPath: "position.y")
            animation.isAdditive = true
            animation.fromValue = previousY - layer.position.y
            animation.toValue = 0
            animation.duration = 0.16
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: "dockReorder")
        }
    }

    private func scrollDuringDrag() {
        guard let point = dragLocation else { return }
        let clip = iconScroll.contentView
        let y = clip.convert(point, from: nil).y
        let bounds = clip.bounds
        let edge = min(24, bounds.height / 2)
        let delta: CGFloat
        if y < bounds.minY + edge {
            delta = -8
        } else if y > bounds.maxY - edge {
            delta = 8
        } else {
            return
        }
        let nextOrigin = clip.constrainBoundsRect(bounds.offsetBy(dx: 0, dy: delta)).origin
        guard nextOrigin != bounds.origin else { return }
        clip.scroll(to: nextOrigin)
        iconScroll.reflectScrolledClipView(clip)
        updateDropPreview(at: point)
    }

    private func resetDropPreview() {
        dragScrollTimer?.invalidate()
        dragScrollTimer = nil
        dragLocation = nil
        if let drag = reorderDrag {
            movePreview(drag.button, to: drag.restoreIndex)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? { dockMenu() }

    private func dockMenu(removing bundleID: String? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        if let bundleID {
            let remove = menu.addItem(withTitle: "从副 Dock 移除", action: #selector(removeApp(_:)), keyEquivalent: "")
            remove.target = self
            remove.representedObject = bundleID
        }
        let toggle = menu.addItem(withTitle: "自动隐藏", action: #selector(toggleAutoHideFromMenu), keyEquivalent: "")
        toggle.target = self
        // Login items need a real .app bundle (see build.sh); hide the option for the raw binary.
        if Bundle.main.bundleIdentifier != nil {
            let login = menu.addItem(withTitle: "登录时启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
            login.target = self
        }
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "退出 RightSideDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.item(withTitle: "自动隐藏")?.state = isAutoHideEnabled?() == true ? .on : .off
        menu.item(withTitle: "登录时启动")?.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menuIsTracking = true
        onInteractionChange?()
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsTracking = false
        onInteractionChange?()
    }

    @objc private func toggleAutoHideFromMenu() { toggleAutoHide?() }

    @objc private func toggleLaunchAtLogin() {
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

    @objc private func removeApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        store.remove(id)
        rebuildIcons()
    }

    @objc private func launchApp(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue,
              let entry = store.entries.first(where: { $0.bundleID == id }) else { return }
        guard let url = entry.applicationURL else {
            offerRemovalOfMissingApp(entry)
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error { NSLog("RightSideDock: %@", error.localizedDescription) }
        }
    }

    private func offerRemovalOfMissingApp(_ entry: DockEntry) {
        let previous = activateForInput()
        menuIsTracking = true  // Keep the dock expanded while the alert is up.
        onInteractionChange?()
        let alert = NSAlert()
        alert.messageText = "找不到“\(entry.displayName)”"
        alert.informativeText = "该应用可能已被卸载或移动。要从副 Dock 中移除它吗？"
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "保留")
        let response = alert.runModal()
        menuIsTracking = false
        if response == .alertFirstButtonReturn {
            store.remove(entry.bundleID)
            rebuildIcons()
        } else {
            rebuildIcons()  // Re-check: the app may have reappeared.
        }
        restoreFocus(to: previous)
        onInteractionChange?()
    }

    /// The dock is a non-activating accessory app; text input and alerts need the
    /// app to be active. Returns the app that was frontmost so focus can be handed back.
    private func activateForInput() -> NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        let previous = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
        NSApp.activate()
        return previous
    }

    private func restoreFocus(to app: NSRunningApplication?) {
        guard NSApp.isActive, let app, !app.isTerminated else { return }
        app.activate()
    }

    private var appActiveBeforePopover: NSRunningApplication?

    @objc private func handleMoreClick() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        let picker = AppPicker(excluding: Set(store.entries.map(\.bundleID))) { [weak self] entry in
            guard let self, self.store.append(entry) else { return }
            self.popover.performClose(nil)
            self.rebuildIcons()
        }
        popover.contentViewController = picker
        appActiveBeforePopover = activateForInput()
        popover.show(relativeTo: moreButton.bounds, of: moreButton, preferredEdge: .minX)
        onInteractionChange?()
        picker.scan()
    }

    func popoverDidShow(_ notification: Notification) {
        (popover.contentViewController as? AppPicker)?.focusSearch()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        restoreFocus(to: appActiveBeforePopover)
        appActiveBeforePopover = nil
        onInteractionChange?()
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Decorative view that never intercepts clicks or right-clicks.
private final class PassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Watches a directory's own entries (add / remove / rename) via a vnode dispatch source.
private final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject

    init?(path: String, onChange: @escaping () -> Void) {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main
        )
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit { source.cancel() }
}

/// Brief "poof" where an icon was dragged out of the dock: the icon grows and fades away.
private enum PoofEffect {
    static func show(_ image: NSImage, at screenPoint: NSPoint) {
        let size: CGFloat = 38
        let start = NSRect(x: screenPoint.x - size / 2, y: screenPoint.y - size / 2, width: size, height: size)
        let window = NSPanel(contentRect: start, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .floating
        window.isReleasedWhenClosed = false
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: start.size))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.autoresizingMask = [.width, .height]
        window.contentView = imageView
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(start.insetBy(dx: -16, dy: -16), display: true)
            window.animator().alphaValue = 0
        }, completionHandler: {
            window.orderOut(nil)
        })
    }
}

struct DockEntry: Codable {
    let bundleID: String
    var path: String? = nil

    var applicationURL: URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           Bundle(url: url)?.bundleIdentifier == bundleID { return url }
        guard let path else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        return Bundle(url: url)?.bundleIdentifier == bundleID ? url : nil
    }

    var displayName: String {
        if let url = applicationURL {
            let name = FileManager.default.displayName(atPath: url.path)
            return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        }
        if let path {
            return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        }
        return bundleID
    }
}

final class DockStore {
    static let defaults: UserDefaults = {
        if let suite = ProcessInfo.processInfo.environment["RIGHT_SIDE_DOCK_DEFAULTS_SUITE"],
           let defaults = UserDefaults(suiteName: suite) { return defaults }
        // The raw binary's standard domain is "RightSideDock". Pin the .app bundle to the
        // same domain so both builds share the saved dock list and settings.
        if Bundle.main.bundleIdentifier != nil, let shared = UserDefaults(suiteName: "RightSideDock") {
            return shared
        }
        return .standard
    }()

    private static let entriesKey = "DockEntries"
    private(set) var entries: [DockEntry]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = DockStore.defaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.entriesKey),
           let saved = try? PropertyListDecoder().decode([DockEntry].self, from: data) {
            entries = saved
        } else {
            let defaultApps: [(String, String)] = [
                ("com.apple.finder", "/System/Library/CoreServices/Finder.app"),
                ("com.apple.Safari", "/Applications/Safari.app"),
                ("com.apple.Terminal", "/System/Applications/Utilities/Terminal.app"),
                ("com.apple.Notes", "/System/Applications/Notes.app")
            ]
            entries = defaultApps
                .map { DockEntry(bundleID: $0.0, path: $0.1) }
                .filter { $0.applicationURL != nil }
        }
    }

    func append(_ entry: DockEntry) -> Bool {
        guard !entries.contains(where: { $0.bundleID == entry.bundleID }) else { return false }
        entries.append(entry)
        save()
        return true
    }

    func remove(_ id: String) {
        entries.removeAll { $0.bundleID == id }
        save()
    }

    func move(_ id: String, to destination: Int) {
        guard let source = entries.firstIndex(where: { $0.bundleID == id }),
              entries.indices.contains(destination), source != destination else { return }
        let entry = entries.remove(at: source)
        entries.insert(entry, at: destination)
        save()
    }

    private func save() {
        do {
            defaults.set(try PropertyListEncoder().encode(entries), forKey: Self.entriesKey)
        } catch {
            NSLog("RightSideDock: %@", error.localizedDescription)
        }
    }
}

private struct InstalledApp {
    let entry: DockEntry
    let name: String

    static func scan() -> [InstalledApp] {
        let files = FileManager.default
        let roots = ["/Applications", "/System/Applications",
                     files.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        var apps: [String: InstalledApp] = [:]
        for root in roots {
            guard let urls = files.enumerator(at: URL(fileURLWithPath: root, isDirectory: true),
                                             includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in urls where url.pathExtension.lowercased() == "app" {
                urls.skipDescendants()
                guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, apps[id] == nil else { continue }
                let displayName = files.displayName(atPath: url.path)
                let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                    ?? bundle.localizedInfoDictionary?["CFBundleName"] as? String
                    ?? (displayName.hasSuffix(".app") ? String(displayName.dropLast(4)) : displayName)
                apps[id] = InstalledApp(entry: DockEntry(bundleID: id, path: url.path), name: name)
            }
        }
        return apps.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.entry.bundleID < $1.entry.bundleID : order == .orderedAscending
        }
    }
}

private final class AppPicker: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let search = NSSearchField()
    private let table = NSTableView()
    private let status = NSTextField(labelWithString: "正在查找应用…")
    private let excluded: Set<String>
    private let onSelect: (DockEntry) -> Void
    private var installed: [InstalledApp]?
    private var results: [InstalledApp] = []
    private var displayedQuery = ""

    init(excluding: Set<String>, onSelect: @escaping (DockEntry) -> Void) {
        excluded = excluding
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = NSSize(width: 290, height: 326)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: preferredContentSize))
        search.placeholderString = "搜索应用"
        search.delegate = self
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("App")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = 30
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(chooseClicked)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = table
        status.textColor = .secondaryLabelColor
        for item in [search, scroll, status] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            search.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            search.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
            scroll.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            status.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)
        ])
    }

    func focusSearch() {
        guard let window = view.window else { return }
        window.makeKey()
        window.makeFirstResponder(search)
    }

    func scan() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let apps = InstalledApp.scan()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.installed = apps.filter { !self.excluded.contains($0.entry.bundleID) }
                self.updateResults()
            }
        }
    }

    func controlTextDidChange(_ notification: Notification) { updateResults() }

    private func updateResults(query input: String? = nil) {
        let query = (input ?? search.stringValue).trimmingCharacters(in: .whitespacesAndNewlines)
        displayedQuery = query
        let apps = installed ?? []
        if query.isEmpty {
            results = apps
        } else {
            let nameMatches = apps.filter { $0.name.localizedStandardContains(query) }
            let matchingIDs = Set(nameMatches.map(\.entry.bundleID))
            results = nameMatches + apps.filter {
                !matchingIDs.contains($0.entry.bundleID) && $0.entry.bundleID.localizedStandardContains(query)
            }
        }
        table.reloadData()
        if !results.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
        status.isHidden = !results.isEmpty
        status.stringValue = installed == nil ? "正在查找应用…" : "没有匹配的应用"
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let app = results[row]
        let label = NSTextField(labelWithString: app.name)
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = app.entry.bundleID
        let icon = NSImageView()
        if let path = app.entry.path { icon.image = NSWorkspace.shared.icon(forFile: path) }
        icon.imageScaling = .scaleProportionallyDown
        let cell = NSStackView(views: [icon, label])
        cell.alignment = .centerY
        cell.edgeInsets = NSEdgeInsets(top: 0, left: 5, bottom: 0, right: 5)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22)
        ])
        return cell
    }

    @objc private func chooseClicked() { choose(table.clickedRow) }

    private func choose(_ row: Int) {
        guard results.indices.contains(row) else { return }
        onSelect(results[row].entry)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            if textView.string.trimmingCharacters(in: .whitespacesAndNewlines) != displayedQuery {
                updateResults(query: textView.string)
            }
            choose(table.selectedRow)
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
            guard !results.isEmpty else { return true }
            let step = commandSelector == #selector(NSResponder.moveUp(_:)) ? -1 : 1
            let row = min(max(table.selectedRow + step, 0), results.count - 1)
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        default:
            return false
        }
        return true
    }
}

private struct DockVisibility {
    private var collapseAfter: TimeInterval?
    private var mousePressHeldDock = false

    mutating func shouldCollapse(enabled: Bool, pointerInZone: Bool, interactionOpen: Bool,
                                 mousePressed: Bool, now: TimeInterval) -> Bool {
        if !mousePressed {
            mousePressHeldDock = false
        } else if pointerInZone {
            mousePressHeldDock = true
        }

        if !enabled || pointerInZone || interactionOpen || mousePressHeldDock {
            collapseAfter = nil
            return false
        }
        if let collapseAfter { return now >= collapseAfter }
        collapseAfter = now + 0.35
        return false
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let autoHideKey = "DockAutoHide"
    private var panel: FloatingDockPanel?
    private var dock: RightSideDockView?
    private var timer: Timer?
    private var currentPollInterval: TimeInterval = 0
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var visibility = DockVisibility()
    private var dockScreen: NSScreen?
    private var collapsed = false

    private var autoHide: Bool { DockStore.defaults.bool(forKey: autoHideKey) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let dock = RightSideDockView(frame: NSRect(x: 0, y: 0, width: 88, height: 1))
        let panel = FloatingDockPanel(contentRect: dock.frame)
        panel.contentView = dock
        self.dock = dock
        self.panel = panel
        dock.onLayoutChange = { [weak self] in self?.positionPanel() }
        dock.onInteractionChange = { [weak self] in self?.updateVisibility() }
        dock.isAutoHideEnabled = { [weak self] in self?.autoHide ?? false }
        dock.toggleAutoHide = { [weak self] in
            guard let self else { return }
            DockStore.defaults.set(!self.autoHide, forKey: self.autoHideKey)
            self.updatePollingTimer()
            self.updateVisibility()
        }
        positionPanel()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        updatePollingTimer()
        updateVisibility()
    }

    /// Pointer tracking is off when auto-hide is disabled; when enabled, mouse-move
    /// monitors give instant edge response while a fallback timer runs at 30 Hz near
    /// the dock (or while expanded) and slows to 4 Hz when collapsed and far away.
    private func updatePollingTimer(nearEdge: Bool = true) {
        guard autoHide else {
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
        let desired: TimeInterval = (!collapsed || nearEdge) ? (1.0 / 30.0) : 0.25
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

    @objc private func screenChanged() {
        positionPanel()
        updateVisibility()
    }

    private func openFrame(on screen: NSScreen, height: CGFloat) -> NSRect {
        let visible = screen.visibleFrame
        return NSRect(x: visible.maxX - 90, y: visible.midY - height / 2, width: 88, height: height)
    }

    private func positionPanel() {
        // NSScreen.main follows the key window; the dock should stay on the primary
        // (menu bar) display instead of jumping between screens.
        guard let screen = NSScreen.screens.first ?? NSScreen.main, let panel, let dock else { return }
        dockScreen = screen
        let height = dock.panelHeight(maximum: screen.visibleFrame.height)
        var frame = openFrame(on: screen, height: height)
        if collapsed { frame.origin.x = screen.visibleFrame.maxX - 14 }
        panel.setFrame(frame, display: true)
    }

    private func updateVisibility() {
        guard let screen = dockScreen, let panel, let dock else { return }
        let pointer = NSEvent.mouseLocation
        let open = openFrame(on: screen, height: panel.frame.height)
        let visible = screen.visibleFrame
        let physicalEdge = screen.frame.maxX
        let dockAndBuffer = NSRect(x: open.minX, y: open.minY,
                                   width: physicalEdge - open.minX, height: open.height)
        let edge = NSRect(x: physicalEdge - 5, y: visible.minY, width: 6, height: visible.height)
        let pointerInZone = edge.contains(pointer) || (!collapsed && dockAndBuffer.contains(pointer))
        let hide = visibility.shouldCollapse(
            enabled: autoHide, pointerInZone: pointerInZone,
            interactionOpen: dock.hasOpenInteraction,
            mousePressed: NSEvent.pressedMouseButtons != 0,
            now: ProcessInfo.processInfo.systemUptime
        )
        setCollapsed(hide, on: screen)
        if autoHide {
            let nearEdge = pointer.x >= open.minX - 120 && pointer.x <= physicalEdge + 20
            updatePollingTimer(nearEdge: nearEdge)
        }
    }

    private func setCollapsed(_ collapsed: Bool, on screen: NSScreen) {
        guard let panel, self.collapsed != collapsed else { return }
        self.collapsed = collapsed
        var frame = openFrame(on: screen, height: panel.frame.height)
        if collapsed { frame.origin.x = screen.visibleFrame.maxX - 14 }
        panel.ignoresMouseEvents = collapsed
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = collapsed ? 0 : 1
        }
    }
}

// MARK: - Self-test (`RightSideDock --self-test`): logic checks without UI.
private enum SelfTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ ok: Bool, _ name: String) {
            print(ok ? "✓" : "✗", name)
            if !ok { failures += 1 }
        }

        // DockStore, isolated in a throwaway defaults suite.
        let suite = "RightSideDock.selftest.\(ProcessInfo.processInfo.processIdentifier)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            print("✗ cannot create defaults suite")
            return false
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DockStore(defaults: defaults)
        check(store.entries.contains { $0.bundleID == "com.apple.finder" }, "first launch default list includes Finder")
        check(store.entries.allSatisfy { $0.applicationURL != nil }, "default list only contains installed apps")
        for entry in store.entries { store.remove(entry.bundleID) }
        check(store.entries.isEmpty, "remove clears entries")
        let ids = ["test.a", "test.b", "test.c"]
        check(ids.allSatisfy { store.append(DockEntry(bundleID: $0, path: "/nowhere/\($0).app")) }, "append new entries")
        check(!store.append(DockEntry(bundleID: "test.a")), "duplicate append is rejected")
        store.move("test.c", to: 0)
        check(store.entries.map(\.bundleID) == ["test.c", "test.a", "test.b"], "move reorders")
        store.move("test.a", to: 99)
        check(store.entries.map(\.bundleID) == ["test.c", "test.a", "test.b"], "out-of-range move is ignored")
        store.remove("test.a")
        let reloaded = DockStore(defaults: defaults)
        check(reloaded.entries.map(\.bundleID) == ["test.c", "test.b"], "order persists across reload")
        check(reloaded.entries.first?.path == "/nowhere/test.c.app", "fallback path persists")
        check(reloaded.entries.first?.applicationURL == nil, "unknown app resolves as missing")
        check(DockEntry(bundleID: "test.x", path: "/nowhere/Some App.app").displayName == "Some App",
              "displayName falls back to saved path")
        let finderName = DockEntry(bundleID: "com.apple.finder",
                                   path: "/System/Library/CoreServices/Finder.app").displayName
        check(!finderName.isEmpty && finderName != "com.apple.finder", "displayName resolves installed app")

        // DockVisibility state machine (0.35 s collapse delay).
        func step(_ v: inout DockVisibility, inZone: Bool = false, open: Bool = false,
                  pressed: Bool = false, enabled: Bool = true, at t: TimeInterval) -> Bool {
            v.shouldCollapse(enabled: enabled, pointerInZone: inZone, interactionOpen: open,
                             mousePressed: pressed, now: t)
        }
        var v = DockVisibility()
        check(!step(&v, enabled: false, at: 0) && !step(&v, enabled: false, at: 10), "auto-hide off never collapses")
        v = DockVisibility()
        check(!step(&v, at: 0) && !step(&v, at: 0.2), "collapse waits for the delay")
        check(step(&v, at: 0.36), "collapses after the delay")
        v = DockVisibility()
        _ = step(&v, at: 0)
        _ = step(&v, inZone: true, at: 0.1)
        check(!step(&v, at: 0.4), "re-entering the zone resets the delay")
        check(step(&v, at: 0.8), "then collapses after a fresh delay")
        v = DockVisibility()
        check(!step(&v, open: true, at: 0) && !step(&v, open: true, at: 5), "open popover/menu/drag holds the dock")
        v = DockVisibility()
        _ = step(&v, inZone: true, pressed: true, at: 0)
        check(!step(&v, pressed: true, at: 1), "mouse press that began on the dock holds it")
        _ = step(&v, at: 2)
        check(step(&v, at: 2.4), "collapses after release plus delay")

        print(failures == 0 ? "All self-tests passed" : "\(failures) self-test(s) failed")
        return failures == 0
    }
}

if CommandLine.arguments.contains("--self-test") {
    exit(SelfTest.run() ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
