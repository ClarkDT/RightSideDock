import Cocoa

enum AppPickerAction {
    case addEntry(DockEntry)
    case pickFolder
    case promptURL
    case addDivider
    case openSettings
}

final class AppPicker: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let search = NSSearchField()
    private let table = NSTableView()
    private let status = NSTextField(labelWithString: "正在查找应用…")
    private let excluded: Set<String>
    private let onAction: (AppPickerAction) -> Void
    private var installed: [InstalledApp]?
    private var results: [InstalledApp] = []
    private var displayedQuery = ""

    init(excluding: Set<String>, onAction: @escaping (AppPickerAction) -> Void) {
        excluded = excluding
        self.onAction = onAction
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = NSSize(width: 304, height: 368)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: preferredContentSize))
        search.placeholderString = "搜索应用名称或 Bundle ID"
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

        let separator = NSBox()
        separator.boxType = .separator

        let folderBtn = makeFooterButton(title: "文件夹…", symbol: "folder.badge.plus", action: #selector(addFolderClicked))
        let urlBtn = makeFooterButton(title: "网址…", symbol: "globe", action: #selector(addURLClicked))
        let dividerBtn = makeFooterButton(title: "分隔线", symbol: "minus", action: #selector(addDividerClicked))
        let settingsBtn = makeFooterButton(title: "", symbol: "gearshape", action: #selector(settingsClicked))
        settingsBtn.toolTip = "打开 RightSideDock 设置"

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let footer = NSStackView(views: [folderBtn, urlBtn, dividerBtn, spacer, settingsBtn])
        footer.orientation = .horizontal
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
            scroll.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -6),

            status.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            status.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),

            separator.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -7),

            footer.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -9)
        ])
    }

    private func makeFooterButton(title: String, symbol: String, action: Selector) -> NSButton {
        let btn = NSButton()
        btn.bezelStyle = .inline
        btn.title = title
        btn.font = .systemFont(ofSize: 11)
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            btn.image = img.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
            btn.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        btn.target = self
        btn.action = action
        return btn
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
                self.installed = apps.filter { !self.excluded.contains($0.entry.id) }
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
            let matchingIDs = Set(nameMatches.map(\.entry.id))
            results = nameMatches + apps.filter {
                !matchingIDs.contains($0.entry.id) && $0.entry.bundleID.localizedStandardContains(query)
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
