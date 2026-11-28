import Cocoa
import UniformTypeIdentifiers

/// Sidebar navigation row with SF Symbol + label and native pill selection state.
private final class SidebarNavItemView: NSControl {
    private var trackingArea: NSTrackingArea?
    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")

    var isSelected = false { didSet { refreshAppearance() } }
    private var isHovered = false { didSet { refreshAppearance() } }

    init(title: String, symbol: String, target: AnyObject?, action: Selector) {
        super.init(frame: .zero)
        self.target = target
        self.action = action
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 7

        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            iconView.image = img.withSymbolConfiguration(.init(pointSize: 13.5, weight: .medium))
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleField.stringValue = title
        titleField.font = .systemFont(ofSize: 13, weight: .regular)
        titleField.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconView)
        addSubview(titleField)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 32),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            titleField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        refreshAppearance()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        sendAction(action, to: target)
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

    private func refreshAppearance() {
        titleField.font = .systemFont(ofSize: 13, weight: isSelected ? .medium : .regular)
        titleField.textColor = isSelected ? .labelColor : .secondaryLabelColor
        iconView.contentTintColor = isSelected ? .controlAccentColor : .secondaryLabelColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isSelected {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.09).cgColor
            } else if isHovered {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.045).cgColor
            } else {
                layer?.backgroundColor = NSColor.clear.cgColor
            }
        }
    }
}

/// Compact per-parameter "恢复默认" icon button (`arrow.counterclockwise`).
/// Lights up with accent tint when a row's value differs from default, and dims subtly at default.
private final class InlineResetButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var isHovered = false { didSet { refreshVisuals() } }
    var isModified = false {
        didSet {
            isEnabled = isModified
            refreshVisuals()
        }
    }

    init(defaultHint: String, target: AnyObject?, action: Selector, tag: Int) {
        super.init(frame: .zero)
        self.target = target
        self.action = action
        self.tag = tag
        wantsLayer = true
        isBordered = false
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 5
        toolTip = "恢复默认（\(defaultHint)）"

        if let sym = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: "恢复默认") {
            image = sym.withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        } else {
            title = "↺"
        }

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 22),
            heightAnchor.constraint(equalToConstant: 22)
        ])
        isEnabled = false
        refreshVisuals()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshVisuals()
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

    private func refreshVisuals() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isModified {
                contentTintColor = isHovered ? .controlAccentColor : .secondaryLabelColor
                alphaValue = isHovered ? 1.0 : 0.88
                layer?.backgroundColor = isHovered
                    ? NSColor.labelColor.withAlphaComponent(0.08).cgColor
                    : NSColor.clear.cgColor
            } else {
                contentTintColor = .tertiaryLabelColor
                alphaValue = 0.22
                layer?.backgroundColor = NSColor.clear.cgColor
            }
        }
    }
}

/// Elevated modern grouped card (`controlBackgroundColor` — crisp white in Light Mode,
/// subtle dark charcoal in Dark Mode, matching macOS Sequoia System Settings).
private final class ModernSettingsCard: NSView {
    private let stack = NSStackView()

    init(rows: [NSView]) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 10
        layer?.borderWidth = 0.5

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        for (index, row) in rows.enumerated() {
            if index > 0 {
                let sep = makeHairline()
                stack.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            row.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.65).cgColor
        }
    }

    private func makeHairline() -> NSView {
        let wrap = NSView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(line)
        NSLayoutConstraint.activate([
            wrap.heightAnchor.constraint(equalToConstant: 1),
            line.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 16),
            line.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -16),
            line.centerYAnchor.constraint(equalTo: wrap.centerYAnchor)
        ])
        return wrap
    }
}

final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    private enum Section: Int, CaseIterable {
        case appearance = 0
        case position
        case interaction
        case backup

        var sidebarTitle: String {
            switch self {
            case .appearance: return "外观与尺寸"
            case .position: return "位置与屏幕"
            case .interaction: return "交互与热键"
            case .backup: return "备份与关于"
            }
        }

        var headerSubtitle: String {
            switch self {
            case .appearance: return "调节图标大小、间距、边距以及鼠标悬停放大比例"
            case .position: return "选择副 Dock 停靠方向与目标显示器，也可直接拖拽栏体换边"
            case .interaction: return "配置边缘自动隐藏、点击隐藏、主 Dock 拖入权限与全局快捷键"
            case .backup: return "导出或恢复完整配置文件，或重置外观与交互参数"
            }
        }

        var symbolName: String {
            switch self {
            case .appearance: return "paintbrush"
            case .position: return "sidebar.right"
            case .interaction: return "bolt.horizontal"
            case .backup: return "archivebox"
            }
        }
    }

    private enum ResetField: Int, CaseIterable {
        case iconSize = 1
        case iconSpacing
        case edgeMargin
        case hoverScale
        case edge
        case verticalAlignment
        case screenMode
        case autoHide
        case collapseDelay
        case animationDuration
        case edgeTriggerWidth
        case clickActiveToHide
    }

    private var settings: DockSettings
    private let onSettingsChanged: (DockSettings) -> Void
    private let onExportBackup: (NSWindow) -> Void
    private let onImportBackup: (NSWindow) -> Void
    private let onOpenAccessibilityGuide: () -> Void
    var onVisibilityChanged: ((Bool) -> Void)?

    private var currentSection: Section = .appearance
    private var navItems: [Section: SidebarNavItemView] = [:]
    private var sectionPanes: [Section: NSView] = [:]
    private var inlineResetButtons: [ResetField: InlineResetButton] = [:]
    private let headerTitleField = NSTextField(labelWithString: "")
    private let headerSubtitleField = NSTextField(labelWithString: "")
    private let sectionResetButton = NSButton(title: "恢复默认", target: nil, action: nil)
    private let defaultHKBtn = NSButton(title: "恢复默认", target: nil, action: nil)

    // Appearance controls
    private let iconSizeSlider = NSSlider(value: 38, minValue: 28, maxValue: 56, target: nil, action: nil)
    private let iconSizeLabel = NSTextField(labelWithString: "")

    private let spacingSlider = NSSlider(value: 11, minValue: 4, maxValue: 18, target: nil, action: nil)
    private let spacingLabel = NSTextField(labelWithString: "")

    private let marginSlider = NSSlider(value: 16, minValue: 4, maxValue: 40, target: nil, action: nil)
    private let marginLabel = NSTextField(labelWithString: "")

    private let hoverSlider = NSSlider(value: 1.22, minValue: 1.00, maxValue: 1.45, target: nil, action: nil)
    private let hoverLabel = NSTextField(labelWithString: "")

    // Position controls
    private let edgeSegment = NSSegmentedControl(labels: ["右侧", "左侧"], trackingMode: .selectOne, target: nil, action: nil)
    private let alignSegment = NSSegmentedControl(labels: ["偏上", "居中", "偏下"], trackingMode: .selectOne, target: nil, action: nil)
    private let screenPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var screenChoices: [DockScreenMode] = []

    // Interaction controls
    private let autoHideSwitch = NSSwitch()
    private let delaySlider = NSSlider(value: 0.35, minValue: 0.05, maxValue: 2.00, target: nil, action: nil)
    private let delayLabel = NSTextField(labelWithString: "")

    private let durationSlider = NSSlider(value: 0.18, minValue: 0.05, maxValue: 0.60, target: nil, action: nil)
    private let durationLabel = NSTextField(labelWithString: "")

    private let triggerSlider = NSSlider(value: 6, minValue: 2, maxValue: 24, target: nil, action: nil)
    private let triggerLabel = NSTextField(labelWithString: "")

    private let clickToHideSwitch = NSSwitch()
    private let dockDragStatusLabel = NSTextField(labelWithString: "")
    private let dockDragAuthButton = NSButton(title: "开启…", target: nil, action: nil)
    private let recorderButton = ShortcutRecorderButton(frame: .zero)

    var isWindowShown: Bool { window?.isVisible == true }
    private var appToRestoreOnClose: NSRunningApplication?

    init(
        settings: DockSettings,
        onSettingsChanged: @escaping (DockSettings) -> Void,
        onExportBackup: @escaping (NSWindow) -> Void,
        onImportBackup: @escaping (NSWindow) -> Void,
        onOpenAccessibilityGuide: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.onSettingsChanged = onSettingsChanged
        self.onExportBackup = onExportBackup
        self.onImportBackup = onImportBackup
        self.onOpenAccessibilityGuide = onOpenAccessibilityGuide

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 650, height: 460),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "RightSideDock 设置"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        // Critical in an `.accessory` (LSUIElement) app: prevent AppKit from hiding Settings
        // when the user clicks the desktop or another app, and include it in Mission Control!
        win.hidesOnDeactivate = false
        win.collectionBehavior = [.moveToActiveSpace, .managed, .participatesInCycle]
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.delegate = self

        buildSplitLayout(in: win)
        syncControls()
        selectSection(.appearance)
        win.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh(with updated: DockSettings) {
        settings = updated
        syncControls()
    }

    func present(restoringFocusTo previous: NSRunningApplication? = nil) {
        if window?.isVisible != true {
            appToRestoreOnClose = previous
            rebuildScreenPopup()
            syncControls()
        }
        AppFocus.activateSelf()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        onVisibilityChanged?(true)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        updateAccessibilityStatusUI()
    }

    func windowWillClose(_ notification: Notification) {
        recorderButton.stopRecording()
        onVisibilityChanged?(false)
        let previous = appToRestoreOnClose
        appToRestoreOnClose = nil
        DispatchQueue.main.async { AppFocus.restore(to: previous) }
    }

    // MARK: Modern Split-Sidebar Layout

    private func buildSplitLayout(in win: NSWindow) {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 650, height: 460))

        // Left frosted sidebar
        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .active
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sidebar)

        // Brand row under window traffic lights
        let brandIcon = NSImageView()
        brandIcon.image = NSApp.applicationIconImage
        brandIcon.imageScaling = .scaleProportionallyUpOrDown
        brandIcon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            brandIcon.widthAnchor.constraint(equalToConstant: 20),
            brandIcon.heightAnchor.constraint(equalToConstant: 20)
        ])
        let brandLabel = NSTextField(labelWithString: "RightSideDock")
        brandLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        brandLabel.textColor = .labelColor
        let brandRow = NSStackView(views: [brandIcon, brandLabel])
        brandRow.orientation = .horizontal
        brandRow.alignment = .centerY
        brandRow.spacing = 7
        brandRow.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(brandRow)

        let navStack = NSStackView()
        navStack.orientation = .vertical
        navStack.alignment = .leading
        navStack.spacing = 4
        navStack.translatesAutoresizingMaskIntoConstraints = false
        for section in Section.allCases {
            let item = SidebarNavItemView(
                title: section.sidebarTitle,
                symbol: section.symbolName,
                target: self,
                action: #selector(navItemClicked(_:))
            )
            item.tag = section.rawValue
            navStack.addArrangedSubview(item)
            item.widthAnchor.constraint(equalTo: navStack.widthAnchor).isActive = true
            navItems[section] = item
        }
        sidebar.addSubview(navStack)

        // Vertical hairline divider
        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(divider)

        // Right content pane
        let detailPane = NSView()
        detailPane.wantsLayer = true
        detailPane.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(detailPane)

        headerTitleField.font = .systemFont(ofSize: 17, weight: .semibold)
        headerTitleField.textColor = .labelColor
        headerTitleField.translatesAutoresizingMaskIntoConstraints = false

        headerSubtitleField.font = .systemFont(ofSize: 12, weight: .regular)
        headerSubtitleField.textColor = .secondaryLabelColor
        headerSubtitleField.translatesAutoresizingMaskIntoConstraints = false

        sectionResetButton.bezelStyle = .rounded
        sectionResetButton.controlSize = .small
        sectionResetButton.toolTip = "将当前页面的所有可调节参数恢复为默认值"
        sectionResetButton.target = self
        sectionResetButton.action = #selector(resetCurrentSectionClicked)
        sectionResetButton.translatesAutoresizingMaskIntoConstraints = false

        let bodyHost = NSView()
        bodyHost.translatesAutoresizingMaskIntoConstraints = false
        detailPane.addSubview(headerTitleField)
        detailPane.addSubview(sectionResetButton)
        detailPane.addSubview(headerSubtitleField)
        detailPane.addSubview(bodyHost)

        let builders: [(Section, NSView)] = [
            (.appearance, buildAppearanceSection()),
            (.position, buildPositionSection()),
            (.interaction, buildInteractionSection()),
            (.backup, buildBackupSection())
        ]
        for (section, pane) in builders {
            pane.translatesAutoresizingMaskIntoConstraints = false
            bodyHost.addSubview(pane)
            sectionPanes[section] = pane
            NSLayoutConstraint.activate([
                pane.topAnchor.constraint(equalTo: bodyHost.topAnchor),
                pane.leadingAnchor.constraint(equalTo: bodyHost.leadingAnchor),
                pane.trailingAnchor.constraint(equalTo: bodyHost.trailingAnchor)
            ])
        }

        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 172),

            brandRow.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 48),
            brandRow.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 18),

            navStack.topAnchor.constraint(equalTo: brandRow.bottomAnchor, constant: 16),
            navStack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 12),
            navStack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12),

            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),

            detailPane.topAnchor.constraint(equalTo: root.topAnchor),
            detailPane.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            detailPane.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            detailPane.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            headerTitleField.topAnchor.constraint(equalTo: detailPane.topAnchor, constant: 28),
            headerTitleField.leadingAnchor.constraint(equalTo: detailPane.leadingAnchor, constant: 28),

            sectionResetButton.trailingAnchor.constraint(equalTo: detailPane.trailingAnchor, constant: -28),
            sectionResetButton.centerYAnchor.constraint(equalTo: headerTitleField.centerYAnchor),

            headerSubtitleField.topAnchor.constraint(equalTo: headerTitleField.bottomAnchor, constant: 4),
            headerSubtitleField.leadingAnchor.constraint(equalTo: headerTitleField.leadingAnchor),
            headerSubtitleField.trailingAnchor.constraint(equalTo: detailPane.trailingAnchor, constant: -28),

            bodyHost.topAnchor.constraint(equalTo: headerSubtitleField.bottomAnchor, constant: 18),
            bodyHost.leadingAnchor.constraint(equalTo: detailPane.leadingAnchor, constant: 28),
            bodyHost.trailingAnchor.constraint(equalTo: detailPane.trailingAnchor, constant: -28),
            bodyHost.bottomAnchor.constraint(equalTo: detailPane.bottomAnchor, constant: -24)
        ])

        win.contentView = root
    }

    // MARK: Section Panes

    private func buildAppearanceSection() -> NSView {
        let stack = makeBodyStack()
        let card = ModernSettingsCard(rows: [
            sliderRow("图标大小", subtitle: "副 Dock 内单个应用图标尺寸（28–56 pt）", slider: iconSizeSlider, readout: iconSizeLabel, reset: (.iconSize, "38 pt")),
            sliderRow("图标间距", subtitle: "相邻两个图标之间的留白距离", slider: spacingSlider, readout: spacingLabel, reset: (.iconSpacing, "11 pt")),
            sliderRow("屏幕边距", subtitle: "副 Dock 面板距离屏幕物理边缘的间隙", slider: marginSlider, readout: marginLabel, reset: (.edgeMargin, "16 pt")),
            sliderRow("悬停放大", subtitle: "鼠标移到图标上时的弹性放大比例", slider: hoverSlider, readout: hoverLabel, reset: (.hoverScale, "1.22×"))
        ])
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func buildPositionSection() -> NSView {
        let stack = makeBodyStack()
        edgeSegment.target = self
        edgeSegment.action = #selector(positionEdited)
        alignSegment.target = self
        alignSegment.action = #selector(positionEdited)
        screenPopup.target = self
        screenPopup.action = #selector(screenEdited)
        screenPopup.controlSize = .regular
        screenPopup.translatesAutoresizingMaskIntoConstraints = false
        screenPopup.widthAnchor.constraint(lessThanOrEqualToConstant: 190).isActive = true
        rebuildScreenPopup()

        let card = ModernSettingsCard(rows: [
            controlRow("停靠侧边", subtitle: "直接按住副 Dock 顶部横条或空白处拖动也可换边", control: edgeSegment, reset: (.edge, "右侧")),
            controlRow("垂直对齐", subtitle: "拖动松手时会根据整个栏体的中点自动吸附", control: alignSegment, reset: (.verticalAlignment, "居中")),
            controlRow("目标显示器", subtitle: "多屏环境下固定在某块屏幕或跟随光标切换", control: screenPopup, reset: (.screenMode, "主显示器"))
        ])
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func buildInteractionSection() -> NSView {
        let stack = makeBodyStack()

        autoHideSwitch.controlSize = .small
        autoHideSwitch.target = self
        autoHideSwitch.action = #selector(switchEdited)

        clickToHideSwitch.controlSize = .small
        clickToHideSwitch.target = self
        clickToHideSwitch.action = #selector(switchEdited)

        dockDragStatusLabel.font = .systemFont(ofSize: 12)
        dockDragAuthButton.bezelStyle = .rounded
        dockDragAuthButton.controlSize = .small
        dockDragAuthButton.target = self
        dockDragAuthButton.action = #selector(authorizeAccessibilityClicked)
        let dockDragControl = NSStackView(views: [dockDragStatusLabel, dockDragAuthButton])
        dockDragControl.spacing = 6
        dockDragControl.alignment = .centerY

        recorderButton.controlSize = .small
        recorderButton.onChange = { [weak self] newBinding in
            guard let self else { return }
            self.settings.hotkey = newBinding
            self.publishChange()
        }
        defaultHKBtn.target = self
        defaultHKBtn.action = #selector(resetDefaultHotkey)
        defaultHKBtn.bezelStyle = .rounded
        defaultHKBtn.controlSize = .small
        defaultHKBtn.toolTip = "恢复默认快捷键（⌃⌥D）"
        let clearHKBtn = NSButton(title: "清除", target: self, action: #selector(clearHotkey))
        clearHKBtn.bezelStyle = .rounded
        clearHKBtn.controlSize = .small
        let hkStack = NSStackView(views: [recorderButton, defaultHKBtn, clearHKBtn])
        hkStack.spacing = 5
        hkStack.alignment = .centerY

        let card1 = ModernSettingsCard(rows: [
            controlRow("边缘自动隐藏", subtitle: "移近屏幕边缘自动展开，静止零轮询", control: autoHideSwitch, reset: (.autoHide, "关")),
            sliderRow("收起延迟", subtitle: nil, slider: delaySlider, readout: delayLabel, reset: (.collapseDelay, "0.35 秒")),
            sliderRow("动画时长", subtitle: nil, slider: durationSlider, readout: durationLabel, reset: (.animationDuration, "0.18 秒")),
            sliderRow("感应区宽度", subtitle: nil, slider: triggerSlider, readout: triggerLabel, reset: (.edgeTriggerWidth, "6 pt"))
        ])
        stack.addArrangedSubview(card1)
        card1.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let card2 = ModernSettingsCard(rows: [
            controlRow("再次点击隐藏前台应用", subtitle: "类似 ⌘H 快捷收起当前最前窗口", control: clickToHideSwitch, reset: (.clickActiveToHide, "开")),
            controlRow("从系统主 Dock 拖入", subtitle: "辅助功能授权状态", control: dockDragControl),
            controlRow("展开 / 收起快捷键", subtitle: nil, control: hkStack)
        ])
        stack.addArrangedSubview(card2)
        card2.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func buildBackupSection() -> NSView {
        let stack = makeBodyStack()

        let exportBtn = NSButton(title: "导出 JSON…", target: self, action: #selector(exportClicked))
        exportBtn.bezelStyle = .rounded
        exportBtn.controlSize = .small

        let importBtn = NSButton(title: "导入 JSON…", target: self, action: #selector(importClicked))
        importBtn.bezelStyle = .rounded
        importBtn.controlSize = .small

        let resetBtn = NSButton(title: "恢复默认参数", target: self, action: #selector(resetDefaultsClicked))
        resetBtn.bezelStyle = .rounded
        resetBtn.controlSize = .small

        let card = ModernSettingsCard(rows: [
            controlRow("导出配置文件", subtitle: "备份当前所有固定条目与视觉/交互设置", control: exportBtn),
            controlRow("导入配置文件", subtitle: "从备份 JSON 一键还原你的副 Dock 布局", control: importBtn),
            controlRow("重置外观与交互参数", subtitle: "恢复默认尺寸与动画，不会清空已固定应用", control: resetBtn)
        ])
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? appDefaultVersion
        let about = NSTextField(labelWithString: "RightSideDock v\(version) · 原生 AppKit 构建")
        about.font = .systemFont(ofSize: 11)
        about.textColor = .tertiaryLabelColor
        stack.addArrangedSubview(about)
        return stack
    }

    private func makeBodyStack() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        return stack
    }

    private func makeResetButton(for spec: (field: ResetField, defaultHint: String)) -> InlineResetButton {
        let btn = InlineResetButton(
            defaultHint: spec.defaultHint,
            target: self,
            action: #selector(inlineResetClicked(_:)),
            tag: spec.field.rawValue
        )
        inlineResetButtons[spec.field] = btn
        return btn
    }

    private func controlRow(
        _ title: String,
        subtitle: String?,
        control: NSView,
        reset: (field: ResetField, defaultHint: String)? = nil
    ) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let titleField = NSTextField(labelWithString: title)
        titleField.font = .systemFont(ofSize: 13, weight: .regular)
        titleField.textColor = .labelColor

        let textStack = NSStackView(views: [titleField])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        if let subtitle, !subtitle.isEmpty {
            let sub = NSTextField(labelWithString: subtitle)
            sub.font = .systemFont(ofSize: 11)
            sub.textColor = .tertiaryLabelColor
            sub.lineBreakMode = .byTruncatingTail
            textStack.addArrangedSubview(sub)
        }

        let trailingView: NSView
        if let reset {
            let resetBtn = makeResetButton(for: reset)
            let wrap = NSStackView(views: [control, resetBtn])
            wrap.orientation = .horizontal
            wrap.alignment = .centerY
            wrap.spacing = 6
            trailingView = wrap
        } else {
            trailingView = control
        }

        trailingView.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(textStack)
        row.addSubview(trailingView)

        let vPad: CGFloat = subtitle == nil ? 9 : 10
        NSLayoutConstraint.activate([
            textStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            textStack.topAnchor.constraint(equalTo: row.topAnchor, constant: vPad),
            textStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -vPad),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingView.leadingAnchor, constant: -12),

            trailingView.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            trailingView.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])
        return row
    }

    private func sliderRow(
        _ title: String,
        subtitle: String?,
        slider: NSSlider,
        readout: NSTextField,
        reset: (field: ResetField, defaultHint: String)
    ) -> NSView {
        slider.controlSize = .small
        slider.target = self
        slider.action = #selector(sliderEdited)
        slider.isContinuous = true
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 134).isActive = true

        readout.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        readout.textColor = .secondaryLabelColor
        readout.alignment = .right
        readout.translatesAutoresizingMaskIntoConstraints = false
        readout.widthAnchor.constraint(equalToConstant: 50).isActive = true

        let inner = NSStackView(views: [slider, readout])
        inner.orientation = .horizontal
        inner.alignment = .centerY
        inner.spacing = 6
        return controlRow(title, subtitle: subtitle, control: inner, reset: reset)
    }

    @objc private func navItemClicked(_ sender: SidebarNavItemView) {
        guard let section = Section(rawValue: sender.tag) else { return }
        recorderButton.stopRecording()
        selectSection(section)
    }

    private func selectSection(_ section: Section) {
        currentSection = section
        headerTitleField.stringValue = section.sidebarTitle
        headerSubtitleField.stringValue = section.headerSubtitle
        for (s, item) in navItems {
            item.isSelected = (s == section)
        }
        for (s, pane) in sectionPanes {
            pane.isHidden = (s != section)
        }
        updateResetButtonsState()
    }

    // MARK: State Synchronization

    private func rebuildScreenPopup() {
        screenPopup.removeAllItems()
        screenChoices = [.primary, .mouse]
        screenPopup.addItem(withTitle: "主显示器")
        screenPopup.addItem(withTitle: "跟随鼠标屏幕")

        for screen in NSScreen.screens {
            if let id = screen.displayID {
                let name = screen.localizedName
                screenChoices.append(.specific(displayID: id, name: name))
                screenPopup.addItem(withTitle: name)
            }
        }
        if case let .specific(savedID, savedName) = settings.screenMode,
           !screenChoices.contains(where: {
               if case let .specific(id, _) = $0 { return id == savedID }
               return false
           }) {
            screenChoices.append(.specific(displayID: savedID, name: savedName))
            screenPopup.addItem(withTitle: "\(savedName)（未连接）")
        }
    }

    private func syncControls() {
        iconSizeSlider.doubleValue = Double(settings.iconSize)
        spacingSlider.doubleValue = Double(settings.iconSpacing)
        marginSlider.doubleValue = Double(settings.edgeMargin)
        hoverSlider.doubleValue = Double(settings.hoverScale)

        edgeSegment.selectedSegment = settings.edge == .right ? 0 : 1
        switch settings.verticalAlignment {
        case .top: alignSegment.selectedSegment = 0
        case .center: alignSegment.selectedSegment = 1
        case .bottom: alignSegment.selectedSegment = 2
        }

        if let idx = screenChoices.firstIndex(where: { mode in
            switch (mode, settings.screenMode) {
            case (.primary, .primary), (.mouse, .mouse): return true
            case let (.specific(a, _), .specific(b, _)): return a == b
            default: return false
            }
        }) {
            screenPopup.selectItem(at: idx)
        } else {
            screenPopup.selectItem(at: 0)
        }

        autoHideSwitch.state = settings.autoHide ? .on : .off
        delaySlider.doubleValue = settings.collapseDelay
        durationSlider.doubleValue = settings.animationDuration
        triggerSlider.doubleValue = Double(settings.edgeTriggerWidth)
        delaySlider.isEnabled = settings.autoHide
        triggerSlider.isEnabled = settings.autoHide

        clickToHideSwitch.state = settings.clickActiveToHide ? .on : .off
        recorderButton.binding = settings.hotkey

        updateReadoutLabels()
        updateResetButtonsState()
        updateAccessibilityStatusUI()
    }

    func refreshAccessibilityStatus() {
        updateAccessibilityStatusUI()
    }

    private func updateAccessibilityStatusUI() {
        if SystemDockDragMonitor.isAccessibilityTrusted {
            dockDragStatusLabel.stringValue = "✓ 已授权"
            dockDragStatusLabel.textColor = .systemGreen
            dockDragAuthButton.isHidden = true
        } else {
            dockDragStatusLabel.stringValue = "未授权"
            dockDragStatusLabel.textColor = .tertiaryLabelColor
            dockDragAuthButton.isHidden = false
        }
    }

    private func updateReadoutLabels() {
        iconSizeLabel.stringValue = "\(Int(round(settings.iconSize))) pt"
        spacingLabel.stringValue = "\(Int(round(settings.iconSpacing))) pt"
        marginLabel.stringValue = "\(Int(round(settings.edgeMargin))) pt"
        hoverLabel.stringValue = String(format: "%.2f×", settings.hoverScale)
        delayLabel.stringValue = String(format: "%.2f 秒", settings.collapseDelay)
        durationLabel.stringValue = String(format: "%.2f 秒", settings.animationDuration)
        triggerLabel.stringValue = "\(Int(round(settings.edgeTriggerWidth))) pt"
    }

    private func publishChange(syncUI: Bool = true) {
        settings.clamp()
        if syncUI {
            syncControls()
        } else {
            updateReadoutLabels()
            updateResetButtonsState()
            delaySlider.isEnabled = settings.autoHide
            triggerSlider.isEnabled = settings.autoHide
        }
        onSettingsChanged(settings)
    }

    /// Pure helper checking whether any adjustable parameter in `sectionRawValue` differs from `DockSettings()`.
    static func isSectionModified(_ sectionRawValue: Int, settings: DockSettings) -> Bool {
        let def = DockSettings()
        switch Section(rawValue: sectionRawValue) {
        case .appearance:
            return settings.iconSize != def.iconSize
                || settings.iconSpacing != def.iconSpacing
                || settings.edgeMargin != def.edgeMargin
                || abs(settings.hoverScale - def.hoverScale) > 0.001
        case .position:
            return settings.edge != def.edge
                || settings.verticalAlignment != def.verticalAlignment
                || settings.screenMode != def.screenMode
        case .interaction:
            return settings.autoHide != def.autoHide
                || abs(settings.collapseDelay - def.collapseDelay) > 0.001
                || abs(settings.animationDuration - def.animationDuration) > 0.001
                || settings.edgeTriggerWidth != def.edgeTriggerWidth
                || settings.clickActiveToHide != def.clickActiveToHide
                || settings.hotkey != def.hotkey
        case .backup, .none:
            return false
        }
    }

    private func isFieldModified(_ field: ResetField) -> Bool {
        let def = DockSettings()
        switch field {
        case .iconSize: return settings.iconSize != def.iconSize
        case .iconSpacing: return settings.iconSpacing != def.iconSpacing
        case .edgeMargin: return settings.edgeMargin != def.edgeMargin
        case .hoverScale: return abs(settings.hoverScale - def.hoverScale) > 0.001
        case .edge: return settings.edge != def.edge
        case .verticalAlignment: return settings.verticalAlignment != def.verticalAlignment
        case .screenMode: return settings.screenMode != def.screenMode
        case .autoHide: return settings.autoHide != def.autoHide
        case .collapseDelay: return abs(settings.collapseDelay - def.collapseDelay) > 0.001
        case .animationDuration: return abs(settings.animationDuration - def.animationDuration) > 0.001
        case .edgeTriggerWidth: return settings.edgeTriggerWidth != def.edgeTriggerWidth
        case .clickActiveToHide: return settings.clickActiveToHide != def.clickActiveToHide
        }
    }

    private func updateResetButtonsState() {
        for (field, button) in inlineResetButtons {
            button.isModified = isFieldModified(field)
        }
        defaultHKBtn.isEnabled = (settings.hotkey != .defaultToggle)
        sectionResetButton.isHidden = (currentSection == .backup)
        sectionResetButton.isEnabled = Self.isSectionModified(currentSection.rawValue, settings: settings)
    }

    @objc private func inlineResetClicked(_ sender: NSButton) {
        guard let field = ResetField(rawValue: sender.tag) else { return }
        let def = DockSettings()
        switch field {
        case .iconSize: settings.iconSize = def.iconSize
        case .iconSpacing: settings.iconSpacing = def.iconSpacing
        case .edgeMargin: settings.edgeMargin = def.edgeMargin
        case .hoverScale: settings.hoverScale = def.hoverScale
        case .edge: settings.edge = def.edge
        case .verticalAlignment: settings.verticalAlignment = def.verticalAlignment
        case .screenMode: settings.screenMode = def.screenMode
        case .autoHide: settings.autoHide = def.autoHide
        case .collapseDelay: settings.collapseDelay = def.collapseDelay
        case .animationDuration: settings.animationDuration = def.animationDuration
        case .edgeTriggerWidth: settings.edgeTriggerWidth = def.edgeTriggerWidth
        case .clickActiveToHide: settings.clickActiveToHide = def.clickActiveToHide
        }
        publishChange()
    }

    @objc private func resetCurrentSectionClicked() {
        let def = DockSettings()
        switch currentSection {
        case .appearance:
            settings.iconSize = def.iconSize
            settings.iconSpacing = def.iconSpacing
            settings.edgeMargin = def.edgeMargin
            settings.hoverScale = def.hoverScale
        case .position:
            settings.edge = def.edge
            settings.verticalAlignment = def.verticalAlignment
            settings.screenMode = def.screenMode
        case .interaction:
            settings.autoHide = def.autoHide
            settings.collapseDelay = def.collapseDelay
            settings.animationDuration = def.animationDuration
            settings.edgeTriggerWidth = def.edgeTriggerWidth
            settings.clickActiveToHide = def.clickActiveToHide
            settings.hotkey = def.hotkey
        case .backup:
            return
        }
        publishChange()
    }

    // MARK: Actions

    @objc private func sliderEdited() {
        let previous = settings
        settings.iconSize = CGFloat(round(iconSizeSlider.doubleValue))
        settings.iconSpacing = CGFloat(round(spacingSlider.doubleValue))
        settings.edgeMargin = CGFloat(round(marginSlider.doubleValue))
        settings.hoverScale = CGFloat((hoverSlider.doubleValue * 100).rounded() / 100)
        settings.collapseDelay = (delaySlider.doubleValue * 100).rounded() / 100
        settings.animationDuration = (durationSlider.doubleValue * 100).rounded() / 100
        settings.edgeTriggerWidth = CGFloat(round(triggerSlider.doubleValue))
        settings.clamp()
        guard settings != previous else { return }
        publishChange(syncUI: false)
    }

    @objc private func positionEdited() {
        settings.edge = edgeSegment.selectedSegment == 1 ? .left : .right
        switch alignSegment.selectedSegment {
        case 0: settings.verticalAlignment = .top
        case 2: settings.verticalAlignment = .bottom
        default: settings.verticalAlignment = .center
        }
        publishChange()
    }

    @objc private func screenEdited() {
        let idx = screenPopup.indexOfSelectedItem
        guard screenChoices.indices.contains(idx) else { return }
        settings.screenMode = screenChoices[idx]
        publishChange()
    }

    @objc private func switchEdited() {
        settings.autoHide = autoHideSwitch.state == .on
        settings.clickActiveToHide = clickToHideSwitch.state == .on
        publishChange()
    }

    @objc private func authorizeAccessibilityClicked() {
        onOpenAccessibilityGuide()
    }

    @objc private func resetDefaultHotkey() {
        settings.hotkey = .defaultToggle
        publishChange()
    }

    @objc private func clearHotkey() {
        settings.hotkey = nil
        publishChange()
    }

    @objc private func exportClicked() {
        guard let window else { return }
        onExportBackup(window)
    }

    @objc private func importClicked() {
        guard let window else { return }
        onImportBackup(window)
    }

    @objc private func resetDefaultsClicked() {
        var fresh = DockSettings()
        fresh.autoHide = settings.autoHide
        settings = fresh
        publishChange()
    }
}
