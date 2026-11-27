import Cocoa
import UniformTypeIdentifiers

final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    private var settings: DockSettings
    private let onSettingsChanged: (DockSettings) -> Void
    private let onExportBackup: (NSWindow) -> Void
    private let onImportBackup: (NSWindow) -> Void
    var onVisibilityChanged: ((Bool) -> Void)?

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

    private let autoHideCheck = NSButton(checkboxWithTitle: "开启自动隐藏（鼠标移近屏幕边缘时展开）", target: nil, action: nil)
    private let delaySlider = NSSlider(value: 0.35, minValue: 0.05, maxValue: 2.00, target: nil, action: nil)
    private let delayLabel = NSTextField(labelWithString: "")

    private let durationSlider = NSSlider(value: 0.18, minValue: 0.05, maxValue: 0.60, target: nil, action: nil)
    private let durationLabel = NSTextField(labelWithString: "")

    private let triggerSlider = NSSlider(value: 6, minValue: 2, maxValue: 24, target: nil, action: nil)
    private let triggerLabel = NSTextField(labelWithString: "")

    private let clickToHideCheck = NSButton(checkboxWithTitle: "再次点击当前前台应用图标时将其隐藏（类似 ⌘H）", target: nil, action: nil)

    private let recorderButton = ShortcutRecorderButton(frame: .zero)

    var isWindowShown: Bool { window?.isVisible == true }

    init(
        settings: DockSettings,
        onSettingsChanged: @escaping (DockSettings) -> Void,
        onExportBackup: @escaping (NSWindow) -> Void,
        onImportBackup: @escaping (NSWindow) -> Void
    ) {
        self.settings = settings
        self.onSettingsChanged = onSettingsChanged
        self.onExportBackup = onExportBackup
        self.onImportBackup = onImportBackup

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 496, height: 560),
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
        win.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh(with updated: DockSettings) {
        settings = updated
        syncControls()
    }

    func present() {
        rebuildScreenPopup()
        syncControls()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        onVisibilityChanged?(true)
    }

    func windowWillClose(_ notification: Notification) {
        recorderButton.stopRecording()
        onVisibilityChanged?(false)
    }

    private func buildUI(in win: NSWindow) {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 14
        root.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 18, right: 22)
        root.translatesAutoresizingMaskIntoConstraints = false

        // Section 1: 外观与尺寸
        root.addArrangedSubview(sectionHeader("外观与尺寸"))
        root.addArrangedSubview(sliderRow("图标大小", slider: iconSizeSlider, valueLabel: iconSizeLabel, action: #selector(sliderEdited)))
        root.addArrangedSubview(sliderRow("图标间距", slider: spacingSlider, valueLabel: spacingLabel, action: #selector(sliderEdited)))
        root.addArrangedSubview(sliderRow("屏幕边距", slider: marginSlider, valueLabel: marginLabel, action: #selector(sliderEdited)))
        root.addArrangedSubview(sliderRow("悬停放大", slider: hoverSlider, valueLabel: hoverLabel, action: #selector(sliderEdited)))

        root.addArrangedSubview(dividerLine())

        // Section 2: 位置与显示器
        root.addArrangedSubview(sectionHeader("位置与显示器"))
        edgeSegment.target = self
        edgeSegment.action = #selector(positionEdited)
        alignSegment.target = self
        alignSegment.action = #selector(positionEdited)
        screenPopup.target = self
        screenPopup.action = #selector(screenEdited)
        rebuildScreenPopup()

        root.addArrangedSubview(labeledControlRow("停靠侧边", control: edgeSegment))
        root.addArrangedSubview(labeledControlRow("垂直对齐", control: alignSegment))
        root.addArrangedSubview(labeledControlRow("目标显示器", control: screenPopup))

        root.addArrangedSubview(dividerLine())

        // Section 3: 自动隐藏与交互
        root.addArrangedSubview(sectionHeader("自动隐藏与交互"))
        autoHideCheck.target = self
        autoHideCheck.action = #selector(checkboxEdited)
        clickToHideCheck.target = self
        clickToHideCheck.action = #selector(checkboxEdited)

        root.addArrangedSubview(autoHideCheck)
        root.addArrangedSubview(sliderRow("收起延迟", slider: delaySlider, valueLabel: delayLabel, action: #selector(sliderEdited)))
        root.addArrangedSubview(sliderRow("动画时长", slider: durationSlider, valueLabel: durationLabel, action: #selector(sliderEdited)))
        root.addArrangedSubview(sliderRow("边缘感应宽度", slider: triggerSlider, valueLabel: triggerLabel, action: #selector(sliderEdited)))
        root.addArrangedSubview(clickToHideCheck)

        root.addArrangedSubview(dividerLine())

        // Section 4: 全局快捷键与数据备份
        root.addArrangedSubview(sectionHeader("快捷键与备份"))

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
        root.addArrangedSubview(labeledControlRow("展开/收起热键", control: hkStack))

        let exportBtn = NSButton(title: "导出配置…", target: self, action: #selector(exportClicked))
        exportBtn.bezelStyle = .rounded
        let importBtn = NSButton(title: "导入配置…", target: self, action: #selector(importClicked))
        importBtn.bezelStyle = .rounded
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let resetBtn = NSButton(title: "恢复默认参数", target: self, action: #selector(resetDefaultsClicked))
        resetBtn.bezelStyle = .rounded

        let footer = NSStackView(views: [exportBtn, importBtn, spacer, resetBtn])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        root.addArrangedSubview(footer)

        root.setHuggingPriority(.required, for: .vertical)
        root.setHuggingPriority(.required, for: .horizontal)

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
        box.widthAnchor.constraint(equalToConstant: 452).isActive = true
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

    private func publishChange() {
        settings.clamp()
        syncControls()
        onSettingsChanged(settings)
    }

    @objc private func sliderEdited() {
        settings.iconSize = CGFloat(round(iconSizeSlider.doubleValue))
        settings.iconSpacing = CGFloat(round(spacingSlider.doubleValue))
        settings.edgeMargin = CGFloat(round(marginSlider.doubleValue))
        settings.hoverScale = CGFloat((hoverSlider.doubleValue * 100).rounded() / 100)
        settings.collapseDelay = (delaySlider.doubleValue * 100).rounded() / 100
        settings.animationDuration = (durationSlider.doubleValue * 100).rounded() / 100
        settings.edgeTriggerWidth = CGFloat(round(triggerSlider.doubleValue))
        publishChange()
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
        fresh.autoHide = settings.autoHide // Preserve auto-hide preference unless user toggles it
        settings = fresh
        publishChange()
    }
}
