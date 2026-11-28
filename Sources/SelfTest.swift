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

        // 6. Drag-to-snap positioning math (left/right half & top/center/bottom thirds).
        let snapLeftTop = DockSettings.snappedPosition(for: NSPoint(x: 120, y: 820), in: mockVisible)
        check(snapLeftTop.edge == .left && snapLeftTop.alignment == .top,
              "snappedPosition maps upper-left point to (.left, .top)")
        let snapRightCenter = DockSettings.snappedPosition(for: NSPoint(x: 1200, y: 460), in: mockVisible)
        check(snapRightCenter.edge == .right && snapRightCenter.alignment == .center,
              "snappedPosition maps middle-right point to (.right, .center)")
        let snapLeftBottom = DockSettings.snappedPosition(for: NSPoint(x: 719, y: 120), in: mockVisible)
        check(snapLeftBottom.edge == .left && snapLeftBottom.alignment == .bottom,
              "snappedPosition maps lower-left point near midline to (.left, .bottom)")
        let snapRightExactMid = DockSettings.snappedPosition(for: NSPoint(x: 720, y: 460), in: mockVisible)
        check(snapRightExactMid.edge == .right && snapRightExactMid.alignment == .center,
              "snappedPosition maps exact horizontal midpoint to .right")

        // Tall bar grabbed near its top: top of bar is at y=660 (upper third), but bar midpoint is y=460 (.center).
        let centeredTallBar = NSRect(x: 40, y: 260, width: 88, height: 400)
        let snapByBarMid = DockSettings.snappedPosition(forBarFrame: centeredTallBar, in: mockVisible)
        check(snapByBarMid.edge == .left && snapByBarMid.alignment == .center,
              "snappedPosition(forBarFrame:) uses bar midpoint rather than top/cursor position")

        let dualScreens = [NSRect(x: 0, y: 0, width: 1440, height: 900),
                           NSRect(x: 1440, y: 0, width: 1920, height: 1080)]
        check(DockSettings.closestScreenIndex(for: NSPoint(x: 3370, y: 500), screenFrames: dualScreens) == 1,
              "closestScreenIndex picks nearest screen when bar midpoint slightly overshoots outer edge")

        // 7. One-shot collapse deadline exposure on DockVisibility.
        var vd = DockVisibility()
        _ = step(&vd, inZone: true, at: 10)
        check(vd.pendingCollapseTime == nil, "pendingCollapseTime is nil while pointer is in zone")
        _ = step(&vd, delay: 0.4, inZone: false, at: 11)
        check(vd.pendingCollapseTime == 11.4, "pendingCollapseTime exposes exact collapse deadline on exit")

        // 8. InstalledApp scan cache lifecycle.
        InstalledApp.invalidateCache()
        check(InstalledApp.cached == nil, "InstalledApp.invalidateCache clears cached list")
        let scanned = InstalledApp.scan()
        check(!scanned.isEmpty && InstalledApp.cached?.count == scanned.count,
              "InstalledApp.scan populates in-memory cache")

        // 9. System Main Dock drag helpers & DockStore.insertOrMove.
        let qp = SystemDockDragMonitor.quartzPoint(fromAppKit: NSPoint(x: 320, y: 40), primaryScreenHeight: 900)
        check(qp.x == 320 && qp.y == 860, "quartzPoint flips AppKit Y against primary screen height")

        let mockScreenGeo = [(frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
                              visibleFrame: NSRect(x: 0, y: 70, width: 1440, height: 805))]
        check(SystemDockDragMonitor.isInSystemDockBand(NSPoint(x: 720, y: 30), screens: mockScreenGeo),
              "isInSystemDockBand accepts bottom Dock region")
        check(!SystemDockDragMonitor.isInSystemDockBand(NSPoint(x: 720, y: 450), screens: mockScreenGeo),
              "isInSystemDockBand ignores normal window clicks in screen center")

        let finderDockItem = SystemDockDragMonitor.entryFromDockItem(
            url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
            subrole: "AXApplicationDockItem",
            title: "Finder"
        )
        check(finderDockItem?.bundleID == "com.apple.finder" && finderDockItem?.kind == .app,
              "entryFromDockItem resolves .app AXDockItem")
        let folderDockItem = SystemDockDragMonitor.entryFromDockItem(
            url: URL(fileURLWithPath: "/tmp"),
            subrole: "AXFolderDockItem",
            title: "tmp"
        )
        check(folderDockItem?.id == "folder:/tmp", "entryFromDockItem resolves folder AXDockItem")
        let trashDockItem = SystemDockDragMonitor.entryFromDockItem(
            url: URL(fileURLWithPath: "/Users/Shared"),
            subrole: "AXTrashDockItem",
            title: "Trash"
        )
        check(trashDockItem == nil, "entryFromDockItem ignores Trash & Separator Dock tiles")

        let moveStore = DockStore(defaults: defaults)
        moveStore.replaceAll(with: [
            DockEntry(bundleID: "m.1"),
            DockEntry(bundleID: "m.2"),
            DockEntry(bundleID: "m.3")
        ])
        moveStore.insertOrMove(DockEntry(bundleID: "m.1"), at: 3)
        check(moveStore.entries.map(\.id) == ["m.2", "m.3", "m.1"],
              "insertOrMove relocates already-pinned item without duplication")
        moveStore.insertOrMove(DockEntry(bundleID: "m.new"), at: 1)
        check(moveStore.entries.map(\.id) == ["m.2", "m.new", "m.3", "m.1"],
              "insertOrMove inserts new item at exact target slot")

        if FileManager.default.fileExists(atPath: "RightSideDock.app") {
            check(AccessibilityGuideWindowController.resolveAppBundleURL()?.pathExtension == "app",
                  "AccessibilityGuideWindowController locates RightSideDock.app bundle for drag-in")
        }

        // 10. Bilingual / Pinyin app search & menu bar template icon.
        let pinyin = InstalledApp.pinyinAliases(for: "终端")
        check(pinyin.contains("zhongduan") && pinyin.contains("zd"),
              "InstalledApp.pinyinAliases generates full pinyin and initials for Chinese names")

        let mockTerminal = InstalledApp(
            entry: DockEntry(bundleID: "com.apple.Terminal", path: "/System/Applications/Utilities/Terminal.app"),
            name: "终端",
            secondaryName: "Terminal",
            aliases: ["Terminal"] + pinyin
        )
        check(mockTerminal.matchRank(for: "终端") == 0
              && mockTerminal.matchRank(for: "Terminal") == 2
              && mockTerminal.matchRank(for: "zd") == 4
              && mockTerminal.matchRank(for: "com.apple.Terminal") == 5,
              "InstalledApp.matchRank matches Chinese, English, Pinyin initials, and Bundle ID with priority")

        InstalledApp.invalidateCache()
        let allApps = InstalledApp.scan()
        let scannedTerminal = allApps.first { $0.entry.bundleID == "com.apple.Terminal" }
        let terminalZh = InstalledApp.readChineseBundleName(for: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
        check(terminalZh == "终端" && scannedTerminal?.matchRank(for: "终端") != nil && scannedTerminal?.matchRank(for: "Terminal") != nil,
              "InstalledApp extracts '终端' from InfoPlist.loctable and matches both '终端' and 'Terminal'")
        let chineseCount = allApps.filter { $0.name.unicodeScalars.contains { !$0.isASCII } }.count
        print("  (indexed \(allApps.count) apps total, \(chineseCount) with localized Chinese names)")

        let rightStatusIcon = StatusBarController.makeTemplateIcon(edge: .right)
        let leftStatusIcon = StatusBarController.makeTemplateIcon(edge: .left)
        check(rightStatusIcon.isTemplate && rightStatusIcon.size == NSSize(width: 18, height: 18)
              && leftStatusIcon.isTemplate && leftStatusIcon.size == NSSize(width: 18, height: 18),
              "StatusBarController renders 18x18 template icons for left and right dock edges")

        if let versionFile = try? String(contentsOfFile: "VERSION", encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) {
            check(versionFile == appDefaultVersion, "VERSION file matches appDefaultVersion (\(versionFile))")
        }

        print(failures == 0 ? "All self-tests passed" : "\(failures) self-test(s) failed")
        return failures == 0
    }
}
