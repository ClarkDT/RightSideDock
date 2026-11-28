import Cocoa

/// Focus helpers for an `.accessory` app whose dock lives in a non-activating panel.
///
/// Since macOS 14, `NSApp.activate()` is *cooperative*: it only succeeds if the current
/// frontmost app yields. A click inside our non-activating panel does not make the frontmost
/// app yield, so cooperative activation is often ignored or delayed — the Settings window would
/// open behind other windows or appear only after a noticeable lag. We therefore request
/// activation explicitly (same behaviour as pre-14 systems).
enum AppFocus {
    /// The frontmost app if it is not RightSideDock itself (to hand focus back later).
    static func frontmostOtherApp() -> NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        return front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
    }

    /// Activates RightSideDock immediately so its windows / popovers receive keyboard input.
    static func activateSelf() {
        // Called through a protocol so the (still functional) pre-14 API doesn't emit a
        // deprecation warning on every build.
        (NSApp as LegacyActivation).activate(ignoringOtherApps: true)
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
