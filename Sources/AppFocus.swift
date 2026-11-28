import Cocoa

/// Focus helpers for an `.accessory` app whose dock lives in a non-activating panel.
///
/// Since macOS 14, `NSApp.activate()` is *cooperative*: it only succeeds if the current
/// frontmost app yields. A click inside our non-activating panel does not make the frontmost
/// app yield, so cooperative activation is often ignored or delayed — the Settings window would
/// open behind other windows or appear only after a noticeable lag. We therefore request
/// activation explicitly (same behaviour as pre-14 systems).
enum AppFocus {
    private static var auxiliaryActivationObserver: NSObjectProtocol?
    private static var auxiliaryCleanupWork: DispatchWorkItem?

    /// The frontmost app if it is not RightSideDock itself (to hand focus back later).
    static func frontmostOtherApp() -> NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        return front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
    }

    /// Activates RightSideDock immediately and allows all its standard windows (e.g. Settings)
    /// to come forward normally.
    static func activateSelf() {
        cancelPendingAuxiliaryOrderRestore()
        // Called through a protocol so the (still functional) pre-14 API doesn't emit a
        // deprecation warning on every build.
        (NSApp as LegacyActivation).activate(ignoringOtherApps: true)
    }

    /// Activates RightSideDock for an auxiliary Dock UI (such as the `⋯` or Folder popover)
    /// while keeping any open background normal-level windows (such as Settings) at their exact
    /// z-order behind other apps' windows instead of yanking them forward with the popover.
    static func activateForAuxiliaryUI() {
        cancelPendingAuxiliaryOrderRestore()
        guard frontmostOtherApp() != nil else {
            (NSApp as LegacyActivation).activate(ignoringOtherApps: true)
            return
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let bgWindows = NSApp.windows.filter {
            $0.isVisible && !$0.isMiniaturized && $0.level == .normal
        }
        var pinnedBehind: [(window: NSWindow, aboveWindowNumber: Int)] = []
        if !bgWindows.isEmpty {
            let normalStack = snapshotNormalLayerWindows()
            for win in bgWindows where win.windowNumber > 0 {
                if let aboveID = windowNumberImmediatelyAbove(
                    targetWindowNumber: win.windowNumber,
                    ownPID: myPID,
                    inNormalLayerWindows: normalStack
                ) {
                    pinnedBehind.append((win, aboveID))
                }
            }
        }

        (NSApp as LegacyActivation).activate(ignoringOtherApps: true)

        guard !pinnedBehind.isEmpty else { return }
        let applyOrderRestore = {
            for item in pinnedBehind where item.window.isVisible {
                item.window.order(.below, relativeTo: item.aboveWindowNumber)
            }
            // If a non-normal popover/panel window can take key status, keep key focus there.
            if let auxKey = NSApp.windows.first(where: {
                $0.isVisible && $0.level != .normal && $0.canBecomeKey
            }), !auxKey.isKeyWindow {
                auxKey.makeKey()
            }
        }
        applyOrderRestore()

        auxiliaryActivationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: NSApp,
            queue: .main
        ) { _ in
            cancelPendingAuxiliaryOrderRestore()
            applyOrderRestore()
        }
        let cleanup = DispatchWorkItem {
            cancelPendingAuxiliaryOrderRestore()
            applyOrderRestore()
        }
        auxiliaryCleanupWork = cleanup
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: cleanup)
    }

    /// Pure z-order helper: given front-to-back normal-layer windows `(windowNumber, ownerPID)`,
    /// returns the window number of the nearest window owned by another process immediately above
    /// `targetWindowNumber`, or `nil` if `targetWindowNumber` is already in front of all other apps.
    static func windowNumberImmediatelyAbove(
        targetWindowNumber: Int,
        ownPID: pid_t,
        inNormalLayerWindows frontToBack: [(windowNumber: Int, ownerPID: pid_t)]
    ) -> Int? {
        guard let myIndex = frontToBack.firstIndex(where: { $0.windowNumber == targetWindowNumber }),
              myIndex > 0 else {
            return nil
        }
        for idx in stride(from: myIndex - 1, through: 0, by: -1) {
            if frontToBack[idx].ownerPID != ownPID {
                return frontToBack[idx].windowNumber
            }
        }
        return nil
    }

    private static func snapshotNormalLayerWindows() -> [(windowNumber: Int, ownerPID: pid_t)] {
        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }
        var result: [(Int, pid_t)] = []
        for info in infoList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let winNum = info[kCGWindowNumber as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t else {
                continue
            }
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.01 else { continue }
            if let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
               let rect = CGRect(dictionaryRepresentation: boundsDict),
               (rect.width < 20 || rect.height < 20) {
                continue
            }
            result.append((winNum, pid))
        }
        return result
    }

    private static func cancelPendingAuxiliaryOrderRestore() {
        auxiliaryCleanupWork?.cancel()
        auxiliaryCleanupWork = nil
        if let obs = auxiliaryActivationObserver {
            NotificationCenter.default.removeObserver(obs)
            auxiliaryActivationObserver = nil
        }
    }

    /// Returns focus to `app` if RightSideDock is still the active app.
    static func restore(to app: NSRunningApplication?) {
        guard NSApp.isActive, let app, !app.isTerminated else { return }
        app.activate()
    }
}

private protocol LegacyActivation {
    func activate(ignoringOtherApps flag: Bool)
}

extension NSApplication: LegacyActivation {}
