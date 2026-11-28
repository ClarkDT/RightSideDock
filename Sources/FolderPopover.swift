import Cocoa
import QuickLookThumbnailing

/// Tile cell used in FolderPopover's `.preview` (grid thumbnail) mode.
private final class FolderGridTileView: NSControl {
    private var trackingArea: NSTrackingArea?
    let thumbView = NSImageView()
    let nameLabel = NSTextField(wrappingLabelWithString: "")
    private var isHovered = false { didSet { refreshHighlight() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        layer?.cornerRadius = 9

        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.wantsLayer = true
        thumbView.layer?.shadowColor = NSColor.black.cgColor
        thumbView.layer?.shadowOpacity = 0.14
        thumbView.layer?.shadowRadius = 3
        thumbView.layer?.shadowOffset = NSSize(width: 0, height: -1)
        thumbView.translatesAutoresizingMaskIntoConstraints = false

        nameLabel.font = .systemFont(ofSize: 11, weight: .regular)
        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center
        nameLabel.maximumNumberOfLines = 2
        nameLabel.cell?.truncatesLastVisibleLine = true
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.preferredMaxLayoutWidth = 86
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(thumbView)
        addSubview(nameLabel)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 96),
            heightAnchor.constraint(equalToConstant: 98),
            thumbView.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            thumbView.centerXAnchor.constraint(equalTo: centerXAnchor),
            thumbView.widthAnchor.constraint(equalToConstant: 50),
            thumbView.heightAnchor.constraint(equalToConstant: 50),
            nameLabel.topAnchor.constraint(equalTo: thumbView.bottomAnchor, constant: 5),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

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

    private func refreshHighlight() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = isHovered
                ? NSColor.labelColor.withAlphaComponent(0.08).cgColor
                : NSColor.clear.cgColor
        }
    }
}

/// Lightweight popover browser for pinned folders supporting `.automatic`, `.list`, and `.preview` (QuickLook grid) modes.
final class FolderPopoverController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private struct FolderItem {
        let url: URL
        let name: String
        let isDirectory: Bool
        let isPreviewableMedia: Bool
    }

    private static let previewExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "bmp", "svg", "icns",
        "pdf", "mp4", "mov", "m4v", "avi", "psd", "ai", "sketch", "fig", "pages", "key", "numbers"
    ]

    private let rootURL: URL
    private var stack: [URL]
    private var items: [FolderItem] = []
    private(set) var preferredMode: FolderDisplayMode
    private var effectiveMode: FolderDisplayMode = .list
    private let onModeChanged: ((FolderDisplayMode) -> Void)?
    private let onDismiss: () -> Void

    private let backButton = NSButton()
    private let titleLabel = NSTextField(labelWithString: "")
    private let modeButton = NSPopUpButton(frame: .zero, pullsDown: false)
    private let openInFinderButton = NSButton()

    private let listScroll = NSScrollView()
    private let table = NSTableView()

    private let gridScroll = NSScrollView()
    private let gridDocument = FlippedView()
    private let gridRowsStack = NSStackView()

    private let emptyLabel = NSTextField(labelWithString: "")
    private var thumbnailCache: [URL: NSImage] = [:]
    private static let listCellID = NSUserInterfaceItemIdentifier("FolderListCell")

    init(
        folderURL: URL,
        displayMode: FolderDisplayMode = .automatic,
        onModeChanged: ((FolderDisplayMode) -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.rootURL = folderURL
        self.stack = [folderURL]
        self.preferredMode = displayMode
        self.onModeChanged = onModeChanged
        self.onDismiss = onDismiss
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = NSSize(width: 320, height: 360)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var currentURL: URL { stack.last ?? rootURL }

    /// Pure heuristic for `.automatic`: chooses `.preview` (grid) when the folder contains
    /// predominantly visual media (images/PDFs/videos) or a compact set of items (`<= 12`),
    /// and `.list` for larger text/code/project directories (`> 12` non-media items).
    static func resolveEffectiveMode(
        preferred: FolderDisplayMode,
        itemCount: Int,
        previewableMediaCount: Int
    ) -> FolderDisplayMode {
        switch preferred {
        case .list:
            return .list
        case .preview:
            return .preview
        case .automatic:
            if itemCount == 0 { return .list }
            if previewableMediaCount > 0 && previewableMediaCount * 2 >= itemCount && itemCount <= 48 {
                return .preview
            }
            return itemCount <= 12 ? .preview : .list
        }
    }

    func applyDisplayMode(_ mode: FolderDisplayMode) {
        preferredMode = mode
        syncModePopup()
        applyResolvedLayout()
    }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: preferredContentSize))

        backButton.isBordered = false
        backButton.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: tr("返回上级", "Back"))
        backButton.contentTintColor = .secondaryLabelColor
        backButton.toolTip = tr("返回上级文件夹", "Back to parent folder")
        backButton.target = self
        backButton.action = #selector(navigateBack)

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        modeButton.controlSize = .small
        modeButton.bezelStyle = .rounded
        modeButton.font = .systemFont(ofSize: 11)
        for mode in FolderDisplayMode.allCases {
            modeButton.addItem(withTitle: mode.title)
        }
        modeButton.toolTip = tr("文件夹显示模式（自动 / 列表 / 预览）", "Folder display mode (Auto / List / Grid)")
        modeButton.target = self
        modeButton.action = #selector(modePopupChanged)
        syncModePopup()

        openInFinderButton.isBordered = false
        if let finderIcon = NSImage(systemSymbolName: "arrow.up.forward.square", accessibilityDescription: tr("在 Finder 中打开", "Open in Finder")) {
            openInFinderButton.image = finderIcon.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
            openInFinderButton.contentTintColor = .secondaryLabelColor
        } else {
            openInFinderButton.title = "Finder"
        }
        openInFinderButton.toolTip = tr("在 Finder 中打开当前文件夹", "Open current folder in Finder")
        openInFinderButton.target = self
        openInFinderButton.action = #selector(openCurrentInFinder)

        let header = NSStackView(views: [backButton, titleLabel, modeButton, openInFinderButton])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 6
        header.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        // List view setup
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Item")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .inset
        table.rowHeight = 30
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)

        listScroll.drawsBackground = false
        listScroll.hasVerticalScroller = true
        listScroll.autohidesScrollers = true
        listScroll.documentView = table
        listScroll.translatesAutoresizingMaskIntoConstraints = false

        // Preview grid setup
        gridRowsStack.orientation = .vertical
        gridRowsStack.alignment = .leading
        gridRowsStack.spacing = 6
        gridRowsStack.translatesAutoresizingMaskIntoConstraints = false
        gridDocument.addSubview(gridRowsStack)

        gridScroll.drawsBackground = false
        gridScroll.hasVerticalScroller = true
        gridScroll.autohidesScrollers = true
        gridScroll.documentView = gridDocument
        gridScroll.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.stringValue = tr("文件夹为空", "Folder is empty")
        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(header)
        view.addSubview(separator)
        view.addSubview(listScroll)
        view.addSubview(gridScroll)
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            backButton.widthAnchor.constraint(equalToConstant: 20),
            openInFinderButton.widthAnchor.constraint(equalToConstant: 22),

            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            separator.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            separator.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            separator.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),

            listScroll.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 4),
            listScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            listScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            listScroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),

            gridScroll.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 8),
            gridScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            gridScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            gridScroll.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),

            gridRowsStack.topAnchor.constraint(equalTo: gridDocument.topAnchor),
            gridRowsStack.leadingAnchor.constraint(equalTo: gridDocument.leadingAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: listScroll.centerYAnchor)
        ])

        reloadDirectory()
    }

    func focusList() {
        guard let window = view.window else { return }
        window.makeKey()
        if effectiveMode == .list {
            window.makeFirstResponder(table)
        } else {
            window.makeFirstResponder(self)
        }
    }

    private func syncModePopup() {
        if let idx = FolderDisplayMode.allCases.firstIndex(of: preferredMode) {
            modeButton.selectItem(at: idx)
        }
    }

    @objc private func modePopupChanged() {
        let idx = modeButton.indexOfSelectedItem
        guard FolderDisplayMode.allCases.indices.contains(idx) else { return }
        let chosen = FolderDisplayMode.allCases[idx]
        preferredMode = chosen
        onModeChanged?(chosen)
        applyResolvedLayout()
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
            let ext = itemURL.pathExtension.lowercased()
            let isMedia = !isDir && Self.previewExtensions.contains(ext)
            return FolderItem(url: itemURL, name: name, isDirectory: isDir, isPreviewableMedia: isMedia)
        }.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        emptyLabel.isHidden = !items.isEmpty
        applyResolvedLayout()
    }

    private func applyResolvedLayout() {
        let mediaCount = items.filter(\.isPreviewableMedia).count
        effectiveMode = Self.resolveEffectiveMode(
            preferred: preferredMode,
            itemCount: items.count,
            previewableMediaCount: mediaCount
        )

        if effectiveMode == .preview && !items.isEmpty {
            listScroll.isHidden = true
            gridScroll.isHidden = false
            preferredContentSize = NSSize(width: 328, height: 376)
            rebuildGrid()
        } else {
            gridScroll.isHidden = true
            listScroll.isHidden = false
            preferredContentSize = NSSize(width: 312, height: 356)
            table.reloadData()
            if !items.isEmpty {
                table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                table.scrollRowToVisible(0)
            }
        }
    }

    private func rebuildGrid() {
        for sub in gridRowsStack.arrangedSubviews {
            gridRowsStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        let columns = 3
        var index = 0
        while index < items.count {
            let end = min(index + columns, items.count)
            let rowStack = NSStackView()
            rowStack.orientation = .horizontal
            rowStack.alignment = .top
            rowStack.spacing = 6
            for i in index..<end {
                let item = items[i]
                let tile = FolderGridTileView(frame: .zero)
                tile.tag = i
                tile.nameLabel.stringValue = item.name
                tile.toolTip = item.url.path
                tile.target = self
                tile.action = #selector(gridTileClicked(_:))
                tile.thumbView.image = iconOrCachedThumbnail(for: item, size: 50)
                requestQuickLookThumbnailIfNeeded(for: item, size: 50) { [weak tile] img in
                    tile?.thumbView.image = img
                }
                rowStack.addArrangedSubview(tile)
            }
            gridRowsStack.addArrangedSubview(rowStack)
            index = end
        }
        gridRowsStack.layoutSubtreeIfNeeded()
        let contentSize = gridRowsStack.fittingSize
        gridDocument.frame = NSRect(x: 0, y: 0, width: max(300, contentSize.width), height: contentSize.height + 8)
    }

    private func iconOrCachedThumbnail(for item: FolderItem, size: CGFloat) -> NSImage {
        if let cached = thumbnailCache[item.url] {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        let copy = (icon.copy() as? NSImage) ?? icon
        copy.size = NSSize(width: size, height: size)
        return copy
    }

    private func requestQuickLookThumbnailIfNeeded(
        for item: FolderItem,
        size: CGFloat,
        completion: @escaping (NSImage) -> Void
    ) {
        guard !item.isDirectory else { return }
        if let cached = thumbnailCache[item.url] {
            completion(cached)
            return
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let req = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: size, height: size),
            scale: scale,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
            guard let img = rep?.nsImage else { return }
            DispatchQueue.main.async {
                self?.thumbnailCache[item.url] = img
                completion(img)
            }
        }
    }

    // MARK: NSTableViewDataSource & Delegate (List Mode)

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let iconView = NSImageView()
        iconView.image = iconOrCachedThumbnail(for: item, size: 22)
        iconView.imageScaling = .scaleProportionallyDown
        if item.isPreviewableMedia {
            requestQuickLookThumbnailIfNeeded(for: item, size: 22) { [weak iconView] img in
                iconView?.image = img
            }
        }

        let nameLabel = NSTextField(labelWithString: item.name)
        nameLabel.font = .systemFont(ofSize: 12.5)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.toolTip = item.url.path
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var views: [NSView] = [iconView, nameLabel]
        if item.isDirectory, let chevron = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil) {
            let arrow = NSImageView(image: chevron.withSymbolConfiguration(.init(pointSize: 10, weight: .semibold)) ?? chevron)
            arrow.contentTintColor = .tertiaryLabelColor
            arrow.setContentHuggingPriority(.required, for: .horizontal)
            views.append(arrow)
        }

        let rowStack = NSStackView(views: views)
        rowStack.alignment = .centerY
        rowStack.spacing = 8
        rowStack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22)
        ])
        return rowStack
    }

    // MARK: Interaction

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 36 where effectiveMode == .list, 76 where effectiveMode == .list: // Return / Enter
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

    @objc private func gridTileClicked(_ sender: FolderGridTileView) {
        let reveal = NSApp.currentEvent?.modifierFlags.contains(.command) == true
        openItem(at: sender.tag, revealInFinder: reveal)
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
