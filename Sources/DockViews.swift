import Cocoa
import ServiceManagement
import UniformTypeIdentifiers

let dockReorderType = NSPasteboard.PasteboardType("com.rightsidedock.reorder")

// MARK: - 1. Dock 条目按钮（支持应用、文件夹、网址与分组分隔线）
final class DockItemButton: NSButton, NSDraggingSource {
    private var trackingArea: NSTrackingArea?
    var hoverScale: CGFloat = 1.22
    var isDividerItem = false {
        didSet { needsDisplay = true }
    }
    private var isHovered = false {
        didSet { if isDividerItem { needsDisplay = true } }
    }
    private var isDragging = false
    /// Alpha used when not dragging (dimmed for items whose target can no longer be found).
    var restingAlpha: CGFloat = 1 { didSet { if !isDragging { alphaValue = restingAlpha } } }
    var onDragStateChange: ((DockItemButton, Bool) -> Void)?
    /// Called when the item is dropped well outside the dock (drag-out removal), with the screen point.
    var onDragOut: ((DockItemButton, NSPoint) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isBordered = false
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyUpOrDown
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if isDividerItem {
            let lineWidth = max(20, bounds.width - 14)
            let lineRect = NSRect(
                x: bounds.midX - lineWidth / 2,
                y: bounds.midY - 1,
                width: lineWidth,
                height: 2
            )
            let alpha: CGFloat = isHovered ? 0.62 : 0.26
            NSColor.white.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: lineRect, xRadius: 1, yRadius: 1).fill()
        } else {
            super.draw(dirtyRect)
        }
    }

    func dragSnapshotImage() -> NSImage {
        if let image, !isDividerItem { return image }
        let size = NSSize(width: max(24, bounds.width), height: max(12, bounds.height))
        return NSImage(size: size, flipped: false) { rect in
            let w = max(20, rect.width - 14)
            let r = NSRect(x: rect.midX - w / 2, y: rect.midY - 1.5, width: w, height: 3)
            NSColor.white.withAlphaComponent(0.75).setFill()
            NSBezierPath(roundedRect: r, xRadius: 1.5, yRadius: 1.5).fill()
            return true
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, let id = identifier?.rawValue else {
            super.mouseDown(with: event)
            return
        }

        if !isDividerItem { highlight(true) }
        defer { if !isDividerItem { highlight(false) } }
        let start = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let point = next.locationInWindow
            if next.type == .leftMouseUp {
                if !isDividerItem, bounds.contains(convert(point, from: nil)) {
                    performClick(nil)
                }
                return
            }
            guard hypot(point.x - start.x, point.y - start.y) >= 5 else { continue }
            let dragImg = dragSnapshotImage()
            let item = NSPasteboardItem()
            item.setString(id, forType: dockReorderType)
            let draggingItem = NSDraggingItem(pasteboardWriter: item)
            let localPoint = convert(point, from: nil)
            draggingItem.setDraggingFrame(
                NSRect(x: localPoint.x - dragImg.size.width / 2, y: localPoint.y - dragImg.size.height / 2,
                       width: dragImg.size.width, height: dragImg.size.height),
                contents: dragImg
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
        isHovered = true
        if !isDragging, !isDividerItem {
            animateScale(to: hoverScale)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        if !isDividerItem {
            animateScale(to: 1.0)
        }
    }

    func setDropHighlight(_ on: Bool) {
        guard !isDividerItem else { return }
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

// MARK: - 2. 底部低调紧凑的「⋯」触发按钮
final class MoreTriggerButton: NSButton {
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isBordered = false
        layer?.cornerRadius = 6
        layer?.backgroundColor = NSColor.clear.cgColor
        alphaValue = 0.45

        if let symbol = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "更多与添加") {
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

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Decorative view that never intercepts clicks or right-clicks.
final class PassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Brief "poof" where an item was dragged out of the dock: the icon grows and fades away.
enum PoofEffect {
    static func show(_ image: NSImage, at screenPoint: NSPoint, size: CGFloat = 38) {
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

// MARK: - 4. 副 Dock 栏主体视图
final class RightSideDockView: NSView, NSPopoverDelegate, NSMenuDelegate {
    private let shadowContainer = NSView()
    private let visualEffectView = NSVisualEffectView()
    private let appsStackView = NSStackView()
    private let iconScroll = NSScrollView()
    private let iconDocument = FlippedView()
    private var iconHeight: NSLayoutConstraint!

    private struct ReorderDrag {
        let button: DockItemButton
        var restoreIndex: Int
    }

    private var reorderDrag: ReorderDrag?
    private var dragLocation: NSPoint?
    private var dragScrollTimer: Timer?

    let store: DockStore
    private(set) var settings: DockSettings

    private let popover = NSPopover()
    private var activeFolderPopoverID: String?
    private var menuIsTracking = false
    private var missingIDs: Set<String> = []
    private var appFolderWatchers: [DirectoryWatcher] = []
    private var availabilityWork: DispatchWorkItem?
    private var runningDots: [String: NSView] = [:]
    private weak var dropTargetButton: DockItemButton?
    private var externalDragActive = false
    private var appActiveBeforePopover: NSRunningApplication?

    var onLayoutChange: (() -> Void)?
    var onInteractionChange: (() -> Void)?
    var onItemActivated: (() -> Void)?
    var toggleAutoHide: (() -> Void)?
    var openPreferences: (() -> Void)?

    var hasOpenInteraction: Bool {
        popover.isShown || menuIsTracking || reorderDrag != nil || externalDragActive
    }

    private let dividerView = NSBox()
    private let moreButton = MoreTriggerButton(frame: NSRect(x: 0, y: 0, width: 24, height: 20))

    private let cornerRadius: CGFloat = 20.0
    private let outerShadowPadding: CGFloat = DockSettings.outerShadowPadding

    init(store: DockStore, settings: DockSettings) {
        self.store = store
        self.settings = settings
        super.init(frame: NSRect(x: 0, y: 0, width: settings.panelWidth, height: 1))
        setupUI()
        rebuildIcons()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applySettings(_ newSettings: DockSettings) {
        let needsRebuild = newSettings.iconSize != settings.iconSize
            || newSettings.hoverScale != settings.hoverScale
            || newSettings.edge != settings.edge
        settings = newSettings
        appsStackView.spacing = settings.iconSpacing
        if needsRebuild {
            rebuildIcons()
        } else {
            onLayoutChange?()
        }
    }

    private var inwardPopoverEdge: NSRectEdge {
        settings.edge == .right ? .minX : .maxX
    }

    private func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        shadowContainer.wantsLayer = true
        shadowContainer.translatesAutoresizingMaskIntoConstraints = false
        shadowContainer.layer?.cornerRadius = cornerRadius
        shadowContainer.layer?.backgroundColor = NSColor.clear.cgColor
        shadowContainer.layer?.shadowColor = NSColor.black.cgColor
        shadowContainer.layer?.shadowOpacity = 0.28
        shadowContainer.layer?.shadowRadius = 12.0
        shadowContainer.layer?.shadowOffset = NSSize(width: 0, height: -3)
        addSubview(shadowContainer)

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
        appsStackView.spacing = settings.iconSpacing
        appsStackView.translatesAutoresizingMaskIntoConstraints = false
        appsStackView.setContentHuggingPriority(.required, for: .vertical)
        appsStackView.setContentCompressionResistancePriority(.required, for: .vertical)

        iconScroll.translatesAutoresizingMaskIntoConstraints = false
        iconScroll.drawsBackground = false
        iconScroll.documentView = iconDocument
        iconDocument.addSubview(appsStackView)

        registerForDraggedTypes([dockReorderType, .fileURL, .URL])

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didMountNotification,
                     NSWorkspace.didUnmountNotification] {
            workspaceCenter.addObserver(self, selector: #selector(workspaceChanged(_:)), name: name, object: nil)
        }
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
        moreButton.toolTip = "添加应用 / 文件夹 / 网址 / 设置"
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
        let chromeHeight: CGFloat = 28 + 14 + 10 + 5 + 8 + 20 + 10
        iconDocument.frame.size = NSSize(width: settings.dockVisualWidth, height: contentHeight)
        iconHeight.constant = min(contentHeight, max(0, maximum - chromeHeight))
        layoutSubtreeIfNeeded()
        return chromeHeight + iconHeight.constant
    }

    func rebuildIcons() {
        for view in appsStackView.arrangedSubviews {
            appsStackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        runningDots.values.forEach { $0.removeFromSuperview() }
        runningDots = [:]
        var missing: Set<String> = []
        defer { missingIDs = missing }

        let iconPt = settings.iconSize
        let buttonPt = settings.buttonSize

        for entry in store.entries {
            let button = DockItemButton(frame: .zero)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.identifier = NSUserInterfaceItemIdentifier(entry.id)
            button.hoverScale = settings.hoverScale
            button.toolTip = entry.toolTipText
            button.setAccessibilityLabel(entry.displayName)
            button.onDragStateChange = { [weak self] button, active in
                self?.setReorderDrag(for: button, active: active)
            }
            button.onDragOut = { [weak self] button, point in
                self?.removeByDragOut(button, at: point)
            }
            button.menu = dockMenu(for: entry)

            if entry.kind == .divider {
                button.isDividerItem = true
                appsStackView.addArrangedSubview(button)
                NSLayoutConstraint.activate([
                    button.widthAnchor.constraint(equalToConstant: buttonPt),
                    button.heightAnchor.constraint(equalToConstant: 12)
                ])
            } else {
                let available = entry.isAvailable
                if !available { missing.insert(entry.id) }
                button.image = entry.iconImage(pointSize: iconPt)
                button.restingAlpha = available ? 1.0 : 0.4
                button.target = self
                button.action = #selector(activateItem(_:))
                appsStackView.addArrangedSubview(button)
                NSLayoutConstraint.activate([
                    button.widthAnchor.constraint(equalToConstant: buttonPt),
                    button.heightAnchor.constraint(equalToConstant: buttonPt)
                ])
                if entry.kind == .app {
                    addRunningDot(for: button, entryID: entry.id)
                }
            }
        }
        updateRunningIndicators()
        onLayoutChange?()
    }

    private func addRunningDot(for button: DockItemButton, entryID: String) {
        let dot = PassthroughView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 2
        dot.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.isHidden = true
        iconDocument.addSubview(dot)
        let horizontalConstraint: NSLayoutConstraint
        if settings.edge == .right {
            horizontalConstraint = dot.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 3)
        } else {
            horizontalConstraint = dot.trailingAnchor.constraint(equalTo: button.leadingAnchor, constant: -3)
        }
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 4),
            dot.heightAnchor.constraint(equalToConstant: 4),
            dot.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            horizontalConstraint
        ])
        runningDots[entryID] = dot
    }

    @objc private func workspaceChanged(_ notification: Notification) {
        updateRunningIndicators()
        scheduleAvailabilityCheck()
    }

    private func scheduleAvailabilityCheck() {
        availabilityWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshAvailability() }
        availabilityWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func refreshAvailability() {
        guard reorderDrag == nil, !externalDragActive, !menuIsTracking else {
            scheduleAvailabilityCheck()
            return
        }
        let missing = Set(store.entries.filter { !$0.isAvailable }.map(\.id))
        if missing != missingIDs { rebuildIcons() }
    }

    private func removeByDragOut(_ button: DockItemButton, at screenPoint: NSPoint) {
        guard let id = button.identifier?.rawValue else { return }
        PoofEffect.show(button.dragSnapshotImage(), at: screenPoint, size: settings.iconSize)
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

    private func setReorderDrag(for button: DockItemButton, active: Bool) {
        if active {
            guard let index = appsStackView.arrangedSubviews.firstIndex(of: button) else { return }
            reorderDrag = ReorderDrag(button: button, restoreIndex: index)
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

    // MARK: External drags (apps, folders, URLs, files)

    private func draggedFileURLs(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    private func draggedWebURL(_ sender: NSDraggingInfo) -> DockEntry? {
        let fileURLs = draggedFileURLs(sender)
        if fileURLs.count == 1, let single = fileURLs.first,
           single.pathExtension.lowercased() == "webloc",
           let dict = NSDictionary(contentsOf: single),
           let raw = dict["URL"] as? String {
            let name = single.deletingPathExtension().lastPathComponent
            return DockEntry.webURL(raw, title: name)
        }
        guard fileURLs.isEmpty,
              let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
              let first = urls.first,
              let scheme = first.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else { return nil }
        let title = sender.draggingPasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name"))
        return DockEntry.webURL(first.absoluteString, title: title)
    }

    private func appEntries(in urls: [URL]) -> [DockEntry] {
        urls.compactMap { url in
            guard url.pathExtension.lowercased() == "app",
                  let id = Bundle(url: url)?.bundleIdentifier else { return nil }
            return DockEntry(bundleID: id, path: url.path)
        }
    }

    private func folderEntries(in urls: [URL]) -> [DockEntry] {
        urls.compactMap { url in
            guard url.pathExtension.lowercased() != "app" else { return nil }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                  isDir.boolValue,
                  !NSWorkspace.shared.isFilePackage(atPath: url.path) else { return nil }
            return DockEntry.folder(path: url.path)
        }
    }

    private func entry(for button: DockItemButton) -> DockEntry? {
        store.entries.first { $0.id == button.identifier?.rawValue }
    }

    private func itemButton(at windowPoint: NSPoint) -> DockItemButton? {
        let clip = iconScroll.contentView
        guard clip.bounds.contains(clip.convert(windowPoint, from: nil)) else { return nil }
        let point = iconDocument.convert(windowPoint, from: nil)
        return appsStackView.arrangedSubviews.lazy.compactMap { $0 as? DockItemButton }.first {
            !$0.isDividerItem && self.iconDocument.convert($0.bounds, from: $0).insetBy(dx: -10, dy: -6).contains(point)
        }
    }

    private func preferredOperation(_ sender: NSDraggingInfo) -> NSDragOperation {
        let mask = sender.draggingSourceOperationMask
        return [NSDragOperation.copy, .generic, .link].first { mask.contains($0) } ?? []
    }

    private func externalDraggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let webEntry = draggedWebURL(sender) {
            if !externalDragActive {
                externalDragActive = true
                onInteractionChange?()
            }
            setDropTarget(nil)
            return store.contains(id: webEntry.id) ? [] : preferredOperation(sender)
        }

        let urls = draggedFileURLs(sender)
        guard !urls.isEmpty else { endExternalDrag(); return [] }
        if !externalDragActive {
            externalDragActive = true
            onInteractionChange?()
        }

        // 1. All .app bundles -> pin apps to Dock.
        let apps = appEntries(in: urls)
        if !apps.isEmpty, apps.count == urls.count {
            setDropTarget(nil)
            let hasNew = apps.contains { !store.contains(id: $0.id) }
            return hasNew ? preferredOperation(sender) : []
        }

        // 2. Hovered over a valid app icon (without holding Option) -> open files/folders with that app.
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        if !optionHeld,
           let target = itemButton(at: sender.draggingLocation),
           entry(for: target)?.applicationURL != nil {
            setDropTarget(target)
            return preferredOperation(sender)
        }

        // 3. All directories dropped outside an app icon (or with Option held) -> pin folders to Dock.
        let folders = folderEntries(in: urls)
        if !folders.isEmpty, folders.count == urls.count {
            setDropTarget(nil)
            let hasNew = folders.contains { !store.contains(id: $0.id) }
            return hasNew ? preferredOperation(sender) : []
        }

        setDropTarget(nil)
        return []
    }

    private func performExternalDrop(_ sender: NSDraggingInfo) -> Bool {
        defer { endExternalDrag() }

        if let webEntry = draggedWebURL(sender) {
            let added = store.append(webEntry)
            if added { rebuildIcons() }
            return added
        }

        let urls = draggedFileURLs(sender)
        let apps = appEntries(in: urls)
        if !apps.isEmpty, apps.count == urls.count {
            var added = false
            for app in apps { added = store.append(app) || added }
            if added { rebuildIcons() }
            return added
        }

        let optionHeld = NSEvent.modifierFlags.contains(.option)
        if !optionHeld,
           let target = itemButton(at: sender.draggingLocation),
           let appURL = entry(for: target)?.applicationURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: config) { _, error in
                if let error { NSLog("RightSideDock: %@", error.localizedDescription) }
            }
            return true
        }

        let folders = folderEntries(in: urls)
        if !folders.isEmpty, folders.count == urls.count {
            var added = false
            for folder in folders { added = store.append(folder) || added }
            if added { rebuildIcons() }
            return added
        }

        return false
    }

    private func setDropTarget(_ button: DockItemButton?) {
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
              (sender.draggingSource as? DockItemButton) === drag.button,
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

    private func movePreview(_ button: DockItemButton, to destination: Int) {
        let rows = appsStackView.arrangedSubviews
        guard let source = rows.firstIndex(of: button), source != destination else { return }
        let affected = rows[min(source, destination)...max(source, destination)]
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

    // MARK: Context Menus (Stage E1, E4, E5, F1)

    override func menu(for event: NSEvent) -> NSMenu? { dockMenu(for: nil) }

    private func dockMenu(for entry: DockEntry?) -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.identifier = entry.map { NSUserInterfaceItemIdentifier($0.id) }
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        let entry = menu.identifier.flatMap { id in store.entries.first { $0.id == id.rawValue } }

        if let entry {
            populateEntryMenuItems(into: menu, for: entry)
            menu.addItem(.separator())
        }

        let addMore = menu.addItem(withTitle: "添加应用 / 文件夹 / 网址…", action: #selector(handleMoreClick), keyEquivalent: "")
        addMore.target = self

        let addDiv = menu.addItem(withTitle: "添加分隔线", action: #selector(appendDividerFromMenu), keyEquivalent: "")
        addDiv.target = self

        let toggle = menu.addItem(withTitle: "自动隐藏", action: #selector(toggleAutoHideFromMenu), keyEquivalent: "")
        toggle.target = self
        toggle.state = settings.autoHide ? .on : .off

        if Bundle.main.bundleIdentifier != nil {
            let login = menu.addItem(withTitle: "登录时启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
            login.target = self
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }

        let prefs = menu.addItem(withTitle: "设置…", action: #selector(openPreferencesFromMenu), keyEquivalent: ",")
        prefs.target = self

        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "退出 RightSideDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp

        menuIsTracking = true
        onInteractionChange?()
    }

    private func populateEntryMenuItems(into menu: NSMenu, for entry: DockEntry) {
        switch entry.kind {
        case .app:
            let runningApps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == entry.bundleID }
            if let running = runningApps.first {
                if running.isHidden {
                    let show = menu.addItem(withTitle: "显示", action: #selector(unhideRunningApp(_:)), keyEquivalent: "")
                    show.target = self
                    show.representedObject = entry.bundleID
                } else {
                    if !running.isActive {
                        let front = menu.addItem(withTitle: "置于前台", action: #selector(activateRunningApp(_:)), keyEquivalent: "")
                        front.target = self
                        front.representedObject = entry.bundleID
                    }
                    let hide = menu.addItem(withTitle: "隐藏", action: #selector(hideRunningApp(_:)), keyEquivalent: "")
                    hide.target = self
                    hide.representedObject = entry.bundleID
                }
                let quitApp = menu.addItem(withTitle: "退出“\(entry.displayName)”", action: #selector(quitRunningApp(_:)), keyEquivalent: "")
                quitApp.target = self
                quitApp.representedObject = entry.bundleID

                let forceQuit = menu.addItem(withTitle: "强制退出…", action: #selector(forceQuitRunningApp(_:)), keyEquivalent: "")
                forceQuit.target = self
                forceQuit.representedObject = entry.bundleID
                menu.addItem(.separator())
            }
            if let appURL = entry.applicationURL {
                let reveal = menu.addItem(withTitle: "在 Finder 中显示", action: #selector(revealPathInFinder(_:)), keyEquivalent: "")
                reveal.target = self
                reveal.representedObject = appURL
            }

        case .folder:
            if let folderURL = entry.folderURL {
                let openFinder = menu.addItem(withTitle: "在 Finder 中打开", action: #selector(openURLItem(_:)), keyEquivalent: "")
                openFinder.target = self
                openFinder.representedObject = folderURL

                let reveal = menu.addItem(withTitle: "在 Finder 中显示", action: #selector(revealPathInFinder(_:)), keyEquivalent: "")
                reveal.target = self
                reveal.representedObject = folderURL
            }
            let rename = menu.addItem(withTitle: "自定义显示名称…", action: #selector(renameEntryFromMenu(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = entry.id

        case .url:
            if let webURL = entry.targetWebURL {
                let openWeb = menu.addItem(withTitle: "在浏览器中打开", action: #selector(openURLItem(_:)), keyEquivalent: "")
                openWeb.target = self
                openWeb.representedObject = webURL

                let copy = menu.addItem(withTitle: "复制链接", action: #selector(copyURLString(_:)), keyEquivalent: "")
                copy.target = self
                copy.representedObject = webURL.absoluteString
            }
            let rename = menu.addItem(withTitle: "编辑名称…", action: #selector(renameEntryFromMenu(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = entry.id

        case .divider:
            break
        }

        let insertDiv = menu.addItem(withTitle: "在下方插入分隔线", action: #selector(insertDividerBelow(_:)), keyEquivalent: "")
        insertDiv.target = self
        insertDiv.representedObject = entry.id

        let removeTitle = entry.kind == .divider ? "移除分隔线" : "从副 Dock 移除"
        let remove = menu.addItem(withTitle: removeTitle, action: #selector(removeEntryFromMenu(_:)), keyEquivalent: "")
        remove.target = self
        remove.representedObject = entry.id
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsTracking = false
        onInteractionChange?()
    }

    @objc private func toggleAutoHideFromMenu() { toggleAutoHide?() }
    @objc private func openPreferencesFromMenu() { openPreferences?() }

    @objc private func appendDividerFromMenu() {
        store.append(.divider())
        rebuildIcons()
    }

    @objc private func insertDividerBelow(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let idx = store.entries.firstIndex(where: { $0.id == id }) else { return }
        store.insert(.divider(), at: idx + 1)
        rebuildIcons()
    }

    @objc private func unhideRunningApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == bundleID {
            app.unhide()
            app.activate()
        }
    }

    @objc private func activateRunningApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == bundleID {
            app.activate()
        }
    }

    @objc private func hideRunningApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == bundleID {
            app.hide()
        }
    }

    @objc private func quitRunningApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == bundleID {
            app.terminate()
        }
    }

    @objc private func forceQuitRunningApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        let name = store.entries.first { $0.bundleID == bundleID }?.displayName ?? bundleID
        let previous = activateForInput()
        menuIsTracking = true
        onInteractionChange?()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "确定要强制退出“\(name)”吗？"
        alert.informativeText = "未保存的更改将会丢失。"
        alert.addButton(withTitle: "强制退出")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == bundleID {
                app.forceTerminate()
            }
        }
        menuIsTracking = false
        restoreFocus(to: previous)
        onInteractionChange?()
    }

    @objc private func revealPathInFinder(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func openURLItem(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func copyURLString(_ sender: NSMenuItem) {
        guard let str = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(str, forType: .string)
    }

    @objc private func renameEntryFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let entry = store.entries.first(where: { $0.id == id }) else { return }
        let previous = activateForInput()
        menuIsTracking = true
        onInteractionChange?()

        let alert = NSAlert()
        alert.messageText = "编辑显示名称"
        alert.informativeText = "留空则自动使用默认名称。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = entry.title ?? entry.displayName
        alert.accessoryView = field
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = field

        if alert.runModal() == .alertFirstButtonReturn {
            store.updateTitle(for: id, title: field.stringValue)
            rebuildIcons()
        }
        menuIsTracking = false
        restoreFocus(to: previous)
        onInteractionChange?()
    }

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

    @objc private func removeEntryFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        store.remove(id)
        rebuildIcons()
    }

    // MARK: Item Activation (Stage E2, E4)

    @objc private func activateItem(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue,
              let entry = store.entries.first(where: { $0.id == id }) else { return }

        switch entry.kind {
        case .app:
            guard let url = entry.applicationURL else {
                offerRemovalOfMissingEntry(entry)
                return
            }
            if settings.clickActiveToHide,
               let front = NSWorkspace.shared.frontmostApplication,
               front.bundleIdentifier == entry.bundleID,
               !front.isHidden {
                front.hide()
                onItemActivated?()
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                if let error { NSLog("RightSideDock: %@", error.localizedDescription) }
            }
            onItemActivated?()

        case .folder:
            guard let folderURL = entry.folderURL else {
                offerRemovalOfMissingEntry(entry)
                return
            }
            if popover.isShown, activeFolderPopoverID == entry.id {
                popover.performClose(nil)
                return
            }
            if popover.isShown {
                popover.performClose(nil)
            }
            activeFolderPopoverID = entry.id
            let browser = FolderPopoverController(folderURL: folderURL) { [weak self] in
                self?.popover.performClose(nil)
                self?.onItemActivated?()
            }
            popover.contentViewController = browser
            appActiveBeforePopover = activateForInput()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: inwardPopoverEdge)
            onInteractionChange?()

        case .url:
            guard let webURL = entry.targetWebURL else { return }
            NSWorkspace.shared.open(webURL)
            onItemActivated?()

        case .divider:
            break
        }
    }

    private func offerRemovalOfMissingEntry(_ entry: DockEntry) {
        let previous = activateForInput()
        menuIsTracking = true
        onInteractionChange?()
        let alert = NSAlert()
        let kindWord = entry.kind == .folder ? "文件夹" : "应用"
        alert.messageText = "找不到“\(entry.displayName)”"
        alert.informativeText = "该\(kindWord)可能已被卸载、删除或移动。要从副 Dock 中移除它吗？"
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "保留")
        let response = alert.runModal()
        menuIsTracking = false
        if response == .alertFirstButtonReturn {
            store.remove(entry.id)
        }
        rebuildIcons()
        restoreFocus(to: previous)
        onInteractionChange?()
    }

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

    @objc func handleMoreClick() {
        if popover.isShown, activeFolderPopoverID == nil {
            popover.performClose(nil)
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        }
        activeFolderPopoverID = nil
        let picker = AppPicker(excluding: Set(store.entries.map(\.id))) { [weak self] action in
            self?.handlePickerAction(action)
        }
        popover.contentViewController = picker
        appActiveBeforePopover = activateForInput()
        popover.show(relativeTo: moreButton.bounds, of: moreButton, preferredEdge: inwardPopoverEdge)
        onInteractionChange?()
        picker.scan()
    }

    private func handlePickerAction(_ action: AppPickerAction) {
        switch action {
        case .addEntry(let entry):
            guard store.append(entry) else { return }
            popover.performClose(nil)
            rebuildIcons()
        case .addDivider:
            store.append(.divider())
            popover.performClose(nil)
            rebuildIcons()
        case .openSettings:
            popover.performClose(nil)
            openPreferences?()
        case .pickFolder:
            popover.performClose(nil)
            promptForFolder()
        case .promptURL:
            popover.performClose(nil)
            promptForWebURL()
        }
    }

    private func promptForFolder() {
        let previous = activateForInput()
        menuIsTracking = true
        onInteractionChange?()

        let panel = NSOpenPanel()
        panel.title = "选择要固定到副 Dock 的文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false

        if panel.runModal() == .OK {
            var added = false
            for url in panel.urls {
                added = store.append(.folder(path: url.path)) || added
            }
            if added { rebuildIcons() }
        }
        menuIsTracking = false
        restoreFocus(to: previous)
        onInteractionChange?()
    }

    private func promptForWebURL() {
        let previous = activateForInput()
        menuIsTracking = true
        onInteractionChange?()

        let alert = NSAlert()
        alert.messageText = "添加网址到副 Dock"
        alert.informativeText = "输入网址（如 https://github.com）及可选显示名称："

        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 6
        container.frame = NSRect(x: 0, y: 0, width: 290, height: 58)

        let urlField = NSTextField(frame: NSRect(x: 0, y: 0, width: 290, height: 24))
        urlField.placeholderString = "https://example.com"
        let titleField = NSTextField(frame: NSRect(x: 0, y: 0, width: 290, height: 24))
        titleField.placeholderString = "显示名称（可选）"
        NSLayoutConstraint.activate([
            urlField.widthAnchor.constraint(equalToConstant: 290),
            titleField.widthAnchor.constraint(equalToConstant: 290)
        ])
        container.addArrangedSubview(urlField)
        container.addArrangedSubview(titleField)

        alert.accessoryView = container
        alert.addButton(withTitle: "添加")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = urlField

        if alert.runModal() == .alertFirstButtonReturn {
            if let entry = DockEntry.webURL(urlField.stringValue, title: titleField.stringValue) {
                if store.append(entry) { rebuildIcons() }
            } else {
                NSSound.beep()
            }
        }
        menuIsTracking = false
        restoreFocus(to: previous)
        onInteractionChange?()
    }

    func popoverDidShow(_ notification: Notification) {
        if let picker = popover.contentViewController as? AppPicker {
            picker.focusSearch()
        } else if let browser = popover.contentViewController as? FolderPopoverController {
            browser.focusList()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        activeFolderPopoverID = nil
        restoreFocus(to: appActiveBeforePopover)
        appActiveBeforePopover = nil
        onInteractionChange?()
    }
}
