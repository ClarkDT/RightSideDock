import Cocoa
import UniformTypeIdentifiers

final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    private var settings: DockSettings
    private let onSettingsChanged: (DockSettings) -> Void
    private let onExportBackup: (NSWindow) -> Void
    private let onImportBackup: (NSWindow) -> Void
    private let onOpenAccessibilityGuide: () -> Void
    var onVisibilityChanged: ((Bool) -> Void)?

    private let tabSegment = NSSegmentedControl(
        labels: ["外观与位置", "交互与热键"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let pageContainer = NSView()
    private var pageViews: [NSView] = []
    private var pageHeightConstraint: NSLayoutConstraint?

    // Page 0: Appearance & Position
    private let iconSizeSlider = NSSlider(value: 38, minValue: 28, maxValue: 56, target: nil, action: nil)
    private let iconSizeLabel = NSTextField(labelWithString: "")

    private let spacingSlider = NSSlider(value: 11, minValue: 4, maxValue: 18, target: nil, action: nil)
    private let spacingLabel = NSTextField(labelWithString: "")

    private let marginSlider = NSSlider(value: 16, minValue: 4, maxValue: 40, target: nil, action: nil)
    private let marginLabel = NSTextField(labelWithString: "")

    private let hoverSlider = NSSlider(value: 1.22, minValue: 1.00, maxValue: 1.45, target: nil, action: nil)
    private let hoverLabel = NSTextField(labelWithString: "")

    private let edgeSegment = NSSegmentedControl(labels: ["屏幕右侧", "屏幕左侧"], trackingMode: .selectOne, target: nil, action: nil)
    private let alignSegment = NSSegmentedControl(labels: ["偏上", "垂直居中", "偏下"], trackingMode: .selectOne, target: nil, action: nil)
    private let screenPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var screenChoices: [DockScreenMode] = []

    // Page 1: Auto-Hide, Interaction & Hotkey
    private let autoHideCheck = NSButton(checkboxWithTitle: "开启自动隐藏（鼠标移近屏幕边缘时展开）", target: nil, action: nil)
    private let delaySlider = NSSlider(value: 0.35, minValue: 0.05, maxValue: 2.00, target: nil, action: nil)
    private let delayLabel = NSTextField(labelWithString: "")

    private let durationSlider = NSSlider(value: 0.18, minValue: 0.05, maxValue: 0.60, target: nil, action: nil)
    private let durationLabel = NSTextField(labelWithString: "")

    private let triggerSlider = NSSlider(value: 6, minValue: 2, maxValue: 24, target: nil, action: nil)
    private let triggerLabel = NSTextField(labelWithString: "")

    private let clickToHideCheck = NSButton(checkboxWithTitle: "再次点击当前前台应用图标时将其隐藏（类似 ⌘H）", target: nil, action: nil)
    private let dockDragStatusLabel = NSTextField(labelWithString: "")
    private let dockDragAuthButton = NSButton(title: "授权“辅助功能”…", target: nil, action: nil)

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
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 440),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "RightSideDock 设置"
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.delegate = self
        buildUI(in: win)
        syncControls()
        selectTab(0, animated: false)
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

    // MARK: UI Construction

    private func buildUI(in win: NSWindow) {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .centerX
        root.spacing = 14
        root.edgeInsets = NSEdgeInsets(top: 16, left: 22, bottom: 18, right: 22)
        root.translatesAutoresizingMaskIntoConstraints = false

        tabSegment.selectedSegment = 0
        tabSegment.target = self
        tabSegment.action = #selector(tabChanged)
        tabSegment.controlSize = .regular
        root.addArrangedSubview(tabSegment)

        pageContainer.translatesAutoresizingMaskIntoConstraints = false
        let p0 = buildAppearancePage()
        let p1 = buildInteractionPage()
        pageViews = [p0, p1]
        for page in pageViews {
            page.translatesAutoresizingMaskIntoConstraints = false
            pageContainer.addSubview(page)
            NSLayoutConstraint.activate([
                page.topAnchor.constraint(equalTo: pageContainer.topAnchor),
                page.leadingAnchor.constraint(equalTo: pageContainer.leadingAnchor),
                page.trailingAnchor.constraint(equalTo: pageContainer.trailingAnchor)
            ])
        }
        let hConstraint = pageContainer.heightAnchor.constraint(equalToConstant: 320)
        hConstraint.isActive = true
        pageHeightConstraint = hConstraint
        root.addArrangedSubview(pageContainer)

        root.addArrangedSubview(dividerLine())

        let exportBtn = NSButton(title: "导出配置…", target: self, action: #selector(exportClicked))
        exportBtn.bezelStyle = .rounded
        let importBtn = NSButton(title: "导入配置…", target: self, action: #selector(importClicked))
        importBtn.bezelStyle = .rounded
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let resetBtn = NSButton(title: "恢复副 Dock 默认参数", target: self, action: #selector(resetDefaultsClicked))
        resetBtn.bezelStyle = .rounded

        let footer = NSStackView(views: [exportBtn, importBtn, spacer, resetBtn])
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
            pageContainer.widthAnchor.constraint(equalToConstant: 456),
            footer.widthAnchor.constraint(equalToConstant: 456)
        ])
    }

    private func buildAppearancePage() -> NSView {
        let stack = makePageStack()
        stack.addArrangedSubview(sectionHeader("外观与尺寸"))
        stack.addArrangedSubview(sliderRow("图标大小", slider: iconSizeSlider, valueLabel: iconSizeLabel, action: #selector(sliderEdited)))
        stack.addArrangedSubview(sliderRow("图标间距", slider: spacingSlider, valueLabel: spacingLabel, action: #selector(sliderEdited)))
        stack.addArrangedSubview(sliderRow("屏幕边距", slider: marginSlider, valueLabel: marginLabel, action: #selector(sliderEdited)))
        stack.addArrangedSubview(sliderRow("悬停放大", slider: hoverSlider, valueLabel: hoverLabel, action: #selector(sliderEdited)))

        stack.addArrangedSubview(dividerLine())

        stack.addArrangedSubview(sectionHeader("位置与显示器"))
        edgeSegment.target = self
        edgeSegment.action = #selector(positionEdited)
        alignSegment.target = self
        alignSegment.action = #selector(positionEdited)
        screenPopup.target = self
        screenPopup.action = #selector(screenEdited)
        rebuildScreenPopup()

        stack.addArrangedSubview(labeledControlRow("停靠侧边", control: edgeSegment))
        stack.addArrangedSubview(labeledControlRow("垂直对齐", control: alignSegment))
        stack.addArrangedSubview(labeledControlRow("目标显示器", control: screenPopup))

        let dragHint = NSTextField(labelWithString: "提示：也可以直接按住副 Dock 空白处或顶部横条，拖到屏幕另一侧或上/中/下位置。")
        dragHint.font = .systemFont(ofSize: 11)
        dragHint.textColor = .tertiaryLabelColor
        stack.addArrangedSubview(dragHint)
        return stack
    }

    private func buildInteractionPage() -> NSView {
        let stack = makePageStack()
        stack.addArrangedSubview(sectionHeader("自动隐藏与交互"))
        autoHideCheck.target = self
        autoHideCheck.action = #selector(checkboxEdited)
        clickToHideCheck.target = self
        clickToHideCheck.action = #selector(checkboxEdited)

        stack.addArrangedSubview(autoHideCheck)
        stack.addArrangedSubview(sliderRow("收起延迟", slider: delaySlider, valueLabel: delayLabel, action: #selector(sliderEdited)))
        stack.addArrangedSubview(sliderRow("动画时长", slider: durationSlider, valueLabel: durationLabel, action: #selector(sliderEdited)))
        stack.addArrangedSubview(sliderRow("边缘感应宽度", slider: triggerSlider, valueLabel: triggerLabel, action: #selector(sliderEdited)))
        stack.addArrangedSubview(clickToHideCheck)

        dockDragStatusLabel.font = .systemFont(ofSize: 12)
        dockDragAuthButton.bezelStyle = .rounded
        dockDragAuthButton.controlSize = .small
        dockDragAuthButton.target = self
        dockDragAuthButton.action = #selector(authorizeAccessibilityClicked)
        let dockDragStack = NSStackView(views: [dockDragStatusLabel, dockDragAuthButton])
        dockDragStack.spacing = 8
        dockDragStack.alignment = .centerY
        stack.addArrangedSubview(labeledControlRow("从主 Dock 拖入", control: dockDragStack))

        stack.addArrangedSubview(dividerLine())

        stack.addArrangedSubview(sectionHeader("全局快捷键"))
        recorderButton.onChange = { [weak self] newBinding in
            guard let self else { return }
            self.settings.hotkey = newBinding
            self.publishChange()
        }
        let defaultHKBtn = NSButton(title: "默认 ⌃⌥D", target: self, action: #selector(resetDefaultHotkey))
        defaultHKBtn.bezelStyle = .rounded
        let clearHKBtn = NSButton(title: "清除", target: self, action: #selector(clearHotkey))
        clearHKBtn.bezelStyle = .rounded
        let hkStack = NSStackView(views: [recorderButton, defaultHKBtn, clearHKBtn])
        hkStack.spacing = 6
        stack.addArrangedSubview(labeledControlRow("展开/收起热键", control: hkStack))
        return stack
    }

    private func makePageStack() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        return stack
    }

    @objc private func tabChanged() {
        recorderButton.stopRecording()
        selectTab(tabSegment.selectedSegment, animated: true)
    }

    private func selectTab(_ index: Int, animated: Bool) {
        guard pageViews.indices.contains(index), let win = window else { return }
        tabSegment.selectedSegment = index
        for (i, view) in pageViews.enumerated() {
            view.isHidden = (i != index)
        }
        let targetPage = pageViews[index]
        targetPage.layoutSubtreeIfNeeded()
        let pageHeight = targetPage.fittingSize.height
        pageHeightConstraint?.constant = pageHeight

        win.contentView?.layoutSubtreeIfNeeded()
        let newContentSize = win.contentView?.fittingSize ?? NSSize(width: 500, height: 420)
        let newFrameSize = win.frameRect(forContentRect: NSRect(origin: .zero, size: newContentSize)).size
        var frame = win.frame
        // Anchor top edge so the tab bar stays right under the user's cursor.
        frame.origin.y += frame.height - newFrameSize.height
        frame.size = newFrameSize
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                win.animator().setFrame(frame, display: true)
            }
        } else {
            win.setFrame(frame, display: true)
        }
    }

    private func sectionHeader(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .labelColor
        return label
    }

    private func dividerLine() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 456).isActive = true
        return box
    }

    private func labeledControlRow(_ title: String, control: NSView) -> NSView {
        let name = NSTextField(labelWithString: title)
        name.alignment = .right
        name.textColor = .secondaryLabelColor
        name.translatesAutoresizingMaskIntoConstraints = false
        name.widthAnchor.constraint(equalToConstant: 96).isActive = true

        let row = NSStackView(views: [name, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    private func sliderRow(_ title: String, slider: NSSlider, valueLabel: NSTextField, action: Selector) -> NSView {
        slider.target = self
        slider.action = action
        slider.isContinuous = true
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 248).isActive = true

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.widthAnchor.constraint(equalToConstant: 72).isActive = true

        let inner = NSStackView(views: [slider, valueLabel])
        inner.spacing = 10
        inner.alignment = .centerY
        return labeledControlRow(title, control: inner)
    }

    private func rebuildScreenPopup() {
        screenPopup.removeAllItems()
        screenChoices = [.primary, .mouse]
        screenPopup.addItem(withTitle: "主显示器（菜单栏所在屏幕）")
        screenPopup.addItem(withTitle: "跟随鼠标所在显示器")

        for screen in NSScreen.screens {
            if let id = screen.displayID {
                let name = screen.localizedName
                screenChoices.append(.specific(displayID: id, name: name))
                screenPopup.addItem(withTitle: "固定于：\(name)")
            }
        }
        if case let .specific(savedID, savedName) = settings.screenMode,
           !screenChoices.contains(where: {
               if case let .specific(id, _) = $0 { return id == savedID }
               return false
           }) {
            screenChoices.append(.specific(displayID: savedID, name: savedName))
            screenPopup.addItem(withTitle: "固定于：\(savedName)（未连接）")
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

        autoHideCheck.state = settings.autoHide ? .on : .off
        delaySlider.doubleValue = settings.collapseDelay
        durationSlider.doubleValue = settings.animationDuration
        triggerSlider.doubleValue = Double(settings.edgeTriggerWidth)
        delaySlider.isEnabled = settings.autoHide
        triggerSlider.isEnabled = settings.autoHide

        clickToHideCheck.state = settings.clickActiveToHide ? .on : .off
        recorderButton.binding = settings.hotkey

        updateReadoutLabels()
        updateAccessibilityStatusUI()
    }

    func refreshAccessibilityStatus() {
        updateAccessibilityStatusUI()
    }

    private func updateAccessibilityStatusUI() {
        if SystemDockDragMonitor.isAccessibilityTrusted {
            dockDragStatusLabel.stringValue = "✓ 已就绪（可直接从系统主 Dock 拖过来）"
            dockDragStatusLabel.textColor = .secondaryLabelColor
            dockDragAuthButton.isHidden = true
        } else {
            dockDragStatusLabel.stringValue = "需开启辅助功能权限"
            dockDragStatusLabel.textColor = .tertiaryLabelColor
            dockDragAuthButton.isHidden = false
        }
    }

    @objc private func authorizeAccessibilityClicked() {
        onOpenAccessibilityGuide()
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

    /// - Parameter syncUI: pass `false` for continuous slider edits so we don't write values
    ///   back into the slider the user is currently dragging (causes jitter and extra work).
    private func publishChange(syncUI: Bool = true) {
        settings.clamp()
        if syncUI {
            syncControls()
        } else {
            updateReadoutLabels()
            delaySlider.isEnabled = settings.autoHide
            triggerSlider.isEnabled = settings.autoHide
        }
        onSettingsChanged(settings)
    }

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

    @objc private func checkboxEdited() {
        settings.autoHide = autoHideCheck.state == .on
        settings.clickActiveToHide = clickToHideCheck.state == .on
        publishChange()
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
