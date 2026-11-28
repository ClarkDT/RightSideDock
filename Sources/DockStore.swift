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

    /// Number of entries currently anchored in the permanent top pinned zone (`0 ..< pinnedCount`).
    var pinnedCount: Int {
        entries.prefix(while: \.isPinned).count
    }

    init(defaults: UserDefaults = DockStore.defaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.entriesKey),
           let saved = try? PropertyListDecoder().decode([DockEntry].self, from: data) {
            entries = Self.normalizedPinnedOrder(saved)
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

    private static func normalizedPinnedOrder(_ list: [DockEntry]) -> [DockEntry] {
        let pinned = list.filter(\.isPinned)
        let unpinned = list.filter { !$0.isPinned }
        return pinned + unpinned
    }

    func contains(id: String) -> Bool {
        entries.contains { $0.id == id }
    }

    @discardableResult
    func append(_ entry: DockEntry) -> Bool {
        if entry.kind != .divider {
            guard !entries.contains(where: { $0.id == entry.id }) else { return false }
        }
        if entry.isPinned {
            entries.insert(entry, at: pinnedCount)
        } else {
            entries.append(entry)
        }
        save()
        return true
    }

    @discardableResult
    func insert(_ entry: DockEntry, at index: Int) -> Bool {
        if entry.kind != .divider {
            guard !entries.contains(where: { $0.id == entry.id }) else { return false }
        }
        let lower = entry.isPinned ? 0 : pinnedCount
        let upper = entry.isPinned ? pinnedCount : entries.count
        let clamped = min(max(lower, index), upper)
        entries.insert(entry, at: clamped)
        save()
        return true
    }

    /// Inserts `entry` at `index`, or moves the existing matching entry to `index` if already pinned in the Dock
    /// (preserving its `isPinned` top-zone membership and clamping to its valid zone).
    func insertOrMove(_ entry: DockEntry, at index: Int) {
        if entry.kind != .divider, let existingIdx = entries.firstIndex(where: { $0.id == entry.id }) {
            let existing = entries.remove(at: existingIdx)
            var merged = entry
            merged.isPinned = existing.isPinned
            merged.folderDisplayMode = merged.folderDisplayMode ?? existing.folderDisplayMode
            merged.title = merged.title ?? existing.title
            let adjusted = existingIdx < index ? index - 1 : index
            let lower = merged.isPinned ? 0 : pinnedCount
            let upper = merged.isPinned ? pinnedCount : entries.count
            let clamped = min(max(lower, adjusted), upper)
            entries.insert(merged, at: clamped)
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

    func updateFolderDisplayMode(for id: String, mode: FolderDisplayMode) {
        guard let idx = entries.firstIndex(where: { $0.id == id }),
              entries[idx].kind == .folder else { return }
        entries[idx].folderDisplayMode = (mode == .automatic) ? nil : mode
        save()
    }

    /// Pins or unpins an item to/from the permanent top zone of RightSideDock.
    /// Returns the new `isPinned` state (`false` if not found or divider).
    @discardableResult
    func setPinned(_ id: String, pinned: Bool) -> Bool {
        guard let idx = entries.firstIndex(where: { $0.id == id }),
              entries[idx].kind != .divider else { return false }
        guard entries[idx].isPinned != pinned else { return pinned }
        var item = entries.remove(at: idx)
        item.isPinned = pinned
        // Both pinning (appending to end of pinned zone) and unpinning (placing at top of normal zone)
        // land cleanly at the new `pinnedCount` boundary!
        entries.insert(item, at: pinnedCount)
        save()
        return item.isPinned
    }

    @discardableResult
    func togglePinned(_ id: String) -> Bool {
        guard let existing = entries.first(where: { $0.id == id }),
              existing.kind != .divider else { return false }
        return setPinned(id, pinned: !existing.isPinned)
    }

    func move(_ id: String, to destination: Int) {
        guard let source = entries.firstIndex(where: { $0.id == id }),
              entries.indices.contains(destination) else { return }
        let isItemPinned = entries[source].isPinned
        let pCount = pinnedCount
        let clamped: Int
        if isItemPinned {
            clamped = min(max(0, destination), max(0, pCount - 1))
        } else {
            clamped = min(max(pCount, destination), entries.count - 1)
        }
        guard source != clamped else { return }
        let entry = entries.remove(at: source)
        entries.insert(entry, at: clamped)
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
        entries = Self.normalizedPinnedOrder(deduplicated)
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
    /// System-localized display name (e.g. "终端" on zh_CN macOS, "Terminal" on en macOS).
    let name: String
    /// Secondary English/bundle name when different from `name` (e.g. "Terminal"), shown subtly in search.
    let secondaryName: String?
    /// Additional searchable aliases (English name, filename, pinyin full & initials).
    let aliases: [String]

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

    /// Computes a relevance rank (`0` = best match, `nil` = no match) across Chinese display name,
    /// English/bundle aliases, Pinyin / initials, and Bundle ID.
    func matchRank(for query: String) -> Int? {
        guard !query.isEmpty else { return 0 }
        let lowered = query.lowercased()
        if name.localizedStandardContains(query) {
            return name.lowercased().hasPrefix(lowered) ? 0 : 1
        }
        if let secondaryName, secondaryName.localizedStandardContains(query) {
            return secondaryName.lowercased().hasPrefix(lowered) ? 2 : 3
        }
        if aliases.contains(where: { $0.localizedStandardContains(query) }) {
            return 4
        }
        if entry.bundleID.localizedStandardContains(query) {
            return 5
        }
        return nil
    }

    static func pinyinAliases(for text: String) -> [String] {
        // Only transliterate strings containing non-ASCII characters (e.g. Chinese app names).
        guard text.unicodeScalars.contains(where: { !$0.isASCII }) else { return [] }
        guard let latin = text.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false)?
            .lowercased() else { return [] }
        let syllables = latin.split { !$0.isLetter && !$0.isNumber }
        guard !syllables.isEmpty else { return [] }
        let joined = syllables.joined()
        let initials = String(syllables.compactMap(\.first))
        return joined == initials ? [joined] : [joined, initials]
    }

    /// Directly extracts Simplified Chinese (`zh_CN` / `zh-Hans`) localized app names from either
    /// Apple's compiled `InfoPlist.loctable` (used by macOS system apps like 终端, 备忘录, 系统设置)
    /// or `*.lproj/InfoPlist.strings` (used by third-party apps like 钉钉, 豆包, 百度网盘, 微信).
    static func readChineseBundleName(for appURL: URL) -> String? {
        let resources = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let preferredLocales = ["zh_CN", "zh-Hans", "zh_Hans", "zh-Hans-CN", "zh"]

        // 1. Check compiled InfoPlist.loctable (macOS 13+ system & Apple apps).
        let loctableURL = resources.appendingPathComponent("InfoPlist.loctable")
        if let table = NSDictionary(contentsOf: loctableURL) {
            for locale in preferredLocales {
                if let sub = table[locale] as? NSDictionary,
                   let name = (sub["CFBundleDisplayName"] as? String) ?? (sub["CFBundleName"] as? String),
                   !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return name.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        // 2. Check *.lproj/InfoPlist.strings (third-party apps).
        for locale in preferredLocales {
            let stringsURL = resources
                .appendingPathComponent("\(locale).lproj", isDirectory: true)
                .appendingPathComponent("InfoPlist.strings")
            if let dict = NSDictionary(contentsOf: stringsURL),
               let name = (dict["CFBundleDisplayName"] as? String) ?? (dict["CFBundleName"] as? String),
               !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    /// Extracts English (`en` / `Base`) bundle display name even when macOS system locale is Chinese.
    static func readEnglishBundleName(for appURL: URL) -> String? {
        let resources = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let enLocales = ["en", "en_US", "en-US", "Base"]

        let loctableURL = resources.appendingPathComponent("InfoPlist.loctable")
        if let table = NSDictionary(contentsOf: loctableURL) {
            for locale in enLocales {
                if let sub = table[locale] as? NSDictionary,
                   let name = (sub["CFBundleDisplayName"] as? String) ?? (sub["CFBundleName"] as? String),
                   !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return name.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        for locale in enLocales {
            let stringsURL = resources
                .appendingPathComponent("\(locale).lproj", isDirectory: true)
                .appendingPathComponent("InfoPlist.strings")
            if let dict = NSDictionary(contentsOf: stringsURL),
               let name = (dict["CFBundleDisplayName"] as? String) ?? (dict["CFBundleName"] as? String),
               !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if let bundle = Bundle(url: appURL) {
            let raw = (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
                ?? (bundle.infoDictionary?["CFBundleName"] as? String)
            if let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }

    private static var prefersChineseLocale: Bool {
        !L10n.isEnglish
    }

    @discardableResult
    static func scan() -> [InstalledApp] {
        let files = FileManager.default
        let preferZh = prefersChineseLocale
        let roots = [
            "/Applications",
            "/System/Applications",
            "/System/Cryptexes/App/System/Applications",
            files.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        ]
        var apps: [String: InstalledApp] = [:]

        func registerApp(at url: URL) {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, apps[id] == nil else { return }
            let rawDisplay = files.displayName(atPath: url.path)
            let systemName = rawDisplay.hasSuffix(".app") ? String(rawDisplay.dropLast(4)) : rawDisplay
            let fileStem = url.deletingPathExtension().lastPathComponent
            let zhName = readChineseBundleName(for: url)
            let enName = readEnglishBundleName(for: url)
            let infoDisplay = bundle.infoDictionary?["CFBundleDisplayName"] as? String
            let infoName = bundle.infoDictionary?["CFBundleName"] as? String
            let localizedDisplay = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            let localizedName = bundle.localizedInfoDictionary?["CFBundleName"] as? String

            let primary: String
            if preferZh, let zhName, !zhName.isEmpty {
                primary = zhName
            } else if !preferZh, let enName, !enName.isEmpty {
                primary = enName
            } else if !preferZh, !fileStem.isEmpty {
                primary = fileStem
            } else if !systemName.isEmpty {
                primary = systemName
            } else {
                primary = zhName ?? enName ?? localizedDisplay ?? localizedName ?? infoDisplay ?? infoName ?? fileStem
            }

            let secondaryCandidates = preferZh
                ? [enName, fileStem, infoDisplay, infoName, localizedDisplay, localizedName]
                : [zhName, fileStem, infoDisplay, infoName]
            let candidateSecondary = secondaryCandidates
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty && $0.caseInsensitiveCompare(primary) != .orderedSame }

            var aliasSet: [String] = []
            for raw in [zhName, enName, systemName, fileStem, infoDisplay, infoName, localizedDisplay, localizedName] {
                if let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !s.isEmpty,
                   s.caseInsensitiveCompare(primary) != .orderedSame,
                   !aliasSet.contains(where: { $0.caseInsensitiveCompare(s) == .orderedSame }) {
                    aliasSet.append(s)
                }
            }
            aliasSet.append(contentsOf: pinyinAliases(for: primary))
            if let zhName, zhName != primary {
                aliasSet.append(contentsOf: pinyinAliases(for: zhName))
            }

            apps[id] = InstalledApp(
                entry: DockEntry(bundleID: id, path: url.path),
                name: primary,
                secondaryName: candidateSecondary,
                aliases: aliasSet
            )
        }

        for root in roots {
            guard let urls = files.enumerator(
                at: URL(fileURLWithPath: root, isDirectory: true),
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in urls where url.pathExtension.lowercased() == "app" {
                urls.skipDescendants()
                registerApp(at: url)
            }
        }

        // Also include Finder from CoreServices so users can re-add it if removed.
        let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: true)
        if files.fileExists(atPath: finderURL.path) {
            registerApp(at: finderURL)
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
