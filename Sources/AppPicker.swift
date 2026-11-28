import Cocoa

enum AppPickerAction {
    case addEntry(DockEntry)
    case pickFolder
    case promptURL
    case addDivider
    case openSettings
}

/// Roomy, borderless hover-tile button for the AppPicker footer (avoids the cramped `.inline` capsule).
final class PickerActionTileButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private let symbolView = NSImageView()
    private let captionLabel = NSTextField(labelWithString: "")
    private var isHovered = false { didSet { updateBackground() } }

    init(title: String, symbol: String, target: AnyObject?, action: Selector) {
        super.init(frame: .zero)
        self.target = target
        self.action = action
        wantsLayer = true
        isBordered = false
        self.title = ""
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor.clear.cgColor
        setAccessibilityLabel(title)

        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            symbolView.image = img.withSymbolConfiguration(.init(pointSize: 13.5, weight: .medium))
            symbolView.contentTintColor = .labelColor
        }
        symbolView.translatesAutoresizingMaskIntoConstraints = false

        captionLabel.stringValue = title
        captionLabel.font = .systemFont(ofSize: 11, weight: .medium)
        captionLabel.textColor = .secondaryLabelColor
        captionLabel.alignment = .center
        captionLabel.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [symbolView, captionLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    // Ensure clicks anywhere inside the tile trigger the button rather than hitting subviews.
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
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

    private func updateBackground() {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            layer?.backgroundColor = isHovered
                ? NSColor.labelColor.withAlphaComponent(0.09).cgColor
                : NSColor.clear.cgColor
        }
        captionLabel.textColor = isHovered ? .labelColor : .secondaryLabelColor
    }
}

/// Custom cell for AppPicker rows showing a crisp 26pt icon, localized app name, and optional English alias.
private final class AppPickerRowCell: NSTableCellView {
    let iconBox = NSImageView()
    let titleLabel = NSTextField(labelWithString: "")
    let subtitleLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconBox.imageScaling = .scaleProportionallyDown
        iconBox.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 13, weight: .regular)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = .systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = .tertiaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.alignment = .right
        subtitleLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconBox)
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        imageView = iconBox
        textField = titleLabel

        NSLayoutConstraint.activate([
            iconBox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            iconBox.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconBox.widthAnchor.constraint(equalToConstant: 26),
            iconBox.heightAnchor.constraint(equalToConstant: 26),

            titleLabel.leadingAnchor.constraint(equalTo: iconBox.trailingAnchor, constant: 10),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: subtitleLabel.leadingAnchor, constant: -8),

            subtitleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            subtitleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class AppPicker: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let search = NSSearchField()
    private let table = NSTableView()
    private let status = NSTextField(labelWithString: "正在查找应用…")
    private var excluded: Set<String>
    private let onAction: (AppPickerAction) -> Void
    private var allScanned: [InstalledApp]?
    private var installed: [InstalledApp]?
    private var results: [InstalledApp] = []
    private var displayedQuery = ""
    private var iconCache: [String: NSImage] = [:]
    private static let cellIdentifier = NSUserInterfaceItemIdentifier("AppPickerCell")

    init(excluding: Set<String>, onAction: @escaping (AppPickerAction) -> Void) {
        excluded = excluding
        self.onAction = onAction
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = NSSize(width: 332, height: 408)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: preferredContentSize))

        search.placeholderString = "搜索应用（点击或直接拖到侧边栏）"
        search.font = .systemFont(ofSize: 13)
        search.controlSize = .large
        search.delegate = self

        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("App")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .inset
        table.rowHeight = 36
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.setDraggingSourceOperationMask(.copy, forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(chooseClicked)

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table

        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor

        let separator = NSBox()
        separator.boxType = .separator

        let folderBtn = PickerActionTileButton(title: "文件夹", symbol: "folder.badge.plus", target: self, action: #selector(addFolderClicked))
        folderBtn.toolTip = "固定常用文件夹到副 Dock"
        let urlBtn = PickerActionTileButton(title: "网址", symbol: "globe", target: self, action: #selector(addURLClicked))
        urlBtn.toolTip = "添加常用网址快捷方式"
        let dividerBtn = PickerActionTileButton(title: "分隔线", symbol: "minus", target: self, action: #selector(addDividerClicked))
        dividerBtn.toolTip = "添加一条分组分隔线"
        let settingsBtn = PickerActionTileButton(title: "设置", symbol: "gearshape", target: self, action: #selector(settingsClicked))
        settingsBtn.toolTip = "打开 RightSideDock 设置"

        let footer = NSStackView(views: [folderBtn, urlBtn, dividerBtn, settingsBtn])
        footer.orientation = .horizontal
        footer.distribution = .fillEqually
        footer.alignment = .centerY
        footer.spacing = 6

        for item in [search, scroll, status, separator, footer] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
        }

        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            search.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            search.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            scroll.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -6),

            status.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),

            separator.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            separator.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            separator.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -8),

            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10)
        ])
    }

    func focusSearch() {
        guard let window = view.window else { return }
        window.makeKey()
        window.makeFirstResponder(search)
    }

    func scan() {
        if let cached = InstalledApp.cached {
            allScanned = cached
            installed = cached.filter { !excluded.contains($0.entry.id) }
            updateResults()
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let apps = InstalledApp.scan()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.allScanned = apps
                let filtered = apps.filter { !self.excluded.contains($0.entry.id) }
                let changed = self.installed?.map(\.entry.id) != filtered.map(\.entry.id)
                    || self.installed?.map(\.name) != filtered.map(\.name)
                if changed {
                    self.installed = filtered
                    self.updateResults()
                }
            }
        }
    }

    /// Updates the excluded set in place when the user drags an app from this list onto the Dock,
    /// allowing continuous multi-item drag-and-drop without closing the popover.
    func updateExcluded(_ updatedExcluded: Set<String>) {
        excluded = updatedExcluded
        if let allScanned {
            installed = allScanned.filter { !excluded.contains($0.entry.id) }
            updateResults()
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
            results = apps
                .compactMap { app -> (Int, InstalledApp)? in
                    guard let rank = app.matchRank(for: query) else { return nil }
                    return (rank, app)
                }
                .sorted { lhs, rhs in
                    if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
                    return lhs.1.name.localizedStandardCompare(rhs.1.name) == .orderedAscending
                }
                .map(\.1)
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

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard results.indices.contains(row), let path = results[row].entry.path else { return nil }
        return URL(fileURLWithPath: path) as NSURL
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let app = results[row]
        let cell: AppPickerRowCell
        if let reused = tableView.makeView(withIdentifier: Self.cellIdentifier, owner: nil) as? AppPickerRowCell {
            cell = reused
        } else {
            let created = AppPickerRowCell()
            created.identifier = Self.cellIdentifier
            cell = created
        }
        cell.titleLabel.stringValue = app.name
        cell.subtitleLabel.stringValue = app.secondaryName ?? ""
        cell.subtitleLabel.isHidden = (app.secondaryName == nil)
        cell.toolTip = app.entry.bundleID

        if let path = app.entry.path {
            if let cached = iconCache[path] {
                cell.iconBox.image = cached
            } else {
                let img = NSWorkspace.shared.icon(forFile: path)
                iconCache[path] = img
                cell.iconBox.image = img
            }
        } else {
            cell.iconBox.image = nil
        }
        return cell
    }

    @objc private func chooseClicked() { choose(table.clickedRow) }
    @objc private func addFolderClicked() { onAction(.pickFolder) }
    @objc private func addURLClicked() { onAction(.promptURL) }
    @objc private func addDividerClicked() { onAction(.addDivider) }
    @objc private func settingsClicked() { onAction(.openSettings) }

    private func choose(_ row: Int) {
        guard results.indices.contains(row) else { return }
        onAction(.addEntry(results[row].entry))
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
