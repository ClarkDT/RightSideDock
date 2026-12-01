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

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    override func draw(_ dirtyRect: NSRect) {
        if isDividerItem {
            let lineWidth = max(18, bounds.width - 16)
            let lineRect = NSRect(
                x: bounds.midX - lineWidth / 2,
                y: bounds.midY - 0.5,
                width: lineWidth,
                height: 1.0
            )
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let baseAlpha: CGFloat = isDark ? 0.14 : 0.10
            let alpha: CGFloat = isHovered ? 0.34 : baseAlpha
            NSColor.labelColor.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: lineRect, xRadius: 0.5, yRadius: 0.5).fill()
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
            NSColor.labelColor.withAlphaComponent(0.70).setFill()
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

    func pulseArrival() {
        guard !isDividerItem else { return }
        animateScale(to: max(1.16, hoverScale), animated: false)
        DispatchQueue.main.async { [weak self] in
            self?.animateScale(to: 1.0, animated: true)
        }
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

// MARK: - 2. 底部极简无底框「⋯」更多操作入口（悬停仅提亮三点，无跑道圆底框，紧凑识别区对齐顶部空间）
final class MoreTriggerButton: NSButton {
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isBordered = false
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        layer?.backgroundColor = nil
        alphaValue = 0.36

        if let symbol = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "更多操作") {
            let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
            image = symbol.withSymbolConfiguration(config)
            contentTintColor = .labelColor
        } else {
            title = "⋯"
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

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
            ctx.duration = 0.14
            animator().alphaValue = 0.85
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            animator().alphaValue = 0.36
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

/// Subtle top handle indicating the Dock can be dragged across the screen.
/// Forwards mouse-down events up to `RightSideDockView` while providing hover & cursor feedback.
final class DragGripView: NSView {
    private var trackingArea: NSTrackingArea?
    private let pillLayer = CALayer()
    private var isHovered = false { didSet { refreshColor() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        toolTip = tr("拖动调整停靠位置 · 双击开启/关闭自动隐藏", "Drag to move Dock · Double-click to toggle Auto-Hide")
        pillLayer.cornerRadius = 1.75
        layer?.addSublayer(pillLayer)
        refreshColor()
    }

    /// Brief accent flash when double-clicking the top bar toggles Auto-Hide.
    func flashToggleFeedback() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            pillLayer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            self?.refreshColor()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColor()
    }

    private func refreshColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let alpha: CGFloat = isHovered ? 0.34 : 0.11
            pillLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(alpha).cgColor
        }
    }

    override func layout() {
        super.layout()
        let w: CGFloat = 18
        let h: CGFloat = 3.0
        pillLayer.frame = CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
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
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }
}

/// Translucent outline shown at the destination edge/alignment while dragging the Dock.
final class SnapPreviewOverlay {
    private var panel: NSPanel?
    private var lastTargetRect: NSRect = .zero

    func show(visualRect: NSRect, below dockWindow: NSWindow) {
        let win: NSPanel
        if let existing = panel {
            win = existing
        } else {
            let created = NSPanel(
                contentRect: visualRect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = false
            created.ignoresMouseEvents = true
            created.level = .floating
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            created.isReleasedWhenClosed = false

            let box = NSView(frame: NSRect(origin: .zero, size: visualRect.size))
            box.wantsLayer = true
            box.autoresizingMask = [.width, .height]
            box.layer?.cornerRadius = 20
            box.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
            box.layer?.borderWidth = 1.5
            box.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.58).cgColor
            created.contentView = box
            created.alphaValue = 0
            panel = created
            win = created
        }

        if !win.isVisible {
            lastTargetRect = visualRect
            win.setFrame(visualRect, display: true)
            win.order(.below, relativeTo: dockWindow.windowNumber)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                win.animator().alphaValue = 1
            }
        } else if lastTargetRect != visualRect {
            lastTargetRect = visualRect
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                win.animator().setFrame(visualRect, display: true)
            }
        }
    }

    func hide() {
        guard let win = panel, win.isVisible else { return }
        lastTargetRect = .zero
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            win.animator().alphaValue = 0
        }, completionHandler: {
            win.orderOut(nil)
        })
    }
}

// MARK: - 4. 副 Dock 栏主体视图
final class RightSideDockView: NSView, NSPopoverDelegate, NSMenuDelegate {
    private let shadowContainer = NSView()
    private let visualEffectView = NSVisualEffectView()
    private let innerRimView = PassthroughView()

    // Fixed top pinned zone (never scrolls, never enters the scroll fade mask)
    private let pinnedContainer = FlippedView()
    private let pinnedStackView = NSStackView()
    private var pinnedHeight: NSLayoutConstraint!
    private let pinnedSeparatorContainer = PassthroughView()
    private let pinnedZoneSeparator = PassthroughView()
    private var pinnedSeparatorHeight: NSLayoutConstraint!
    private var pinnedSeparatorWidth: NSLayoutConstraint!

    // Scrollable normal zone below the pinned separator line (with top/bottom fade mask)
    private let scrollMaskContainer = NSView()
    private let scrollFadeMaskLayer = CAGradientLayer()
    private let appsStackView = NSStackView()
    private var appsStackTopConstraint: NSLayoutConstraint!
    private let iconScroll = NSScrollView()
    private let iconDocument = FlippedView()
    private var iconHeight: NSLayoutConstraint!

    private struct ReorderDrag {
        let button: DockItemButton
        let isPinnedZone: Bool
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
    private var baseIconCache: [String: NSImage] = [:]
    private weak var dropTargetButton: DockItemButton?
    private var externalDragActive = false
    private var systemDockHoverActive = false
    private(set) var panelDragActive = false
    private var appActiveBeforePopover: NSRunningApplication?

    var onLayoutChange: (() -> Void)?
    var onInteractionChange: (() -> Void)?
    var onItemActivated: (() -> Void)?
    var toggleAutoHide: (() -> Void)?
    var updatePositionFromMenu: ((DockEdge?, DockVerticalAlignment?) -> Void)?
    /// Passes the dragged panel frame in screen coordinates (snap uses the bar's midpoint).
    var onPanelDragMoved: ((NSRect) -> Void)?
    var onPanelDragEnded: ((NSRect) -> Void)?
    /// Opens Settings; the argument is the app that had focus before, to restore on close.
    var openPreferences: ((NSRunningApplication?) -> Void)?

    var hasOpenInteraction: Bool {
        popover.isShown || menuIsTracking || reorderDrag != nil || externalDragActive || panelDragActive || systemDockHoverActive
    }

    private let dropSlotIndicator = PassthroughView()
    private let dragGrip = DragGripView(frame: .zero)
    private let moreButton = MoreTriggerButton(frame: NSRect(x: 0, y: 0, width: 26, height: 10))

    private var allItemButtons: [DockItemButton] {
        pinnedStackView.arrangedSubviews.compactMap { $0 as? DockItemButton }
            + appsStackView.arrangedSubviews.compactMap { $0 as? DockItemButton }
    }

    var fixedPinnedHeaderCount: Int { pinnedStackView.arrangedSubviews.count }
    var scrollableUnpinnedCount: Int { appsStackView.arrangedSubviews.count }
    var moreButtonRecognitionSize: NSSize { moreButton.frame.size }

    private let cornerRadius: CGFloat = 20.0
    private let outerShadowPadding: CGFloat = DockSettings.outerShadowPadding
    private let observeSystemEvents: Bool

    init(store: DockStore, settings: DockSettings, observeSystemEvents: Bool = true) {
        self.store = store
        self.settings = settings
        self.observeSystemEvents = observeSystemEvents
        super.init(frame: NSRect(x: 0, y: 0, width: settings.panelWidth, height: 1))
        setupUI()
        rebuildIcons()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applySettings(_ newSettings: DockSettings) {
        let old = settings
        guard newSettings != old else { return }
        settings = newSettings
        pinnedStackView.spacing = settings.iconSpacing
        appsStackView.spacing = settings.iconSpacing

        if newSettings.edge != old.edge {
            // Running dots are attached to the opposite side; a full rebuild is simplest.
            rebuildIcons()
            return
        }
        if newSettings.hoverScale != old.hoverScale {
            for button in allItemButtons {
                button.hoverScale = settings.hoverScale
            }
        }
        if newSettings.iconSize != old.iconSize {
            resizeIconsInPlace()
        }
        if newSettings.iconSize != old.iconSize || newSettings.iconSpacing != old.iconSpacing {
            pinnedSeparatorWidth.constant = max(18, settings.buttonSize - 16)
            onLayoutChange?()
        }
    }

    /// Resizes existing buttons without re-resolving apps through LaunchServices or rebuilding
    /// menus — keeps the "图标大小" slider smooth while dragging.
    private func resizeIconsInPlace() {
        let iconPt = settings.iconSize
        let buttonPt = settings.buttonSize
        let entriesByID = Dictionary(store.entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for button in allItemButtons {
            for constraint in button.constraints where constraint.firstItem === button && constraint.secondItem == nil {
                if constraint.firstAttribute == .width {
                    constraint.constant = buttonPt
                } else if constraint.firstAttribute == .height, !button.isDividerItem {
                    constraint.constant = buttonPt
                }
            }
            guard !button.isDividerItem, let id = button.identifier?.rawValue,
                  let entry = entriesByID[id] else { continue }
            if entry.kind == .url {
                button.image = entry.iconImage(pointSize: iconPt) // drawn procedurally, cheap
            } else if let current = button.image, let copy = current.copy() as? NSImage {
                copy.size = NSSize(width: iconPt, height: iconPt) // keeps all bitmap reps
                button.image = copy
            }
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
        shadowContainer.layer?.shadowOpacity = 0.22
        shadowContainer.layer?.shadowRadius = 15.0
        shadowContainer.layer?.shadowOffset = NSSize(width: 0, height: -4)
        addSubview(shadowContainer)

        visualEffectView.wantsLayer = true
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.material = .hudWindow
        visualEffectView.state = .active
        visualEffectView.layer?.cornerRadius = cornerRadius
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.layer?.borderWidth = 0.5
        shadowContainer.addSubview(visualEffectView)

        // Native macOS Dock double-rim optical edge: outer hairline keyline + inner white specular bevel.
        innerRimView.wantsLayer = true
        innerRimView.translatesAutoresizingMaskIntoConstraints = false
        innerRimView.layer?.cornerRadius = cornerRadius - 0.5
        innerRimView.layer?.borderWidth = 0.75
        visualEffectView.addSubview(innerRimView)

        pinnedStackView.orientation = .vertical
        pinnedStackView.alignment = .centerX
        pinnedStackView.spacing = settings.iconSpacing
        pinnedStackView.translatesAutoresizingMaskIntoConstraints = false
        pinnedStackView.setContentHuggingPriority(.required, for: .vertical)
        pinnedStackView.setContentCompressionResistancePriority(.required, for: .vertical)

        pinnedContainer.wantsLayer = true
        pinnedContainer.translatesAutoresizingMaskIntoConstraints = false
        pinnedContainer.addSubview(pinnedStackView)
        visualEffectView.addSubview(pinnedContainer)
        pinnedHeight = pinnedContainer.heightAnchor.constraint(equalToConstant: 0)
        pinnedHeight.isActive = true

        pinnedSeparatorContainer.wantsLayer = true
        pinnedSeparatorContainer.translatesAutoresizingMaskIntoConstraints = false
        pinnedSeparatorContainer.isHidden = true
        pinnedZoneSeparator.wantsLayer = true
        pinnedZoneSeparator.layer?.cornerRadius = 0.5
        pinnedZoneSeparator.translatesAutoresizingMaskIntoConstraints = false
        pinnedSeparatorContainer.addSubview(pinnedZoneSeparator)
        visualEffectView.addSubview(pinnedSeparatorContainer)
        pinnedSeparatorHeight = pinnedSeparatorContainer.heightAnchor.constraint(equalToConstant: 0)
        pinnedSeparatorHeight.isActive = true
        pinnedSeparatorWidth = pinnedZoneSeparator.widthAnchor.constraint(equalToConstant: max(18, settings.buttonSize - 16))
        pinnedSeparatorWidth.isActive = true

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

        if observeSystemEvents {
            let workspaceCenter = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didLaunchApplicationNotification,
                         NSWorkspace.didTerminateApplicationNotification] {
                workspaceCenter.addObserver(self, selector: #selector(runningAppsChanged(_:)), name: name, object: nil)
            }
            for name in [NSWorkspace.didMountNotification,
                         NSWorkspace.didUnmountNotification] {
                workspaceCenter.addObserver(self, selector: #selector(volumesChanged(_:)), name: name, object: nil)
            }
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            appFolderWatchers = ["/Applications", home + "/Applications"].compactMap {
                DirectoryWatcher(path: $0) { [weak self] in
                    InstalledApp.invalidateCache()
                    self?.scheduleAvailabilityCheck()
                }
            }
        }

        dragGrip.translatesAutoresizingMaskIntoConstraints = false
        visualEffectView.addSubview(dragGrip)

        scrollMaskContainer.wantsLayer = true
        scrollMaskContainer.translatesAutoresizingMaskIntoConstraints = false
        scrollFadeMaskLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        scrollFadeMaskLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        scrollMaskContainer.addSubview(iconScroll)
        visualEffectView.addSubview(scrollMaskContainer)

        dropSlotIndicator.wantsLayer = true
        dropSlotIndicator.layer?.cornerRadius = 1.5
        dropSlotIndicator.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.92).cgColor
        dropSlotIndicator.isHidden = true
        visualEffectView.addSubview(dropSlotIndicator)

        iconScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(iconScrollBoundsChanged),
            name: NSView.boundsDidChangeNotification,
            object: iconScroll.contentView
        )

        iconHeight = scrollMaskContainer.heightAnchor.constraint(equalToConstant: 0)
        // Slightly below `.required` (1000) so transient panel-resize frames flex the scroll viewport
        // instead of ever breaking `moreButton`'s compact 10pt height or the frozen pinned header!
        iconHeight.priority = NSLayoutConstraint.Priority(999)
        iconHeight.isActive = true

        popover.behavior = .transient
        popover.delegate = self

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        moreButton.setContentHuggingPriority(.defaultLow, for: .vertical)
        moreButton.toolTip = tr("更多操作（搜索添加 / 文件夹 / 网址 / 设置）", "More (Add Apps / Folder / URL / Settings)")
        moreButton.target = self
        moreButton.action = #selector(handleMoreClick)
        moreButton.menu = dockMenu(for: nil)
        visualEffectView.addSubview(moreButton)
        refreshAdaptiveColors()

        appsStackTopConstraint = appsStackView.topAnchor.constraint(equalTo: iconDocument.topAnchor, constant: 0)

        NSLayoutConstraint.activate([
            shadowContainer.topAnchor.constraint(equalTo: topAnchor, constant: outerShadowPadding),
            shadowContainer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -outerShadowPadding),
            shadowContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: outerShadowPadding),
            shadowContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -outerShadowPadding),

            visualEffectView.topAnchor.constraint(equalTo: shadowContainer.topAnchor),
            visualEffectView.bottomAnchor.constraint(equalTo: shadowContainer.bottomAnchor),
            visualEffectView.leadingAnchor.constraint(equalTo: shadowContainer.leadingAnchor),
            visualEffectView.trailingAnchor.constraint(equalTo: shadowContainer.trailingAnchor),

            innerRimView.topAnchor.constraint(equalTo: visualEffectView.topAnchor, constant: 0.5),
            innerRimView.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor, constant: -0.5),
            innerRimView.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor, constant: 0.5),
            innerRimView.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor, constant: -0.5),

            dragGrip.topAnchor.constraint(equalTo: visualEffectView.topAnchor, constant: 4),
            dragGrip.centerXAnchor.constraint(equalTo: visualEffectView.centerXAnchor),
            dragGrip.widthAnchor.constraint(equalToConstant: 32),
            dragGrip.heightAnchor.constraint(equalToConstant: 9),

            pinnedContainer.topAnchor.constraint(equalTo: visualEffectView.topAnchor, constant: 15),
            pinnedContainer.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor),
            pinnedContainer.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor),

            pinnedStackView.topAnchor.constraint(equalTo: pinnedContainer.topAnchor),
            pinnedStackView.leadingAnchor.constraint(equalTo: pinnedContainer.leadingAnchor),
            pinnedStackView.trailingAnchor.constraint(equalTo: pinnedContainer.trailingAnchor),

            pinnedSeparatorContainer.topAnchor.constraint(equalTo: pinnedContainer.bottomAnchor),
            pinnedSeparatorContainer.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor),
            pinnedSeparatorContainer.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor),

            pinnedZoneSeparator.centerXAnchor.constraint(equalTo: pinnedSeparatorContainer.centerXAnchor),
            pinnedZoneSeparator.bottomAnchor.constraint(equalTo: pinnedSeparatorContainer.bottomAnchor, constant: -2),
            pinnedZoneSeparator.heightAnchor.constraint(equalToConstant: 1.0),

            scrollMaskContainer.topAnchor.constraint(equalTo: pinnedSeparatorContainer.bottomAnchor),
            scrollMaskContainer.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor),
            scrollMaskContainer.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor),

            iconScroll.topAnchor.constraint(equalTo: scrollMaskContainer.topAnchor),
            iconScroll.bottomAnchor.constraint(equalTo: scrollMaskContainer.bottomAnchor),
            iconScroll.leadingAnchor.constraint(equalTo: scrollMaskContainer.leadingAnchor),
            iconScroll.trailingAnchor.constraint(equalTo: scrollMaskContainer.trailingAnchor),

            appsStackTopConstraint,
            appsStackView.leadingAnchor.constraint(equalTo: iconDocument.leadingAnchor),
            appsStackView.trailingAnchor.constraint(equalTo: iconDocument.trailingAnchor),

            // Symmetrical with top `dragGrip` space (`4 + 9 + 2 = 15pt` top vs `2 + 10 + 4 = 16pt` bottom)
            moreButton.topAnchor.constraint(equalTo: scrollMaskContainer.bottomAnchor, constant: 2),
            moreButton.centerXAnchor.constraint(equalTo: visualEffectView.centerXAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 26),
            moreButton.heightAnchor.constraint(equalToConstant: 10),
            moreButton.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor, constant: -4)
        ])
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAdaptiveColors()
    }

    private var isDarkAppearance: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private var currentRunningDotCGColor: CGColor {
        let dark = isDarkAppearance
        var result = NSColor.white.withAlphaComponent(0.45).cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            result = dark
                ? NSColor.white.withAlphaComponent(0.46).cgColor
                : NSColor.labelColor.withAlphaComponent(0.32).cgColor
        }
        return result
    }

    private func refreshAdaptiveColors() {
        let dark = isDarkAppearance
        let dotColor = currentRunningDotCGColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            // Outer subtle dark keyline + inner specular white glass rim (native macOS Dock style)
            visualEffectView.layer?.borderColor = NSColor.black.withAlphaComponent(dark ? 0.46 : 0.13).cgColor
            innerRimView.layer?.borderColor = NSColor.white.withAlphaComponent(dark ? 0.20 : 0.56).cgColor
            dropSlotIndicator.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.92).cgColor
            pinnedZoneSeparator.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(dark ? 0.14 : 0.10).cgColor
            for dot in runningDots.values {
                dot.layer?.backgroundColor = dotColor
            }
        }
    }

    override func layout() {
        super.layout()
        shadowContainer.layer?.shadowPath = CGPath(
            roundedRect: shadowContainer.bounds, cornerWidth: cornerRadius,
            cornerHeight: cornerRadius, transform: nil
        )
        // Keep inner specular rim above dynamic subviews
        if innerRimView.superview === visualEffectView {
            visualEffectView.addSubview(innerRimView, positioned: .above, relativeTo: nil)
        }
        updateScrollFadeMask()
    }

    @objc private func iconScrollBoundsChanged() {
        updateScrollFadeMask()
    }

    /// Resident, continuous `smoothstep` optical feathering at the top and bottom of the scroll
    /// viewport — zero threshold pop, smoothly dissolving icons as they approach the boundary.
    private func updateScrollFadeMask() {
        let viewportH = scrollMaskContainer.bounds.height
        let docHeight = iconDocument.frame.height

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        guard viewportH > 1, docHeight > viewportH + 1 else {
            scrollMaskContainer.layer?.mask = nil
            CATransaction.commit()
            return
        }

        let clipBounds = iconScroll.contentView.bounds
        // Deeper, softer feather zone (~1.15 icon heights on bottom, ~0.85 on top) with 8-stop
        // perceptual easing so scrolling downward melts bottom icons smoothly before `⋯`.
        let topZone: CGFloat = min(32.0, viewportH * 0.24)
        let botZone: CGFloat = min(46.0, viewportH * 0.32)
        let fTop = Double(topZone / viewportH)
        let fBot = Double(botZone / viewportH)

        func smoothstep(_ x: CGFloat) -> CGFloat {
            let t = min(1.0, max(0.0, x))
            return t * t * (3.0 - 2.0 * t)
        }

        let topP = smoothstep(clipBounds.minY / topZone)
        let botP = smoothstep((docHeight - clipBounds.maxY) / botZone)

        let topA0 = 1.0 - topP
        let topA1 = 1.0 - 0.72 * topP
        let topA2 = 1.0 - 0.28 * topP

        let botA2 = 1.0 - 0.24 * botP
        let botA1 = 1.0 - 0.68 * botP
        let botA0 = 1.0 - botP

        scrollFadeMaskLayer.frame = scrollMaskContainer.bounds
        scrollFadeMaskLayer.colors = [
            NSColor.black.withAlphaComponent(topA0).cgColor,
            NSColor.black.withAlphaComponent(topA1).cgColor,
            NSColor.black.withAlphaComponent(topA2).cgColor,
            NSColor.black.cgColor,
            NSColor.black.cgColor,
            NSColor.black.withAlphaComponent(botA2).cgColor,
            NSColor.black.withAlphaComponent(botA1).cgColor,
            NSColor.black.withAlphaComponent(botA0).cgColor
        ]
        scrollFadeMaskLayer.locations = [
            0.0,
            NSNumber(value: fTop * 0.35),
            NSNumber(value: fTop * 0.72),
            NSNumber(value: fTop),
            NSNumber(value: 1.0 - fBot),
            NSNumber(value: 1.0 - fBot * 0.70),
            NSNumber(value: 1.0 - fBot * 0.34),
            1.0
        ]
        if scrollMaskContainer.layer?.mask !== scrollFadeMaskLayer {
            scrollMaskContainer.layer?.mask = scrollFadeMaskLayer
        }
        CATransaction.commit()
    }

    func panelHeight(maximum: CGFloat) -> CGFloat {
        pinnedStackView.layoutSubtreeIfNeeded()
        appsStackView.layoutSubtreeIfNeeded()

        let hasPinned = !pinnedStackView.arrangedSubviews.isEmpty
        let hasUnpinned = !appsStackView.arrangedSubviews.isEmpty
        let hasBothZones = hasPinned && hasUnpinned

        let baseChromeHeight: CGFloat = 28 + 15 + 16 // outerShadow (28) + top (15) + bottom (2 + 10 + 4 = 16)
        let sepH: CGFloat = hasBothZones ? (round(settings.iconSpacing * 0.55) + 5) : 0
        pinnedSeparatorContainer.isHidden = !hasBothZones
        pinnedSeparatorHeight.constant = sepH
        pinnedSeparatorWidth.constant = max(18, settings.buttonSize - 16)

        let rawPinnedH = hasPinned ? pinnedStackView.fittingSize.height : 0
        let minScrollReserve: CGFloat = hasUnpinned ? settings.buttonSize : 0
        let maxPinnedH = max(0, maximum - baseChromeHeight - sepH - minScrollReserve)
        let clampedPinnedH = min(rawPinnedH, maxPinnedH)
        pinnedHeight.constant = clampedPinnedH
        pinnedContainer.isHidden = !hasPinned

        let topDocPad: CGFloat = hasBothZones ? max(4, round(settings.iconSpacing * 0.55)) : 0
        appsStackTopConstraint.constant = topDocPad

        let unpinnedContentH = hasUnpinned ? appsStackView.fittingSize.height : 0
        let availableScrollH = max(0, maximum - baseChromeHeight - clampedPinnedH - sepH)
        let rawDocH = hasUnpinned ? (topDocPad + unpinnedContentH) : 0
        let overflows = rawDocH > availableScrollH + 0.5
        let bottomScrollPad: CGFloat = overflows ? 4 : 0
        let totalDocHeight = hasUnpinned ? (rawDocH + bottomScrollPad) : 0

        iconDocument.frame.size = NSSize(width: settings.dockVisualWidth, height: totalDocHeight)
        iconHeight.constant = min(totalDocHeight, availableScrollH)
        layoutSubtreeIfNeeded()
        updateScrollFadeMask()
        return baseChromeHeight + clampedPinnedH + sepH + iconHeight.constant
    }

    override func scrollWheel(with event: NSEvent) {
        // Forwarding wheel/trackpad gestures that start over the frozen pinned header down into
        // `iconScroll` lets the user scroll the unpinned list seamlessly while pinned icons stay put.
        let ptInMask = scrollMaskContainer.convert(event.locationInWindow, from: nil)
        if !scrollMaskContainer.bounds.contains(ptInMask), !appsStackView.arrangedSubviews.isEmpty {
            iconScroll.scrollWheel(with: event)
            return
        }
        super.scrollWheel(with: event)
    }

    func refreshLocalizedChrome() {
        dragGrip.toolTip = tr("拖动调整停靠位置 · 双击开启/关闭自动隐藏", "Drag to move Dock · Double-click to toggle Auto-Hide")
        moreButton.toolTip = tr("更多操作（搜索添加 / 文件夹 / 网址 / 设置）", "More (Add Apps / Folder / URL / Settings)")
    }

    func invalidateIconCache() {
        baseIconCache.removeAll()
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel = window, reorderDrag == nil, !externalDragActive else {
            super.mouseDown(with: event)
            return
        }
        let localInChrome = visualEffectView.convert(event.locationInWindow, from: nil)
        let gripHitRect = dragGrip.frame.insetBy(dx: -8, dy: -4)
        if event.clickCount == 2, gripHitRect.contains(localInChrome) {
            dragGrip.flashToggleFeedback()
            toggleAutoHide?()
            return
        }
        let startScreen = panel.convertPoint(toScreen: event.locationInWindow)
        let startOrigin = panel.frame.origin
        var currentFrame = panel.frame

        while let next = panel.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let currentScreen = panel.convertPoint(toScreen: next.locationInWindow)
            let dx = currentScreen.x - startScreen.x
            let dy = currentScreen.y - startScreen.y

            if !panelDragActive {
                if next.type == .leftMouseUp { return }
                guard hypot(dx, dy) >= 4 else { continue }
                if popover.isShown { popover.performClose(nil) }
                panelDragActive = true
                onInteractionChange?()
                NSCursor.closedHand.push()
                panel.alphaValue = 0.88
            }

            let newOrigin = NSPoint(x: round(startOrigin.x + dx), y: round(startOrigin.y + dy))
            panel.setFrameOrigin(newOrigin)
            currentFrame = panel.frame
            if next.type == .leftMouseDragged {
                onPanelDragMoved?(currentFrame)
            } else if next.type == .leftMouseUp {
                break
            }
        }

        if panelDragActive {
            NSCursor.pop()
            panel.alphaValue = 1.0
            panelDragActive = false
            onPanelDragEnded?(currentFrame)
            onInteractionChange?()
        }
    }

    func rebuildIcons() {
        for view in pinnedStackView.arrangedSubviews {
            pinnedStackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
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
        var activeCacheKeys: Set<String> = []

        for entry in store.entries {
            let targetStack = entry.isPinned ? pinnedStackView : appsStackView
            let dotHost: NSView = entry.isPinned ? pinnedContainer : iconDocument

            let button = DockItemButton(frame: .zero)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.identifier = NSUserInterfaceItemIdentifier(entry.id)
            button.hoverScale = settings.hoverScale
            button.onDragStateChange = { [weak self] button, active in
                self?.setReorderDrag(for: button, active: active)
            }
            button.onDragOut = { [weak self] button, point in
                self?.removeByDragOut(button, at: point)
            }
            button.menu = dockMenu(for: entry)

            if entry.kind == .divider {
                button.toolTip = entry.toolTipText(resolvedURL: nil)
                button.setAccessibilityLabel(entry.displayName(resolvedURL: nil))
                button.isDividerItem = true
                targetStack.addArrangedSubview(button)
                NSLayoutConstraint.activate([
                    button.widthAnchor.constraint(equalToConstant: buttonPt),
                    button.heightAnchor.constraint(equalToConstant: 12)
                ])
            } else {
                let resolved = entry.resolvedTargetURL()
                let available = resolved != nil
                if !available { missing.insert(entry.id) }
                button.toolTip = entry.toolTipText(resolvedURL: resolved)
                button.setAccessibilityLabel(entry.displayName(resolvedURL: resolved))

                let cachedBase: NSImage?
                if entry.kind == .app || entry.kind == .folder {
                    let cacheKey = "\(entry.id)|\(resolved?.path ?? "missing")"
                    activeCacheKeys.insert(cacheKey)
                    if let hit = baseIconCache[cacheKey] {
                        cachedBase = hit
                    } else if let loaded = entry.baseIconImage(resolvedURL: resolved) {
                        baseIconCache[cacheKey] = loaded
                        cachedBase = loaded
                    } else {
                        cachedBase = nil
                    }
                } else {
                    cachedBase = nil
                }

                button.image = entry.iconImage(pointSize: iconPt, resolvedURL: resolved, cachedBase: cachedBase)
                button.restingAlpha = available ? 1.0 : 0.4
                button.target = self
                button.action = #selector(activateItem(_:))
                targetStack.addArrangedSubview(button)
                NSLayoutConstraint.activate([
                    button.widthAnchor.constraint(equalToConstant: buttonPt),
                    button.heightAnchor.constraint(equalToConstant: buttonPt)
                ])
                if entry.kind == .app {
                    addRunningDot(for: button, entryID: entry.id, in: dotHost)
                }
            }
        }
        baseIconCache = baseIconCache.filter { activeCacheKeys.contains($0.key) }
        updateRunningIndicators()
        if let picker = popover.contentViewController as? AppPicker {
            picker.updateExcluded(Set(store.entries.map(\.id)))
        }
        onLayoutChange?()
    }

    private func addRunningDot(for button: DockItemButton, entryID: String, in hostView: NSView) {
        let dot = PassthroughView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 1.75
        dot.layer?.backgroundColor = currentRunningDotCGColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.isHidden = true
        hostView.addSubview(dot)
        let horizontalConstraint: NSLayoutConstraint
        if settings.edge == .right {
            horizontalConstraint = dot.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 3.5)
        } else {
            horizontalConstraint = dot.trailingAnchor.constraint(equalTo: button.leadingAnchor, constant: -3.5)
        }
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 3.5),
            dot.heightAnchor.constraint(equalToConstant: 3.5),
            dot.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            horizontalConstraint
        ])
        runningDots[entryID] = dot
    }

    @objc private func runningAppsChanged(_ notification: Notification) {
        updateRunningIndicators()
    }

    @objc private func volumesChanged(_ notification: Notification) {
        InstalledApp.invalidateCache()
        scheduleAvailabilityCheck()
    }

    private func scheduleAvailabilityCheck() {
        availabilityWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshAvailability() }
        availabilityWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func refreshAvailability() {
        guard reorderDrag == nil, !externalDragActive, !menuIsTracking, !panelDragActive else {
            scheduleAvailabilityCheck()
            return
        }
        let missing = Set(store.entries.filter { !$0.isAvailable }.map(\.id))
        if missing != missingIDs {
            invalidateIconCache()
            rebuildIcons()
        }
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
            if let pinnedIdx = pinnedStackView.arrangedSubviews.firstIndex(of: button) {
                reorderDrag = ReorderDrag(button: button, isPinnedZone: true, restoreIndex: pinnedIdx)
            } else if let unpinnedIdx = appsStackView.arrangedSubviews.firstIndex(of: button) {
                reorderDrag = ReorderDrag(button: button, isPinnedZone: false, restoreIndex: unpinnedIdx)
            } else {
                return
            }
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
        if !pinnedContainer.isHidden,
           pinnedContainer.bounds.contains(pinnedContainer.convert(windowPoint, from: nil)) {
            let pPoint = pinnedContainer.convert(windowPoint, from: nil)
            if let hit = pinnedStackView.arrangedSubviews.lazy.compactMap({ $0 as? DockItemButton }).first(where: {
                !$0.isDividerItem && self.pinnedContainer.convert($0.bounds, from: $0).insetBy(dx: -10, dy: -6).contains(pPoint)
            }) {
                return hit
            }
        }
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
            if store.contains(id: webEntry.id) {
                hideDropSlotIndicator()
                return []
            }
            showDropSlotIndicator(atWindowPoint: sender.draggingLocation)
            return preferredOperation(sender)
        }

        let urls = draggedFileURLs(sender)
        guard !urls.isEmpty else { endExternalDrag(); return [] }
        if !externalDragActive {
            externalDragActive = true
            onInteractionChange?()
        }

        // 1. All .app bundles -> pin apps to Dock at hovered slot.
        let apps = appEntries(in: urls)
        if !apps.isEmpty, apps.count == urls.count {
            setDropTarget(nil)
            let hasNew = apps.contains { !store.contains(id: $0.id) }
            if hasNew {
                showDropSlotIndicator(atWindowPoint: sender.draggingLocation)
                return preferredOperation(sender)
            }
            hideDropSlotIndicator()
            return []
        }

        // 2. Hovered over a valid app icon (without holding Option) -> open files/folders with that app.
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        if !optionHeld,
           let target = itemButton(at: sender.draggingLocation),
           entry(for: target)?.applicationURL != nil {
            hideDropSlotIndicator()
            setDropTarget(target)
            return preferredOperation(sender)
        }

        // 3. All directories dropped outside an app icon (or with Option held) -> pin folders to Dock.
        let folders = folderEntries(in: urls)
        if !folders.isEmpty, folders.count == urls.count {
            setDropTarget(nil)
            let hasNew = folders.contains { !store.contains(id: $0.id) }
            if hasNew {
                showDropSlotIndicator(atWindowPoint: sender.draggingLocation)
                return preferredOperation(sender)
            }
            hideDropSlotIndicator()
            return []
        }

        hideDropSlotIndicator()
        setDropTarget(nil)
        return []
    }

    private func performExternalDrop(_ sender: NSDraggingInfo) -> Bool {
        defer { endExternalDrag() }
        var insertIndex = insertionSlot(forWindowPoint: sender.draggingLocation).index

        if let webEntry = draggedWebURL(sender) {
            let added = store.insert(webEntry, at: insertIndex)
            if added { rebuildIcons() }
            return added
        }

        let urls = draggedFileURLs(sender)
        let apps = appEntries(in: urls)
        if !apps.isEmpty, apps.count == urls.count {
            var added = false
            for app in apps where store.insert(app, at: insertIndex) {
                insertIndex += 1
                added = true
            }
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
            for folder in folders where store.insert(folder, at: insertIndex) {
                insertIndex += 1
                added = true
            }
            if added { rebuildIcons() }
            return added
        }

        return false
    }

    // MARK: Drop Slot Indicator & System Dock Drop Support

    private func insertionSlot(forWindowPoint windowPoint: NSPoint, isPinnedItem: Bool = false) -> (index: Int, barY: CGFloat) {
        if isPinnedItem {
            let rows = pinnedStackView.arrangedSubviews
            guard !rows.isEmpty else {
                let barY = visualEffectView.convert(NSPoint(x: 0, y: 2), from: pinnedContainer).y
                return (0, barY)
            }
            let pt = pinnedContainer.convert(windowPoint, from: nil)
            let localIdx = rows.firstIndex {
                pinnedContainer.convert($0.bounds, from: $0).midY > pt.y
            } ?? rows.count
            let localY: CGFloat
            if localIdx == 0 {
                let first = pinnedContainer.convert(rows[0].bounds, from: rows[0])
                localY = first.minY - max(2, settings.iconSpacing / 2)
            } else if localIdx == rows.count {
                let last = pinnedContainer.convert(rows[rows.count - 1].bounds, from: rows[rows.count - 1])
                localY = last.maxY + max(2, settings.iconSpacing / 2)
            } else {
                let prev = pinnedContainer.convert(rows[localIdx - 1].bounds, from: rows[localIdx - 1])
                let next = pinnedContainer.convert(rows[localIdx].bounds, from: rows[localIdx])
                localY = (prev.maxY + next.minY) / 2
            }
            let barY = visualEffectView.convert(NSPoint(x: 0, y: localY), from: pinnedContainer).y
            let clamped = min(max(14, barY), max(14, visualEffectView.bounds.height - 14))
            return (localIdx, clamped)
        }

        let pCount = store.pinnedCount
        let rows = appsStackView.arrangedSubviews
        guard !rows.isEmpty else {
            let fallbackY = pCount > 0
                ? max(18, scrollMaskContainer.frame.midY)
                : visualEffectView.bounds.midY
            return (pCount, fallbackY)
        }

        let docPoint = iconDocument.convert(windowPoint, from: nil)
        let localIdx = rows.firstIndex {
            iconDocument.convert($0.bounds, from: $0).midY > docPoint.y
        } ?? rows.count

        let docY: CGFloat
        if localIdx == 0 {
            let first = iconDocument.convert(rows[0].bounds, from: rows[0])
            docY = first.minY - max(3, settings.iconSpacing / 2)
        } else if localIdx == rows.count {
            let last = iconDocument.convert(rows[rows.count - 1].bounds, from: rows[rows.count - 1])
            docY = last.maxY + max(3, settings.iconSpacing / 2)
        } else {
            let prev = iconDocument.convert(rows[localIdx - 1].bounds, from: rows[localIdx - 1])
            let next = iconDocument.convert(rows[localIdx].bounds, from: rows[localIdx])
            docY = (prev.maxY + next.minY) / 2
        }
        let rawBarY = visualEffectView.convert(NSPoint(x: 0, y: docY), from: iconDocument).y
        let minBarY = scrollMaskContainer.frame.minY + 1
        let maxBarY = max(minBarY, scrollMaskContainer.frame.maxY - 1)
        return (pCount + localIdx, min(max(minBarY, rawBarY), maxBarY))
    }

    private func showDropSlotIndicator(atWindowPoint windowPoint: NSPoint, isPinnedItem: Bool = false) {
        let slot = insertionSlot(forWindowPoint: windowPoint, isPinnedItem: isPinnedItem)
        let barW = max(24, settings.buttonSize - 6)
        dropSlotIndicator.frame = NSRect(
            x: (settings.dockVisualWidth - barW) / 2,
            y: round(slot.barY - 1.5),
            width: barW,
            height: 3
        )
        dropSlotIndicator.isHidden = false
        visualEffectView.layer?.borderWidth = 1.2
        visualEffectView.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.92).cgColor
    }

    private func hideDropSlotIndicator() {
        dropSlotIndicator.isHidden = true
        visualEffectView.layer?.borderWidth = 0.5
        refreshAdaptiveColors()
    }

    func updateSystemDockDropPreview(atScreenPoint screenPoint: NSPoint) {
        guard let window else { return }
        if !systemDockHoverActive {
            systemDockHoverActive = true
            onInteractionChange?()
        }
        let winPoint = window.convertPoint(fromScreen: screenPoint)
        showDropSlotIndicator(atWindowPoint: winPoint)
    }

    func clearSystemDockDropPreview() {
        hideDropSlotIndicator()
        guard systemDockHoverActive else { return }
        systemDockHoverActive = false
        onInteractionChange?()
    }

    func acceptSystemDockDrop(_ entry: DockEntry, atScreenPoint screenPoint: NSPoint) {
        let winPoint = window?.convertPoint(fromScreen: screenPoint) ?? .zero
        let alreadyPinned = store.entries.first(where: { $0.id == entry.id })?.isPinned == true
        let targetIndex = insertionSlot(forWindowPoint: winPoint, isPinnedItem: alreadyPinned).index
        clearSystemDockDropPreview()
        store.insertOrMove(entry, at: targetIndex)
        rebuildIcons()
        if let placed = allItemButtons.first(where: { $0.identifier?.rawValue == entry.id }) {
            placed.pulseArrival()
        }
    }

    private func setDropTarget(_ button: DockItemButton?) {
        guard dropTargetButton !== button else { return }
        dropTargetButton?.setDropHighlight(false)
        button?.setDropHighlight(true)
        dropTargetButton = button
    }

    private func endExternalDrag() {
        hideDropSlotIndicator()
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
              (sender.draggingSource as? DockItemButton) === drag.button else {
            resetDropPreview()
            return []
        }

        let inActiveZone: Bool
        if drag.isPinnedZone {
            inActiveZone = pinnedContainer.bounds.insetBy(dx: -8, dy: -8).contains(
                pinnedContainer.convert(sender.draggingLocation, from: nil)
            )
        } else {
            inActiveZone = iconScroll.contentView.bounds.insetBy(dx: -8, dy: -6).contains(
                iconScroll.contentView.convert(sender.draggingLocation, from: nil)
            )
        }
        guard inActiveZone else {
            resetDropPreview()
            return []
        }

        dragLocation = sender.draggingLocation
        updateDropPreview(at: sender.draggingLocation)
        if !drag.isPinnedZone, dragScrollTimer == nil {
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
              let id = drag.button.identifier?.rawValue else { return false }
        let stack = drag.isPinnedZone ? pinnedStackView : appsStackView
        guard let localDest = stack.arrangedSubviews.firstIndex(of: drag.button) else { return false }
        let storeDestination = drag.isPinnedZone ? localDest : (store.pinnedCount + localDest)
        store.move(id, to: storeDestination)
        reorderDrag?.restoreIndex = localDest
        resetDropPreview()
        return true
    }

    private func updateDropPreview(at windowPoint: NSPoint) {
        guard let drag = reorderDrag else { return }
        let button = drag.button
        let stack = drag.isPinnedZone ? pinnedStackView : appsStackView
        let coordView: NSView = drag.isPinnedZone ? pinnedContainer : iconDocument
        let y = coordView.convert(windowPoint, from: nil).y
        let neighbors = stack.arrangedSubviews.filter { $0 !== button }
        let destination = neighbors.firstIndex {
            coordView.convert($0.bounds, from: $0).midY > y
        } ?? neighbors.count
        movePreview(button, in: stack, to: destination)
    }

    private func movePreview(_ button: DockItemButton, in stack: NSStackView, to destination: Int) {
        let rows = stack.arrangedSubviews
        guard let source = rows.firstIndex(of: button), source != destination else { return }
        let affected = rows[min(source, destination)...max(source, destination)]
        let previousPositions: [(CALayer, CGFloat)] = affected.flatMap { view -> [(CALayer, CGFloat)] in
            guard view !== button else { return [] }
            let layers = [view.layer, dot(for: view)?.layer].compactMap { $0 }
            return layers.map { ($0, $0.presentation()?.position.y ?? $0.position.y) }
        }

        stack.removeArrangedSubview(button)
        stack.insertArrangedSubview(button, at: destination)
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
            let stack = drag.isPinnedZone ? pinnedStackView : appsStackView
            movePreview(drag.button, in: stack, to: drag.restoreIndex)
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
        if let id = menu.identifier?.rawValue {
            if let entry = store.entries.first(where: { $0.id == id }) {
                populateEntryMenuItems(into: menu, for: entry)
            }
        } else {
            populateGlobalMenuItems(into: menu)
        }
        menuIsTracking = true
        onInteractionChange?()
    }

    private func populateGlobalMenuItems(into menu: NSMenu) {
        let addMore = menu.addItem(
            withTitle: tr("添加应用 / 文件夹 / 网址…", "Add App / Folder / URL…"),
            action: #selector(handleMoreClick),
            keyEquivalent: ""
        )
        addMore.target = self

        let addDiv = menu.addItem(
            withTitle: tr("添加分隔线", "Add Divider"),
            action: #selector(appendDividerFromMenu),
            keyEquivalent: ""
        )
        addDiv.target = self

        menu.addItem(.separator())

        let posTitle = tr("停靠位置", "Dock Position")
        let posItem = NSMenuItem(title: posTitle, action: nil, keyEquivalent: "")
        let posSubmenu = NSMenu(title: posTitle)
        for edge in [DockEdge.left, .right] {
            let item = posSubmenu.addItem(withTitle: edge.title, action: #selector(selectEdgeFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = edge.rawValue
            item.state = settings.edge == edge ? .on : .off
        }
        posSubmenu.addItem(.separator())
        for align in DockVerticalAlignment.allCases {
            let item = posSubmenu.addItem(withTitle: align.title, action: #selector(selectAlignmentFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = align.rawValue
            item.state = settings.verticalAlignment == align ? .on : .off
        }
        posItem.submenu = posSubmenu
        menu.addItem(posItem)

        let toggle = menu.addItem(withTitle: tr("自动隐藏", "Auto-Hide"), action: #selector(toggleAutoHideFromMenu), keyEquivalent: "")
        toggle.target = self
        toggle.state = settings.autoHide ? .on : .off

        if Bundle.main.bundleIdentifier != nil {
            let login = menu.addItem(withTitle: tr("登录时启动", "Launch at Login"), action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
            login.target = self
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }

        menu.addItem(.separator())

        let prefs = menu.addItem(withTitle: tr("设置…", "Settings…"), action: #selector(openPreferencesFromMenu), keyEquivalent: ",")
        prefs.target = self

        let quit = menu.addItem(withTitle: tr("退出 RightSideDock", "Quit RightSideDock"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
    }

    private func populateEntryMenuItems(into menu: NSMenu, for entry: DockEntry) {
        if entry.kind != .divider {
            let pinTitle = entry.isPinned
                ? tr("取消置顶", "Unpin from Top")
                : tr("置顶", "Pin to Top")
            let pinItem = menu.addItem(withTitle: pinTitle, action: #selector(togglePinEntryFromMenu(_:)), keyEquivalent: "")
            pinItem.target = self
            pinItem.representedObject = entry.id
            menu.addItem(.separator())
        }

        switch entry.kind {
        case .app:
            let appURL = entry.applicationURL
            let name = entry.displayName(resolvedURL: appURL)
            let runningApps = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == entry.bundleID }
            if let running = runningApps.first {
                if running.isHidden {
                    let show = menu.addItem(withTitle: tr("显示", "Show"), action: #selector(unhideRunningApp(_:)), keyEquivalent: "")
                    show.target = self
                    show.representedObject = entry.bundleID
                } else {
                    if !running.isActive {
                        let front = menu.addItem(withTitle: tr("置于前台", "Bring to Front"), action: #selector(activateRunningApp(_:)), keyEquivalent: "")
                        front.target = self
                        front.representedObject = entry.bundleID
                    }
                    let minCount = AppWindowHelper.minimizedAXWindows(for: running.processIdentifier).count
                    if minCount > 0 {
                        let title = minCount > 1
                            ? tr("恢复最小化的窗口（\(minCount)）", "Restore Minimized Windows (\(minCount))")
                            : tr("恢复最小化的窗口", "Restore Minimized Window")
                        let unmin = menu.addItem(withTitle: title, action: #selector(unminimizeAppWindows(_:)), keyEquivalent: "")
                        unmin.target = self
                        unmin.representedObject = running.processIdentifier
                    }
                    let hide = menu.addItem(withTitle: tr("隐藏", "Hide"), action: #selector(hideRunningApp(_:)), keyEquivalent: "")
                    hide.target = self
                    hide.representedObject = entry.bundleID
                }
                menu.addItem(.separator())
                if let appURL {
                    let reveal = menu.addItem(withTitle: tr("在 Finder 中显示", "Show in Finder"), action: #selector(revealPathInFinder(_:)), keyEquivalent: "")
                    reveal.target = self
                    reveal.representedObject = appURL
                }
                addInsertDividerAndRemoveItems(into: menu, for: entry)
                menu.addItem(.separator())

                let quitApp = menu.addItem(
                    withTitle: tr("退出“\(name)”", "Quit “\(name)”"),
                    action: #selector(quitRunningApp(_:)),
                    keyEquivalent: ""
                )
                quitApp.target = self
                quitApp.representedObject = entry.bundleID

                let forceQuit = menu.addItem(
                    withTitle: tr("强制退出“\(name)”…", "Force Quit “\(name)”…"),
                    action: #selector(forceQuitRunningApp(_:)),
                    keyEquivalent: ""
                )
                forceQuit.target = self
                forceQuit.representedObject = entry.bundleID
                forceQuit.isAlternate = true
                forceQuit.keyEquivalentModifierMask = [.option]
            } else {
                let openItem = menu.addItem(withTitle: tr("打开", "Open"), action: #selector(openEntryFromMenu(_:)), keyEquivalent: "")
                openItem.target = self
                openItem.representedObject = entry.id
                menu.addItem(.separator())
                if let appURL {
                    let reveal = menu.addItem(withTitle: tr("在 Finder 中显示", "Show in Finder"), action: #selector(revealPathInFinder(_:)), keyEquivalent: "")
                    reveal.target = self
                    reveal.representedObject = appURL
                }
                addInsertDividerAndRemoveItems(into: menu, for: entry)
            }

        case .folder:
            let browse = menu.addItem(withTitle: tr("浏览…", "Browse…"), action: #selector(openEntryFromMenu(_:)), keyEquivalent: "")
            browse.target = self
            browse.representedObject = entry.id

            let modeMenuTitle = tr("显示模式", "Display Mode")
            let modeItem = NSMenuItem(title: modeMenuTitle, action: nil, keyEquivalent: "")
            let modeSubmenu = NSMenu(title: modeMenuTitle)
            let currentMode = entry.effectiveFolderDisplayMode
            for mode in FolderDisplayMode.allCases {
                let item = modeSubmenu.addItem(
                    withTitle: mode.title,
                    action: #selector(selectFolderDisplayModeFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = ["id": entry.id, "mode": mode.rawValue]
                item.state = (mode == currentMode) ? .on : .off
            }
            modeItem.submenu = modeSubmenu
            menu.addItem(modeItem)

            if let folderURL = entry.folderURL {
                let openFinder = menu.addItem(withTitle: tr("在 Finder 中打开", "Open in Finder"), action: #selector(openURLItem(_:)), keyEquivalent: "")
                openFinder.target = self
                openFinder.representedObject = folderURL

                let reveal = menu.addItem(withTitle: tr("在 Finder 中显示", "Show in Finder"), action: #selector(revealPathInFinder(_:)), keyEquivalent: "")
                reveal.target = self
                reveal.representedObject = folderURL
            }
            menu.addItem(.separator())
            let rename = menu.addItem(withTitle: tr("自定义显示名称…", "Custom Title…"), action: #selector(renameEntryFromMenu(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = entry.id
            addInsertDividerAndRemoveItems(into: menu, for: entry)

        case .url:
            if let webURL = entry.targetWebURL {
                let openWeb = menu.addItem(withTitle: tr("在浏览器中打开", "Open in Browser"), action: #selector(openURLItem(_:)), keyEquivalent: "")
                openWeb.target = self
                openWeb.representedObject = webURL

                let copy = menu.addItem(withTitle: tr("复制链接", "Copy Link"), action: #selector(copyURLString(_:)), keyEquivalent: "")
                copy.target = self
                copy.representedObject = webURL.absoluteString
                menu.addItem(.separator())
            }
            let rename = menu.addItem(withTitle: tr("编辑名称…", "Edit Title…"), action: #selector(renameEntryFromMenu(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = entry.id
            addInsertDividerAndRemoveItems(into: menu, for: entry)

        case .divider:
            let remove = menu.addItem(withTitle: tr("移除分隔线", "Remove Divider"), action: #selector(removeEntryFromMenu(_:)), keyEquivalent: "")
            remove.target = self
            remove.representedObject = entry.id
        }
    }

    private func addInsertDividerAndRemoveItems(into menu: NSMenu, for entry: DockEntry) {
        let insertDiv = menu.addItem(withTitle: tr("在下方插入分隔线", "Insert Divider Below"), action: #selector(insertDividerBelow(_:)), keyEquivalent: "")
        insertDiv.target = self
        insertDiv.representedObject = entry.id

        let remove = menu.addItem(withTitle: tr("从副 Dock 移除", "Remove from Side Dock"), action: #selector(removeEntryFromMenu(_:)), keyEquivalent: "")
        remove.target = self
        remove.representedObject = entry.id
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsTracking = false
        onInteractionChange?()
    }

    @objc private func toggleAutoHideFromMenu() { toggleAutoHide?() }
    @objc private func openPreferencesFromMenu() { openPreferences?(AppFocus.frontmostOtherApp()) }

    @objc private func selectEdgeFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let edge = DockEdge(rawValue: raw) else { return }
        updatePositionFromMenu?(edge, nil)
    }

    @objc private func selectAlignmentFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let align = DockVerticalAlignment(rawValue: raw) else { return }
        updatePositionFromMenu?(nil, align)
    }

    @objc private func openEntryFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let button = allItemButtons.first(where: { $0.identifier?.rawValue == id }) else {
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.activateItem(button)
        }
    }

    @objc private func selectFolderDisplayModeFromMenu(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? [String: String],
              let id = payload["id"],
              let rawMode = payload["mode"],
              let mode = FolderDisplayMode(rawValue: rawMode) else {
            return
        }
        store.updateFolderDisplayMode(for: id, mode: mode)
        if activeFolderPopoverID == id,
           let browser = popover.contentViewController as? FolderPopoverController {
            browser.applyDisplayMode(mode)
        }
    }

    @objc private func appendDividerFromMenu() {
        store.append(.divider())
        rebuildIcons()
    }

    @objc private func togglePinEntryFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let nowPinned = store.togglePinned(id)
        rebuildIcons()
        if nowPinned,
           let placed = allItemButtons.first(where: { $0.identifier?.rawValue == id }) {
            placed.pulseArrival()
        }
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

    @objc private func unminimizeAppWindows(_ sender: NSMenuItem) {
        guard let pid = sender.representedObject as? pid_t else { return }
        AppWindowHelper.unminimizeAllWindows(for: pid)
        NSRunningApplication(processIdentifier: pid)?.activate()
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
        alert.messageText = tr("确定要强制退出“\(name)”吗？", "Force quit “\(name)”? ")
        alert.informativeText = tr("未保存的更改将会丢失。", "Any unsaved changes will be lost.")
        alert.addButton(withTitle: tr("强制退出", "Force Quit"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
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
        alert.messageText = tr("编辑显示名称", "Edit Display Name")
        alert.informativeText = tr("留空则自动使用默认名称。", "Leave blank to use the default name.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = entry.title ?? entry.displayName
        alert.accessoryView = field
        alert.addButton(withTitle: tr("保存", "Save"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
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
            let running = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == entry.bundleID }
            if let running {
                let hasVisibleWin = AppWindowHelper.hasOnScreenWindow(pid: running.processIdentifier)
                // Only click-to-hide when the app is frontmost AND actually has a visible window on screen.
                // If its windows were minimized (⌘M), restore a minimized window instead of hiding it!
                if settings.clickActiveToHide,
                   running.isActive,
                   !running.isHidden,
                   hasVisibleWin {
                    running.hide()
                    onItemActivated?()
                    return
                }
                if !hasVisibleWin {
                    _ = AppWindowHelper.unminimizeOneWindow(for: running.processIdentifier)
                }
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
            let entryID = entry.id
            let browser = FolderPopoverController(
                folderURL: folderURL,
                displayMode: entry.effectiveFolderDisplayMode,
                onModeChanged: { [weak self] newMode in
                    self?.store.updateFolderDisplayMode(for: entryID, mode: newMode)
                },
                onDismiss: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.onItemActivated?()
                }
            )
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
        let kindWord = entry.kind == .folder ? tr("文件夹", "folder") : tr("应用", "application")
        alert.messageText = tr("找不到“\(entry.displayName)”", "Cannot find “\(entry.displayName)”")
        alert.informativeText = tr(
            "该\(kindWord)可能已被卸载、删除或移动。要从副 Dock 中移除它吗？",
            "This \(kindWord) may have been uninstalled, deleted, or moved. Remove it from RightSideDock?"
        )
        alert.addButton(withTitle: tr("移除", "Remove"))
        alert.addButton(withTitle: tr("保留", "Keep"))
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
        let previous = AppFocus.frontmostOtherApp()
        AppFocus.activateForAuxiliaryUI()
        return previous
    }

    private func restoreFocus(to app: NSRunningApplication?) {
        AppFocus.restore(to: app)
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
            // Hand the previously focused app over to Settings. Otherwise popoverDidClose
            // (fired after the close animation) would re-activate that app and push the
            // freshly opened Settings window behind it.
            let previous = appActiveBeforePopover
            appActiveBeforePopover = nil
            popover.performClose(nil)
            openPreferences?(previous)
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
        panel.title = tr("选择要固定到副 Dock 的文件夹", "Choose Folders to Pin to Side Dock")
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
        alert.messageText = tr("添加网址到副 Dock", "Add Web URL to Side Dock")
        alert.informativeText = tr(
            "输入网址（如 https://github.com）及可选显示名称：",
            "Enter a URL (e.g. https://github.com) and an optional display title:"
        )

        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 6
        container.frame = NSRect(x: 0, y: 0, width: 290, height: 58)

        let urlField = NSTextField(frame: NSRect(x: 0, y: 0, width: 290, height: 24))
        urlField.placeholderString = "https://example.com"
        let titleField = NSTextField(frame: NSRect(x: 0, y: 0, width: 290, height: 24))
        titleField.placeholderString = tr("显示名称（可选）", "Display title (optional)")
        NSLayoutConstraint.activate([
            urlField.widthAnchor.constraint(equalToConstant: 290),
            titleField.widthAnchor.constraint(equalToConstant: 290)
        ])
        container.addArrangedSubview(urlField)
        container.addArrangedSubview(titleField)

        alert.accessoryView = container
        alert.addButton(withTitle: tr("添加", "Add"))
        alert.addButton(withTitle: tr("取消", "Cancel"))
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
