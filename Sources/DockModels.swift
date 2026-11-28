import Cocoa
import UniformTypeIdentifiers

enum DockEntryKind: String, Codable {
    case app
    case folder
    case url
    case divider
}

enum FolderDisplayMode: String, Codable, CaseIterable {
    case automatic
    case list
    case preview

    var title: String {
        switch self {
        case .automatic: return tr("自动", "Auto")
        case .list: return tr("列表", "List")
        case .preview: return tr("预览", "Grid")
        }
    }

    var symbolName: String {
        switch self {
        case .automatic: return "sparkles"
        case .list: return "list.bullet"
        case .preview: return "square.grid.2x2"
        }
    }
}

/// Represents a single item in RightSideDock.
/// Backward-compatible with v1 PropertyList dictionaries (`{ bundleID, path? }`)
/// that predate the `kind` discriminator.
struct DockEntry: Codable, Equatable {
    var kind: DockEntryKind
    /// For `.app`: bundle identifier. For `.divider`: unique UUID string.
    var bundleID: String
    /// For `.app`: fallback `.app` path. For `.folder`: directory path.
    var path: String?
    /// For `.url`: full URL string (`https://...`).
    var urlString: String?
    /// Optional custom display label (used primarily for `.url` or `.folder`).
    var title: String?
    /// Preferred popover presentation mode for `.folder` entries (defaults to `.automatic` when `nil`).
    var folderDisplayMode: FolderDisplayMode?
    /// Whether this entry is pinned to the permanent top zone of RightSideDock (`nil` / `false` = normal zone).
    var isPinnedToTop: Bool?

    var effectiveFolderDisplayMode: FolderDisplayMode {
        folderDisplayMode ?? .automatic
    }

    var isPinned: Bool {
        get { kind != .divider && (isPinnedToTop == true) }
        set { isPinnedToTop = (kind != .divider && newValue) ? true : nil }
    }

    // MARK: Convenience constructors

    init(bundleID: String, path: String? = nil) {
        self.kind = .app
        self.bundleID = bundleID
        self.path = path
        self.urlString = nil
        self.title = nil
        self.folderDisplayMode = nil
        self.isPinnedToTop = nil
    }

    static func app(bundleID: String, path: String? = nil) -> DockEntry {
        DockEntry(bundleID: bundleID, path: path)
    }

    static func folder(path: String, title: String? = nil, displayMode: FolderDisplayMode? = nil) -> DockEntry {
        let standardized = (path as NSString).standardizingPath
        var entry = DockEntry(bundleID: "", path: standardized)
        entry.kind = .folder
        entry.title = title
        entry.folderDisplayMode = displayMode
        return entry
    }

    static func webURL(_ rawURL: String, title: String? = nil) -> DockEntry? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized: String
        if trimmed.contains("://") {
            normalized = trimmed
        } else {
            normalized = "https://" + trimmed
        }
        guard let parsed = URL(string: normalized),
              let scheme = parsed.scheme?.lowercased(),
              ["http", "https", "file", "mailto"].contains(scheme) else { return nil }
        var entry = DockEntry(bundleID: "", path: nil)
        entry.kind = .url
        entry.urlString = parsed.absoluteString
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.title = (cleanTitle?.isEmpty == false) ? cleanTitle : nil
        return entry
    }

    static func divider(id: String = UUID().uuidString) -> DockEntry {
        var entry = DockEntry(bundleID: id, path: nil)
        entry.kind = .divider
        return entry
    }

    // MARK: Unique stable identifier inside the Dock

    var id: String {
        switch kind {
        case .app:
            return bundleID
        case .folder:
            let p = ((path ?? "") as NSString).standardizingPath
            return "folder:\(p)"
        case .url:
            return "url:\(urlString ?? "")"
        case .divider:
            return "divider:\(bundleID)"
        }
    }

    // MARK: Codable (backward-compatible with v1 `{ bundleID, path }`)

    private enum CodingKeys: String, CodingKey {
        case kind
        case bundleID
        case path
        case urlString
        case title
        case folderDisplayMode
        case isPinnedToTop
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedKind = try container.decodeIfPresent(DockEntryKind.self, forKey: .kind) ?? .app
        self.kind = decodedKind
        self.bundleID = try container.decodeIfPresent(String.self, forKey: .bundleID) ?? UUID().uuidString
        self.path = try container.decodeIfPresent(String.self, forKey: .path)
        self.urlString = try container.decodeIfPresent(String.self, forKey: .urlString)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.folderDisplayMode = try container.decodeIfPresent(FolderDisplayMode.self, forKey: .folderDisplayMode)
        let rawPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinnedToTop)
        self.isPinnedToTop = (decodedKind != .divider && rawPinned == true) ? true : nil
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(bundleID, forKey: .bundleID)
        try container.encodeIfPresent(path, forKey: .path)
        try container.encodeIfPresent(urlString, forKey: .urlString)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(folderDisplayMode, forKey: .folderDisplayMode)
        try container.encodeIfPresent(isPinned ? true : nil, forKey: .isPinnedToTop)
    }

    // MARK: Resolution & Display

    var applicationURL: URL? {
        guard kind == .app else { return nil }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           Bundle(url: url)?.bundleIdentifier == bundleID { return url }
        guard let path else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        return Bundle(url: url)?.bundleIdentifier == bundleID ? url : nil
    }

    var folderURL: URL? {
        guard kind == .folder, let path else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    var targetWebURL: URL? {
        guard kind == .url, let urlString else { return nil }
        return URL(string: urlString)
    }

    var isAvailable: Bool {
        kind == .divider || resolvedTargetURL() != nil
    }

    /// Resolves the underlying target URL once so callers don't repeat LaunchServices or disk checks.
    func resolvedTargetURL() -> URL? {
        switch kind {
        case .app: return applicationURL
        case .folder: return folderURL
        case .url: return targetWebURL
        case .divider: return nil
        }
    }

    var displayName: String {
        displayName(resolvedURL: resolvedTargetURL())
    }

    func displayName(resolvedURL: URL?) -> String {
        switch kind {
        case .app:
            if let url = resolvedURL {
                if L10n.isEnglish {
                    if let en = InstalledApp.readEnglishBundleName(for: url) {
                        return en
                    }
                    return url.deletingPathExtension().lastPathComponent
                } else if let zh = InstalledApp.readChineseBundleName(for: url) {
                    return zh
                }
                let name = FileManager.default.displayName(atPath: url.path)
                return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
            }
            if let path {
                return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            }
            return bundleID
        case .folder:
            if let title, !title.isEmpty { return title }
            if let path {
                let name = FileManager.default.displayName(atPath: path)
                return name.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : name
            }
            return tr("文件夹", "Folder")
        case .url:
            if let title, !title.isEmpty { return title }
            if let url = resolvedURL {
                if let host = url.host, !host.isEmpty {
                    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                }
                return url.absoluteString
            }
            return urlString ?? tr("网址", "URL")
        case .divider:
            return tr("分隔线", "Divider")
        }
    }

    var toolTipText: String {
        let resolved = resolvedTargetURL()
        return toolTipText(resolvedURL: resolved)
    }

    func toolTipText(resolvedURL: URL?) -> String {
        let rawName = displayName(resolvedURL: resolvedURL)
        let name = isPinned ? "\(rawName)\(tr("（已置顶）", " (Pinned)"))" : rawName
        let available = kind == .divider || resolvedURL != nil
        switch kind {
        case .app:
            return available ? name : "\(rawName)\(tr("（未找到应用）", " (App not found)"))"
        case .folder:
            return available ? "\(name)\n\(path ?? "")" : "\(rawName)\(tr("（未找到文件夹）", " (Folder not found)"))"
        case .url:
            if let raw = urlString, raw != rawName {
                return "\(name)\n\(raw)"
            }
            return name
        case .divider:
            return tr("分组分隔线（可拖拽移动或拖出移除）", "Divider (drag to move or drag out to remove)")
        }
    }

    func iconImage(pointSize: CGFloat) -> NSImage {
        iconImage(pointSize: pointSize, resolvedURL: resolvedTargetURL())
    }

    func baseIconImage(resolvedURL: URL?) -> NSImage? {
        switch kind {
        case .app:
            return resolvedURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSWorkspace.shared.icon(for: .applicationBundle)
        case .folder:
            return resolvedURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSWorkspace.shared.icon(for: .folder)
        case .url, .divider:
            return nil
        }
    }

    func iconImage(pointSize: CGFloat, resolvedURL: URL?, cachedBase: NSImage? = nil) -> NSImage {
        let size = NSSize(width: pointSize, height: pointSize)
        switch kind {
        case .app, .folder:
            let base = cachedBase ?? baseIconImage(resolvedURL: resolvedURL) ?? NSImage(size: size)
            let copy = (base.copy() as? NSImage) ?? base
            copy.size = size
            return copy
        case .url:
            return Self.renderWebIcon(label: displayName(resolvedURL: resolvedURL), pointSize: pointSize)
        case .divider:
            return NSImage(size: size)
        }
    }

    /// Renders a crisp squircle tile for pinned URLs with a globe motif and monogram badge.
    private static func renderWebIcon(label: String, pointSize: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: false) { rect in
            let inset = rect.insetBy(dx: pointSize * 0.06, dy: pointSize * 0.06)
            let radius = inset.width * 0.23
            let path = NSBezierPath(roundedRect: inset, xRadius: radius, yRadius: radius)
            let top = NSColor(srgbRed: 0.22, green: 0.56, blue: 0.98, alpha: 1.0)
            let bottom = NSColor(srgbRed: 0.11, green: 0.33, blue: 0.78, alpha: 1.0)
            NSGradient(colors: [top, bottom])?.draw(in: path, angle: -90)

            NSColor.white.withAlphaComponent(0.28).setStroke()
            path.lineWidth = max(0.75, pointSize * 0.025)
            path.stroke()

            if let globe = NSImage(systemSymbolName: "globe", accessibilityDescription: nil) {
                let symSize = pointSize * 0.44
                let config = NSImage.SymbolConfiguration(pointSize: symSize, weight: .medium)
                    .applying(.init(paletteColors: [.white.withAlphaComponent(0.92)]))
                if let styled = globe.withSymbolConfiguration(config) {
                    let s = styled.size
                    let origin = NSPoint(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2 + pointSize * 0.06)
                    styled.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1.0)
                }
            }

            let initial = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(3)).uppercased()
            if !initial.isEmpty {
                let font = NSFont.systemFont(ofSize: max(7, pointSize * 0.18), weight: .bold)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: NSColor.white.withAlphaComponent(0.95)
                ]
                let textSize = (initial as NSString).size(withAttributes: attrs)
                let textOrigin = NSPoint(x: rect.midX - textSize.width / 2, y: inset.minY + pointSize * 0.08)
                (initial as NSString).draw(at: textOrigin, withAttributes: attrs)
            }
            return true
        }
        return image
    }
}
