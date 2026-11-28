import Cocoa
import ApplicationServices

/// Draggable card holding the `RightSideDock.app` bundle icon.
/// Users can drag this icon directly into `系统设置 → 隐私与安全性 → 辅助功能`
/// just like dragging from Finder, without hunting for `~/Applications`.
final class DraggableAppBadgeView: NSView, NSDraggingSource {
    private var trackingArea: NSTrackingArea?
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "RightSideDock.app")
    private let hintLabel = NSTextField(labelWithString: "")

    private var isHovered = false { didSet { updateAppearance() } }
    private var isPressed = false { didSet { updateAppearance() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.borderWidth = 1.5
        refreshStrings()

        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let appURL = AccessibilityGuideWindowController.resolveAppBundleURL() {
            let img = NSWorkspace.shared.icon(forFile: appURL.path)
            img.size = NSSize(width: 56, height: 56)
            iconView.image = img
        } else {
            iconView.image = NSApp.applicationIconImage
        }

        nameLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center

        hintLabel.font = .systemFont(ofSize: 11, weight: .medium)
        hintLabel.textColor = .controlAccentColor
        hintLabel.alignment = .center

        let stack = NSStackView(views: [iconView, nameLabel, hintLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 154),
            heightAnchor.constraint(equalToConstant: 122),
            iconView.widthAnchor.constraint(equalToConstant: 56),
            iconView.heightAnchor.constraint(equalToConstant: 56),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        updateAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshStrings() {
        hintLabel.stringValue = tr("按住拖入系统设置 ⇢", "Drag into Settings ⇢")
        toolTip = tr(
            "按住此图标，直接拖到“系统设置 → 辅助功能”列表中松手",
            "Drag this icon directly into the System Settings → Accessibility list"
        )
    }

    private func updateAppearance() {
        let bgAlpha: CGFloat = isPressed ? 0.16 : (isHovered ? 0.11 : 0.06)
        let borderAlpha: CGFloat = isHovered || isPressed ? 0.65 : 0.28
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(bgAlpha).cgColor
        layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(borderAlpha).cgColor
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

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : .copy
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, let appURL = AccessibilityGuideWindowController.resolveAppBundleURL() else {
            NSSound.beep()
            return
        }
        isPressed = true
        let start = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                isPressed = false
                return
            }
            let pt = next.locationInWindow
            guard hypot(pt.x - start.x, pt.y - start.y) >= 3 else { continue }
            isPressed = false

            let baseIcon = NSWorkspace.shared.icon(forFile: appURL.path)
            let dragIcon = (baseIcon.copy() as? NSImage) ?? baseIcon
            dragIcon.size = NSSize(width: 56, height: 56)

            let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
            let local = convert(pt, from: nil)
            item.setDraggingFrame(
                NSRect(x: local.x - 28, y: local.y - 28, width: 56, height: 56),
                contents: dragIcon
            )
            let session = beginDraggingSession(with: [item], event: next, source: self)
            session.animatesToStartingPositionsOnCancelOrFail = true
            return
        }
        isPressed = false
    }
}

/// Floating onboarding window that stays visible beside System Settings so the user can
/// drag `RightSideDock.app` straight into the Accessibility table, then auto-closes once granted.
final class AccessibilityGuideWindowController: NSWindowController, NSWindowDelegate {
    var onAuthorized: (() -> Void)?
    var onVisibilityChanged: ((Bool) -> Void)?
    var isWindowShown: Bool { window?.isVisible == true }

    private let statusDot = NSView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let dragCard = DraggableAppBadgeView(frame: .zero)
    private var pollTimer: Timer?
    private var autoCloseScheduled = false

    init() {
        let win = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 430, height: 300),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        win.title = tr("开启“从主 Dock 拖入”权限", "Enable Main Dock Drag-In Permission")
        win.level = .floating
        win.hidesOnDeactivate = false
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.delegate = self
        buildUI(in: win)
    }

    func rebuildForLanguageChange() {
        guard let win = window else { return }
        win.title = tr("开启“从主 Dock 拖入”权限", "Enable Main Dock Drag-In Permission")
        dragCard.refreshStrings()
        buildUI(in: win)
        refreshStatus()
    }

    required init?(coder: NSCoder) { fatalError() }

    static func resolveAppBundleURL() -> URL? {
        let mainURL = Bundle.main.bundleURL
        if mainURL.pathExtension.lowercased() == "app" {
            return mainURL
        }
        let fm = FileManager.default
        let candidates = [
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/RightSideDock.app"),
            URL(fileURLWithPath: "/Applications/RightSideDock.app"),
            URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("RightSideDock.app")
        ]
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }

    static func openSystemSettingsAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        } else {
            _ = SystemDockDragMonitor.requestAccessibilityPermission()
        }
    }

    func present(autoOpenSettings: Bool = true) {
        guard let win = window else { return }
        autoCloseScheduled = false
        refreshStatus()

        if !win.isVisible, let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let size = win.frame.size
            // Place toward the left so System Settings opens beside it rather than underneath.
            let x = round(visible.minX + max(48, visible.width * 0.08))
            let y = round(visible.midY - size.height / 2)
            win.setFrameOrigin(NSPoint(x: x, y: y))
        }

        AppFocus.activateSelf()
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
        onVisibilityChanged?(true)
        startPolling()

        if autoOpenSettings && !SystemDockDragMonitor.isAccessibilityTrusted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                Self.openSystemSettingsAccessibility()
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        stopPolling()
        onVisibilityChanged?(false)
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func refreshStatus() {
        let trusted = SystemDockDragMonitor.isAccessibilityTrusted
        if trusted {
            statusDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            statusLabel.stringValue = tr(
                "已授权成功！现在可直接从系统主 Dock 拖图标到副 Dock。",
                "Permission granted! You can now drag icons directly from the macOS Dock."
            )
            statusLabel.textColor = .systemGreen
            onAuthorized?()
            if !autoCloseScheduled {
                autoCloseScheduled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                    self?.window?.close()
                }
            }
        } else {
            statusDot.layer?.backgroundColor = NSColor.systemOrange.cgColor
            statusLabel.stringValue = tr(
                "等待授权中… 拖入开启后本窗口会自动完成",
                "Waiting for permission… This window closes automatically once enabled"
            )
            statusLabel.textColor = .secondaryLabelColor
        }
    }

    private func buildUI(in win: NSWindow) {
        dragCard.removeFromSuperview()
        statusDot.removeFromSuperview()
        statusLabel.removeFromSuperview()

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 14
        root.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 18, right: 22)
        root.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: tr(
            "将下方图标拖入“辅助功能”列表即可开启",
            "Drag the app icon below into the Accessibility list"
        ))
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        root.addArrangedSubview(title)

        let subtitle = NSTextField(wrappingLabelWithString: tr(
            "macOS 系统程序坞使用私有拖拽通道。将下方应用图标直接拖进右侧打开的「系统设置 → 辅助功能」列表中并打开开关，即可直接从主 Dock 拖图标到副 Dock。",
            "macOS Dock uses a private drag channel. Drag the icon below into “System Settings → Accessibility” and toggle it ON to drag apps from the main Dock into RightSideDock."
        ))
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.textColor = .secondaryLabelColor
        subtitle.preferredMaxLayoutWidth = 386
        root.addArrangedSubview(subtitle)

        // Visual drag stage: [Draggable App Card]  ──▶  [Mock System Settings Row]
        let arrowLabel = NSTextField(labelWithString: "───▶")
        arrowLabel.font = .monospacedSystemFont(ofSize: 15, weight: .bold)
        arrowLabel.textColor = .tertiaryLabelColor

        let targetCard = makeTargetIllustrationView()
        let stage = NSStackView(views: [dragCard, arrowLabel, targetCard])
        stage.orientation = .horizontal
        stage.alignment = .centerY
        stage.spacing = 14
        root.addArrangedSubview(stage)

        // Rebuild tip
        let tip = NSTextField(wrappingLabelWithString: tr(
            "提示：若重新编译安装后开关已打开但仍提示未授权，在系统设置列表中选中旧项点「-」移除，再把上方图标重新拖入即可。",
            "Tip: After rebuilding from source, if the toggle is ON but still shows unauthorized, remove the old entry with “-” and drag the icon above in again."
        ))
        tip.font = .systemFont(ofSize: 11)
        tip.textColor = .tertiaryLabelColor
        tip.preferredMaxLayoutWidth = 386
        root.addArrangedSubview(tip)

        // Live status indicator
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8)
        ])
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        let statusRow = NSStackView(views: [statusDot, statusLabel])
        statusRow.spacing = 7
        statusRow.alignment = .centerY
        root.addArrangedSubview(statusRow)

        // Footer buttons
        let openSettingsBtn = NSButton(
            title: tr("打开“辅助功能”系统设置", "Open Accessibility Settings"),
            target: self,
            action: #selector(openSettingsClicked)
        )
        openSettingsBtn.bezelStyle = .rounded
        openSettingsBtn.keyEquivalent = "\r"

        let revealBtn = NSButton(
            title: tr("在 Finder 中显示", "Show in Finder"),
            target: self,
            action: #selector(revealAppClicked)
        )
        revealBtn.bezelStyle = .rounded

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let closeBtn = NSButton(
            title: tr("关闭", "Close"),
            target: self,
            action: #selector(closeClicked)
        )
        closeBtn.bezelStyle = .rounded

        let footer = NSStackView(views: [openSettingsBtn, revealBtn, spacer, closeBtn])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        root.addArrangedSubview(footer)

        let content = NSView()
        content.addSubview(root)
        win.contentView = content

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            footer.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -44)
        ])
        content.layoutSubtreeIfNeeded()
        win.setContentSize(root.fittingSize)
    }

    private func makeTargetIllustrationView() -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 14
        card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.04).cgColor
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor.separatorColor.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let header = NSTextField(labelWithString: tr("系统设置 · 辅助功能", "System Settings · Accessibility"))
        header.font = .systemFont(ofSize: 11, weight: .semibold)
        header.textColor = .secondaryLabelColor

        let rowBox = NSView()
        rowBox.wantsLayer = true
        rowBox.layer?.cornerRadius = 8
        rowBox.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        rowBox.translatesAutoresizingMaskIntoConstraints = false

        let miniName = NSTextField(labelWithString: "RightSideDock")
        miniName.font = .systemFont(ofSize: 11, weight: .medium)
        let togglePill = NSTextField(labelWithString: "● ON")
        togglePill.font = .systemFont(ofSize: 10, weight: .bold)
        togglePill.textColor = .systemGreen

        let rowInner = NSStackView(views: [miniName, NSView(), togglePill])
        rowInner.orientation = .horizontal
        rowInner.alignment = .centerY
        rowInner.translatesAutoresizingMaskIntoConstraints = false
        rowBox.addSubview(rowInner)

        let dropHint = NSTextField(labelWithString: tr("拖入列表并打开开关", "Drop here & toggle ON"))
        dropHint.font = .systemFont(ofSize: 11)
        dropHint.textColor = .tertiaryLabelColor

        let stack = NSStackView(views: [header, rowBox, dropHint])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            card.widthAnchor.constraint(equalToConstant: 176),
            card.heightAnchor.constraint(equalToConstant: 122),
            rowBox.widthAnchor.constraint(equalToConstant: 148),
            rowBox.heightAnchor.constraint(equalToConstant: 30),
            rowInner.leadingAnchor.constraint(equalTo: rowBox.leadingAnchor, constant: 10),
            rowInner.trailingAnchor.constraint(equalTo: rowBox.trailingAnchor, constant: -10),
            rowInner.centerYAnchor.constraint(equalTo: rowBox.centerYAnchor),
            stack.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: card.centerYAnchor)
        ])
        return card
    }

    @objc private func openSettingsClicked() {
        Self.openSystemSettingsAccessibility()
    }

    @objc private func revealAppClicked() {
        guard let url = Self.resolveAppBundleURL() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func closeClicked() {
        window?.close()
    }
}
