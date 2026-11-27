import Cocoa
import Carbon.HIToolbox

// MARK: - Self-test (`RightSideDock --self-test`): logic & serialization checks without UI.
enum SelfTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ ok: Bool, _ name: String) {
            print(ok ? "✓" : "✗", name)
            if !ok { failures += 1 }
        }

        let suite = "RightSideDock.selftest.\(ProcessInfo.processInfo.processIdentifier)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            print("✗ cannot create defaults suite")
            return false
        }
        defer { defaults.removePersistentDomain(forName: suite) }

        // 1. Legacy v1 PropertyList migration (`{ bundleID, path }` without `kind`).
        let legacyDicts: [[String: String]] = [
            ["bundleID": "com.apple.finder", "path": "/System/Library/CoreServices/Finder.app"],
            ["bundleID": "com.example.legacy", "path": "/Applications/LegacyApp.app"]
        ]
        if let legacyData = try? PropertyListSerialization.data(fromPropertyList: legacyDicts, format: .binary, options: 0) {
            defaults.set(legacyData, forKey: DockStore.entriesKey)
            let migrated = DockStore(defaults: defaults)
            check(migrated.entries.count == 2 && migrated.entries.allSatisfy { $0.kind == .app },
                  "v1 PropertyList entries migrate cleanly to .app kind")
            check(migrated.entries.last?.displayName == "LegacyApp",
                  "migrated entry preserves fallback path displayName")
            defaults.removeObject(forKey: DockStore.entriesKey)
        } else {
            check(false, "serialize legacy fixture")
        }

        // 2. First-launch defaults & DockStore CRUD across all 4 entry kinds.
        let store = DockStore(defaults: defaults)
        check(store.entries.contains { $0.bundleID == "com.apple.finder" }, "first launch default list includes Finder")
        check(store.entries.allSatisfy { $0.applicationURL != nil }, "default list only contains installed apps")
        for entry in store.entries { store.remove(entry.id) }
        check(store.entries.isEmpty, "remove clears entries")

        let ids = ["test.a", "test.b", "test.c"]
        check(ids.allSatisfy { store.append(DockEntry(bundleID: $0, path: "/nowhere/\($0).app")) }, "append new app entries")
        check(!store.append(DockEntry(bundleID: "test.a")), "duplicate app append is rejected")
        store.move("test.c", to: 0)
        check(store.entries.map(\.id) == ["test.c", "test.a", "test.b"], "move reorders")
        store.move("test.a", to: 99)
        check(store.entries.map(\.id) == ["test.c", "test.a", "test.b"], "out-of-range move is ignored")

        // Folder, URL, and multiple Divider entries.
        let folder = DockEntry.folder(path: "/tmp/../tmp", title: "临时目录")
        check(folder.id == "folder:/tmp", "folder entry standardizes path")
        check(store.append(folder) && !store.append(DockEntry.folder(path: "/tmp")), "duplicate folder is rejected")
        check(folder.isAvailable, "/tmp folder resolves as available")

        let urlEntry = DockEntry.webURL("github.com/apple/swift", title: "Swift")
        check(urlEntry?.urlString == "https://github.com/apple/swift", "webURL normalizes bare domain to https://")
        check(DockEntry.webURL("javascript:alert(1)") == nil, "webURL rejects unsafe schemes")
        if let urlEntry {
            check(store.append(urlEntry) && !store.append(urlEntry), "duplicate webURL is rejected")
            store.updateTitle(for: urlEntry.id, title: "Swift Repo")
            check(store.entries.first { $0.id == urlEntry.id }?.displayName == "Swift Repo", "updateTitle updates custom label")
        }

        let d1 = DockEntry.divider()
        let d2 = DockEntry.divider()
        check(store.append(d1) && store.insert(d2, at: 1) && d1.id != d2.id, "multiple dividers can coexist")

        store.remove("test.a")
        let reloaded = DockStore(defaults: defaults)
        check(reloaded.entries == store.entries, "mixed entry kinds persist across reload")
        check(DockEntry(bundleID: "test.x", path: "/nowhere/Some App.app").displayName == "Some App",
              "displayName falls back to saved path")
        let finderName = DockEntry(bundleID: "com.apple.finder",
                                   path: "/System/Library/CoreServices/Finder.app").displayName
        check(!finderName.isEmpty && finderName != "com.apple.finder", "displayName resolves installed app")

        // 3. DockSettings legacy migration, clamping, and DockBackup JSON round-trip.
        defaults.set(true, forKey: DockSettings.legacyAutoHideKey)
        let legacySettings = DockSettings.load(from: defaults)
        check(legacySettings.autoHide == true && legacySettings.iconSize == 38 && legacySettings.dockVisualWidth == 60,
              "DockSettings migrates legacy DockAutoHide and preserves Stage A metrics")

        var custom = DockSettings(
            iconSize: 99,
            iconSpacing: 1,
            edgeMargin: 200,
            hoverScale: 2.0,
            edge: .left,
            verticalAlignment: .top,
            screenMode: .mouse,
            autoHide: true,
            collapseDelay: 0.001,
            animationDuration: 9.0,
            edgeTriggerWidth: 0,
            clickActiveToHide: false,
            hotkey: HotkeyBinding(keyCode: UInt32(kVK_ANSI_K), carbonModifiers: 0)
        )
        custom.clamp()
        check(custom.iconSize == 56 && custom.iconSpacing == 4 && custom.edgeMargin == 40
              && custom.hoverScale == 1.45 && custom.collapseDelay == 0.05
              && custom.animationDuration == 0.60 && custom.edgeTriggerWidth == 2
              && custom.hotkey == nil,
              "DockSettings.clamp enforces valid bounds and rejects modifier-less hotkeys")

        custom.hotkey = HotkeyBinding(keyCode: UInt32(kVK_ANSI_D), carbonModifiers: UInt32(controlKey | optionKey))
        check(custom.hotkey?.displayString == "⌃⌥D", "HotkeyBinding formats ⌃⌥D symbol string")
        custom.save(to: defaults)
        check(DockSettings.load(from: defaults) == custom, "DockSettings round-trips through UserDefaults")

        let backup = DockBackup.make(entries: store.entries, settings: custom)
        if let jsonData = try? backup.encodedJSON(),
           let restored = try? DockBackup.decodeJSON(jsonData) {
            check(restored.entries == store.entries && restored.settings == custom,
                  "DockBackup JSON export & import round-trips entries and settings")
        } else {
            check(false, "DockBackup JSON round-trip")
        }

        // 4. DockVisibility state machine (delays, locks, hotkey pin, manual hide).
        func step(_ v: inout DockVisibility, delay: TimeInterval = 0.35, inZone: Bool = false,
                  open: Bool = false, pressed: Bool = false, enabled: Bool = true, at t: TimeInterval) -> Bool {
            v.shouldCollapse(enabled: enabled, collapseDelay: delay, pointerInZone: inZone,
                             interactionOpen: open, mousePressed: pressed, now: t)
        }
        var v = DockVisibility()
        check(!step(&v, enabled: false, at: 0) && !step(&v, enabled: false, at: 10), "auto-hide off never auto-collapses")
        v.toggleByHotkey(autoHideEnabled: false, currentlyCollapsed: false)
        check(step(&v, enabled: false, at: 11), "hotkey can manually hide dock when auto-hide is off")
        check(!step(&v, open: true, enabled: false, at: 12), "open interaction overrides manual hide")
        v.toggleByHotkey(autoHideEnabled: false, currentlyCollapsed: true)
        check(!step(&v, enabled: false, at: 13), "hotkey restores dock when toggled again")

        v = DockVisibility()
        check(!step(&v, delay: 0.5, at: 0) && !step(&v, delay: 0.5, at: 0.4), "collapse respects custom delay")
        check(step(&v, delay: 0.5, at: 0.55), "collapses after custom delay")

        v = DockVisibility()
        _ = step(&v, at: 0)
        _ = step(&v, inZone: true, at: 0.1)
        check(!step(&v, at: 0.4), "re-entering the zone resets the delay")
        check(step(&v, at: 0.8), "then collapses after a fresh delay")

        v = DockVisibility()
        v.toggleByHotkey(autoHideEnabled: true, currentlyCollapsed: true)
        check(!step(&v, at: 0) && !step(&v, at: 5), "hotkey pin holds auto-hide dock open without pointer")
        _ = step(&v, inZone: true, at: 6) // Pointer enters dock, handing control back to pointer tracking
        _ = step(&v, inZone: false, at: 7)
        check(step(&v, inZone: false, at: 7.4), "entering and leaving dock clears hotkey pin cleanly")

        v = DockVisibility()
        check(!step(&v, open: true, at: 0) && !step(&v, open: true, at: 5), "open popover/menu/drag holds the dock")
        v = DockVisibility()
        _ = step(&v, inZone: true, pressed: true, at: 0)
        check(!step(&v, pressed: true, at: 1), "mouse press that began on the dock holds it")
        _ = step(&v, at: 2)
        check(step(&v, at: 2.4), "collapses after release plus delay")

        // 5. Panel geometry math (right/left edge, top/center/bottom alignment, Stage A baseline).
        let mockVisible = NSRect(x: 0, y: 25, width: 1440, height: 875)
        let baseline = DockSettings()
        let baseOpen = baseline.openFrame(visibleFrame: mockVisible, height: 400)
        // Stage A baseline: maxX - 90 = 1350, width = 88, visual maxX = 1350 + 88 - 14 = 1424 = 1440 - 16.
        check(baseOpen.origin.x == 1350 && baseOpen.width == 88,
              "default right-edge openFrame matches Stage A 16pt margin & 60pt visual width")
        check(baseline.collapsedOriginX(visibleFrame: mockVisible) == 1426,
              "default right-edge collapsedOriginX matches Stage A maxX - 14")

        var leftTop = DockSettings()
        leftTop.edge = .left
        leftTop.verticalAlignment = .top
        leftTop.edgeMargin = 20
        let leftOpen = leftTop.openFrame(visibleFrame: mockVisible, height: 300)
        // Left visual minX = open.minX + 14 == 0 + 20 -> open.minX == 6.
        check(leftOpen.origin.x == 6 && leftTop.collapsedOriginX(visibleFrame: mockVisible) == -74,
              "left-edge openFrame & collapsedOriginX mirror right-edge math accurately")
        check(leftOpen.maxY < mockVisible.maxY, "top alignment leaves breathing room below menu bar")

        if let versionFile = try? String(contentsOfFile: "VERSION", encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) {
            check(versionFile == appDefaultVersion, "VERSION file matches appDefaultVersion (\(versionFile))")
        }

        print(failures == 0 ? "All self-tests passed" : "\(failures) self-test(s) failed")
        return failures == 0
    }
}
