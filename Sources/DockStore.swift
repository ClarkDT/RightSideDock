import Cocoa

final class DockStore {
    static let defaults: UserDefaults = {
        if let suite = ProcessInfo.processInfo.environment["RIGHT_SIDE_DOCK_DEFAULTS_SUITE"],
           let defaults = UserDefaults(suiteName: suite) { return defaults }
        // The raw binary's standard domain is "RightSideDock". Pin the .app bundle to the
        // same domain so both builds share the saved dock list and settings.
        if Bundle.main.bundleIdentifier != nil, let shared = UserDefaults(suiteName: "RightSideDock") {
            return shared
        }
        return .standard
    }()

    static let entriesKey = "DockEntries"
    private(set) var entries: [DockEntry]
    let defaults: UserDefaults

    init(defaults: UserDefaults = DockStore.defaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.entriesKey),
           let saved = try? PropertyListDecoder().decode([DockEntry].self, from: data) {
            entries = saved
        } else {
            let defaultApps: [(String, String)] = [
                ("com.apple.finder", "/System/Library/CoreServices/Finder.app"),
                ("com.apple.Safari", "/Applications/Safari.app"),
                ("com.apple.Terminal", "/System/Applications/Utilities/Terminal.app"),
                ("com.apple.Notes", "/System/Applications/Notes.app")
            ]
            entries = defaultApps
                .map { DockEntry(bundleID: $0.0, path: $0.1) }
                .filter { $0.applicationURL != nil }
        }
    }

    func contains(id: String) -> Bool {
        entries.contains { $0.id == id }
    }

    @discardableResult
    func append(_ entry: DockEntry) -> Bool {
        if entry.kind != .divider {
            guard !entries.contains(where: { $0.id == entry.id }) else { return false }
        }
        entries.append(entry)
        save()
        return true
    }

    @discardableResult
    func insert(_ entry: DockEntry, at index: Int) -> Bool {
        if entry.kind != .divider {
            guard !entries.contains(where: { $0.id == entry.id }) else { return false }
        }
        let clamped = min(max(0, index), entries.count)
        entries.insert(entry, at: clamped)
        save()
        return true
    }

    /// Inserts `entry` at `index`, or moves the existing matching entry to `index` if already pinned.
    func insertOrMove(_ entry: DockEntry, at index: Int) {
        if entry.kind != .divider, let existingIdx = entries.firstIndex(where: { $0.id == entry.id }) {
            entries.remove(at: existingIdx)
            let adjusted = existingIdx < index ? index - 1 : index
            let clamped = min(max(0, adjusted), entries.count)
            entries.insert(entry, at: clamped)
            save()
            return
        }
        insert(entry, at: index)
    }

    func remove(_ id: String) {
        entries.removeAll { $0.id == id }
        save()
    }

    func updateTitle(for id: String, title: String?) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        entries[idx].title = (trimmed?.isEmpty == false) ? trimmed : nil
        save()
    }

    func move(_ id: String, to destination: Int) {
        guard let source = entries.firstIndex(where: { $0.id == id }),
              entries.indices.contains(destination), source != destination else { return }
        let entry = entries.remove(at: source)
        entries.insert(entry, at: destination)
        save()
    }

    func replaceAll(with newEntries: [DockEntry]) {
        var deduplicated: [DockEntry] = []
        var seen: Set<String> = []
        for entry in newEntries {
            if entry.kind == .divider || seen.insert(entry.id).inserted {
                deduplicated.append(entry)
            }
        }
        entries = deduplicated
        save()
    }

    private func save() {
        do {
            defaults.set(try PropertyListEncoder().encode(entries), forKey: Self.entriesKey)
        } catch {
            NSLog("RightSideDock: %@", error.localizedDescription)
        }
    }
}

struct InstalledApp {
    let entry: DockEntry
    let name: String

    private static let cacheLock = NSLock()
    private static var cachedApps: [InstalledApp]?

    static var cached: [InstalledApp]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cachedApps
    }

    static func invalidateCache() {
        cacheLock.lock()
        cachedApps = nil
        cacheLock.unlock()
    }

    @discardableResult
    static func scan() -> [InstalledApp] {
        let files = FileManager.default
        let roots = ["/Applications", "/System/Applications",
                     files.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        var apps: [String: InstalledApp] = [:]
        for root in roots {
            guard let urls = files.enumerator(at: URL(fileURLWithPath: root, isDirectory: true),
                                             includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in urls where url.pathExtension.lowercased() == "app" {
                urls.skipDescendants()
                guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, apps[id] == nil else { continue }
                let displayName = files.displayName(atPath: url.path)
                let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                    ?? bundle.localizedInfoDictionary?["CFBundleName"] as? String
                    ?? (displayName.hasSuffix(".app") ? String(displayName.dropLast(4)) : displayName)
                apps[id] = InstalledApp(entry: DockEntry(bundleID: id, path: url.path), name: name)
            }
        }
        let sorted = apps.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.entry.bundleID < $1.entry.bundleID : order == .orderedAscending
        }
        cacheLock.lock()
        cachedApps = sorted
        cacheLock.unlock()
        return sorted
    }
}

/// Watches a directory's own entries (add / remove / rename) via a vnode dispatch source.
final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject

    init?(path: String, onChange: @escaping () -> Void) {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main
        )
        source.setEventHandler(handler: onChange)
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit { source.cancel() }
}
