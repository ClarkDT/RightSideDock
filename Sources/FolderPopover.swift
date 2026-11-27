import Cocoa

/// Lightweight popover browser for folders pinned to RightSideDock.
final class FolderPopoverController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private struct FolderItem {
        let url: URL
        let name: String
        let isDirectory: Bool
    }

    private let rootURL: URL
    private var stack: [URL]
    private var items: [FolderItem] = []
    private let onDismiss: () -> Void

    private let backButton = NSButton()
    private let titleLabel = NSTextField(labelWithString: "")
    private let openInFinderButton = NSButton()
    private let table = NSTableView()
    private let emptyLabel = NSTextField(labelWithString: "文件夹为空")

    init(folderURL: URL, onDismiss: @escaping () -> Void) {
        self.rootURL = folderURL
        self.stack = [folderURL]
        self.onDismiss = onDismiss
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = NSSize(width: 296, height: 340)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var currentURL: URL { stack.last ?? rootURL }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: preferredContentSize))

        backButton.bezelStyle = .inline
        backButton.isBordered = false
        backButton.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "返回上级")
        backButton.toolTip = "返回上级文件夹"
        backButton.target = self
        backButton.action = #selector(navigateBack)

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        openInFinderButton.bezelStyle = .inline
        openInFinderButton.title = "在 Finder 打开"
        openInFinderButton.font = .systemFont(ofSize: 11)
        openInFinderButton.target = self
        openInFinderButton.action = #selector(openCurrentInFinder)
        openInFinderButton.setContentHuggingPriority(.required, for: .horizontal)

        let header = NSStackView(views: [backButton, titleLabel, openInFinderButton])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 6
        header.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Item")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = 28
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = table
        scroll.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(header)
        view.addSubview(separator)
        view.addSubview(scroll)
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            backButton.widthAnchor.constraint(equalToConstant: 20),
            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            separator.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            separator.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            separator.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),

            scroll.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),

            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)
        ])

        reloadDirectory()
    }

    func focusList() {
        guard let window = view.window else { return }
        window.makeKey()
        window.makeFirstResponder(table)
    }

    private func reloadDirectory() {
        let url = currentURL
        titleLabel.stringValue = FileManager.default.displayName(atPath: url.path)
        titleLabel.toolTip = url.path
        backButton.isHidden = stack.count <= 1

        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .localizedNameKey]
        let rawURLs = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        )) ?? []

        items = rawURLs.map { itemURL in
            let values = try? itemURL.resourceValues(forKeys: Set(keys))
            let isDir = (values?.isDirectory == true) && (values?.isPackage != true)
            let name = values?.localizedName ?? FileManager.default.displayName(atPath: itemURL.path)
            return FolderItem(url: itemURL, name: name, isDirectory: isDir)
        }.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        table.reloadData()
        emptyLabel.isHidden = !items.isEmpty
        if !items.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let iconView = NSImageView()
        iconView.image = NSWorkspace.shared.icon(forFile: item.url.path)
        iconView.imageScaling = .scaleProportionallyDown

        let nameLabel = NSTextField(labelWithString: item.name)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.toolTip = item.url.path
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var views: [NSView] = [iconView, nameLabel]
        if item.isDirectory, let chevron = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil) {
            let arrow = NSImageView(image: chevron)
            arrow.contentTintColor = .tertiaryLabelColor
            arrow.setContentHuggingPriority(.required, for: .horizontal)
            views.append(arrow)
        }

        let rowStack = NSStackView(views: views)
        rowStack.alignment = .centerY
        rowStack.spacing = 7
        rowStack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20)
        ])
        return rowStack
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 36, 76: // Return / Enter
            openItem(at: table.selectedRow, revealInFinder: event.modifierFlags.contains(.command))
        case 51 where stack.count > 1: // Delete -> navigate up
            navigateBack()
        default:
            super.keyDown(with: event)
        }
    }

    @objc private func rowClicked() {
        let reveal = NSApp.currentEvent?.modifierFlags.contains(.command) == true
        openItem(at: table.clickedRow, revealInFinder: reveal)
    }

    private func openItem(at row: Int, revealInFinder: Bool) {
        guard items.indices.contains(row) else { return }
        let item = items[row]
        if revealInFinder {
            NSWorkspace.shared.activateFileViewerSelecting([item.url])
            onDismiss()
            return
        }
        if item.isDirectory {
            stack.append(item.url)
            reloadDirectory()
        } else {
            NSWorkspace.shared.open(item.url)
            onDismiss()
        }
    }

    @objc private func navigateBack() {
        guard stack.count > 1 else { return }
        stack.removeLast()
        reloadDirectory()
    }

    @objc private func openCurrentInFinder() {
        NSWorkspace.shared.open(currentURL)
        onDismiss()
    }
}
