import Cocoa
import ApplicationServices

/// Tracks drags initiated from macOS's native `Dock.app` (`com.apple.dock`).
///
/// Why this is needed: dragging a top-level app tile out of the native macOS Dock uses
/// Dock's private `dragToTrashOnlyFlavor` rather than a standard `public.file-url` pasteboard
/// drag, so normal `NSDraggingDestination` callbacks never fire. By inspecting the clicked
/// `AXDockItem` on `leftMouseDown` and tracking the cursor until `leftMouseUp`, RightSideDock
/// can catch items dragged straight out of the main Dock ("move from main Dock to side Dock").
final class SystemDockDragMonitor {
    enum Session {
        case resolved(DockEntry, start: NSPoint)
        case needsPermission(start: NSPoint)
    }

    private static let syntheticEventTag: Int64 = 0x5253_444B // 'RSDK'

    private var mouseDownMonitor: Any?
    private var globalDragMonitor: Any?
    private var localDragMonitor: Any?
    private var eventTap: CFMachPort?
    private var eventTapSource: CFRunLoopSource?
    private var session: Session?
    private var didCrossThreshold = false

    /// Returns `true` if `screenPoint` is inside RightSideDock's own panel (so we ignore it on mouseDown).
    var isPointInsideOwnPanel: ((NSPoint) -> Bool)?
    /// Returns `true` if `screenPoint` is a valid drop target on RightSideDock (used to cancel main Dock removal).
    var shouldAcceptDropAtPoint: ((NSPoint) -> Bool)?
    /// Fired during an active drag (`entry` is `nil` when Accessibility permission is not yet granted).
    var onDragMoved: ((NSPoint, DockEntry?) -> Void)?
    /// Fired when the mouse button is released at `screenPoint`.
    var onDragEnded: ((NSPoint, Session, Bool) -> Void)?

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        guard mouseDownMonitor == nil else { return }
        // Idle cost is near-zero: we only listen to mouse-down events, never mouse-moved.
        mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            self?.handleMouseDown()
        }
    }

    func stop() {
        endTrackingSession()
        if let mouseDownMonitor {
            NSEvent.removeMonitor(mouseDownMonitor)
            self.mouseDownMonitor = nil
        }
    }

    deinit {
        stop()
    }

    // MARK: Coordinate & Screen Geometry Helpers (Pure, Testable)

    /// Converts an AppKit global screen point (bottom-left origin on primary screen)
    /// into a Quartz / Accessibility global point (top-left origin on primary screen).
    static func quartzPoint(fromAppKit point: NSPoint, primaryScreenHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenHeight - point.y)
    }

    /// Fast pre-filter: returns `true` only if `point` is near the bottom, left, or right edge
    /// of at least one screen (where the macOS Dock can reside), avoiding AX queries on normal window clicks.
    static func isInSystemDockBand(
        _ point: NSPoint,
        screens: [(frame: NSRect, visibleFrame: NSRect)],
        bandThickness: CGFloat = 140
    ) -> Bool {
        for screen in screens {
            let f = screen.frame
            guard f.insetBy(dx: -4, dy: -4).contains(point) else { continue }
            // Outside visibleFrame (non-autohide Dock reserve) but not in the top menu bar strip:
            let menuBarFloor = screen.visibleFrame.maxY
            if !screen.visibleFrame.contains(point) && point.y < menuBarFloor {
                return true
            }
            // Or within `bandThickness` of bottom / left / right edge (covers auto-hidden Dock):
            if point.y - f.minY <= bandThickness
                || point.x - f.minX <= bandThickness
                || f.maxX - point.x <= bandThickness {
                return true
            }
        }
        return false
    }

    /// Converts an `AXDockItem`'s URL + optional subrole/title into a `DockEntry`.
    static func entryFromDockItem(url: URL, subrole: String?, title: String?) -> DockEntry? {
        if let subrole, ["AXTrashDockItem", "AXSeparatorDockItem"].contains(subrole) {
            return nil
        }
        if url.isFileURL {
            let standardized = url.standardizedFileURL
            let path = standardized.path
            if standardized.pathExtension.lowercased() == "app" {
                guard let bundleID = Bundle(url: standardized)?.bundleIdentifier else { return nil }
                return DockEntry(bundleID: bundleID, path: path)
            }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir),
               isDir.boolValue,
               !NSWorkspace.shared.isFilePackage(atPath: path) {
                return DockEntry.folder(path: path)
            }
            return nil
        }
        if let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            return DockEntry.webURL(url.absoluteString, title: title)
        }
        return nil
    }

    // MARK: Event Handling

    private func handleMouseDown() {
        endTrackingSession()
        let startPoint = NSEvent.mouseLocation
        if isPointInsideOwnPanel?(startPoint) == true { return }

        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.height else { return }
        let geometries = screens.map { ($0.frame, $0.visibleFrame) }
        guard Self.isInSystemDockBand(startPoint, screens: geometries) else { return }

        let qPoint = Self.quartzPoint(fromAppKit: startPoint, primaryScreenHeight: primaryHeight)

        if Self.isAccessibilityTrusted {
            guard let entry = Self.resolveDockItemAtQuartzPoint(qPoint) else { return }
            beginTrackingSession(.resolved(entry, start: startPoint))
        } else {
            guard Self.isQuartzPointInsideDockBarWindow(qPoint) else { return }
            beginTrackingSession(.needsPermission(start: startPoint))
        }
    }

    private func beginTrackingSession(_ newSession: Session) {
        session = newSession
        didCrossThreshold = false
        let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
        globalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleDragOrUp(type: event.type)
        }
        localDragMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleDragOrUp(type: event.type)
            return event
        }
        if case .resolved = newSession, Self.isAccessibilityTrusted {
            installTemporaryMouseUpTap()
        }
    }

    /// Installs a short-lived active event tap for the duration of this single Dock drag so that
    /// releasing over RightSideDock sends `Escape` to `Dock.app` *before* `leftMouseUp` lands —
    /// keeping the original icon intact in the native main Dock instead of removing it.
    private func installTemporaryMouseUpTap() {
        guard eventTap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
        let selfPtr = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo -> Unmanaged<CGEvent>? in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<SystemDockDragMonitor>.fromOpaque(userInfo).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = monitor.eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                if type == .leftMouseUp {
                    if event.getIntegerValueField(.eventSourceUserData) == SystemDockDragMonitor.syntheticEventTag {
                        return Unmanaged.passUnretained(event)
                    }
                    if monitor.interceptDropMouseUp(cgLocation: event.location) {
                        return nil // Suppress raw mouseUp until Escape cancels Dock.app's delete!
                    }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: selfPtr
        ) else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        eventTapSource = source
    }

    private func interceptDropMouseUp(cgLocation: CGPoint) -> Bool {
        guard let currentSession = session, didCrossThreshold else { return false }
        let point = NSEvent.mouseLocation
        guard shouldAcceptDropAtPoint?(point) == true else { return false }

        endTrackingSession()
        // 1. Send Escape while Dock.app still sees the mouse button held down -> cancels main Dock removal.
        Self.postEscapeKey()
        // 2. Complete the drop on RightSideDock immediately.
        DispatchQueue.main.async { [weak self] in
            self?.onDragEnded?(point, currentSession, true)
        }
        // 3. Deliver clean leftMouseUp 35ms later so system button state resets cleanly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) {
            Self.postSyntheticLeftMouseUp(at: cgLocation)
        }
        return true
    }

    private static func postEscapeKey() {
        guard let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: false) else {
            return
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private static func postSyntheticLeftMouseUp(at cgPoint: CGPoint) {
        guard let src = CGEventSource(stateID: .hidSystemState),
              let up = CGEvent(
                mouseEventSource: src,
                mouseType: .leftMouseUp,
                mouseCursorPosition: cgPoint,
                mouseButton: .left
              ) else {
            return
        }
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
        up.post(tap: .cghidEventTap)
    }

    private func handleDragOrUp(type: NSEvent.EventType) {
        guard let currentSession = session else { return }
        let point = NSEvent.mouseLocation
        let start: NSPoint
        let entry: DockEntry?
        switch currentSession {
        case let .resolved(resolvedEntry, s):
            entry = resolvedEntry
            start = s
        case let .needsPermission(s):
            entry = nil
            start = s
        }

        if !didCrossThreshold, hypot(point.x - start.x, point.y - start.y) >= 8 {
            didCrossThreshold = true
        }

        if type == .leftMouseDragged {
            guard didCrossThreshold else { return }
            onDragMoved?(point, entry)
        } else if type == .leftMouseUp {
            let crossed = didCrossThreshold
            endTrackingSession()
            onDragEnded?(point, currentSession, crossed)
        }
    }

    private func endTrackingSession() {
        session = nil
        didCrossThreshold = false
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let src = eventTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            eventTapSource = nil
        }
        if let globalDragMonitor {
            NSEvent.removeMonitor(globalDragMonitor)
            self.globalDragMonitor = nil
        }
        if let localDragMonitor {
            NSEvent.removeMonitor(localDragMonitor)
            self.localDragMonitor = nil
        }
    }

    // MARK: AXUIElement & WindowServer Inspection

    private static func systemDockPID() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
    }

    private static func resolveDockItemAtQuartzPoint(_ qPoint: CGPoint) -> DockEntry? {
        guard let dockPID = systemDockPID() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide, Float(qPoint.x), Float(qPoint.y), &hit)
        guard err == .success, var current = hit else { return nil }

        var elementPID: pid_t = 0
        guard AXUIElementGetPid(current, &elementPID) == .success, elementPID == dockPID else {
            return nil
        }

        // Climb at most 3 levels in case a child badge/label inside AXDockItem was hit.
        for _ in 0..<4 {
            let role = stringAttribute(kAXRoleAttribute as CFString, of: current)
            let subrole = stringAttribute(kAXSubroleAttribute as CFString, of: current)
            if let url = urlAttribute(kAXURLAttribute as CFString, of: current) {
                let title = stringAttribute(kAXTitleAttribute as CFString, of: current)
                return entryFromDockItem(url: url, subrole: subrole, title: title)
            }
            if role == "AXDockItem", let title = stringAttribute(kAXTitleAttribute as CFString, of: current) {
                // Fallback for running-only Dock tiles if AXURL were ever omitted: match running app by localizedName.
                if subrole == "AXApplicationDockItem",
                   let match = NSWorkspace.shared.runningApplications.first(where: {
                       $0.localizedName == title && $0.bundleURL != nil && $0.bundleIdentifier != nil
                   }),
                   let bID = match.bundleIdentifier, let bURL = match.bundleURL {
                    return DockEntry(bundleID: bID, path: bURL.path)
                }
            }
            var parentRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRef) == .success,
                  let parent = parentRef,
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else {
                break
            }
            current = (parent as! AXUIElement)
        }
        return nil
    }

    private static func stringAttribute(_ attr: CFString, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &value) == .success, let value else { return nil }
        return value as? String
    }

    private static func urlAttribute(_ attr: CFString, of element: AXUIElement) -> URL? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &value) == .success, let value else { return nil }
        if CFGetTypeID(value) == CFURLGetTypeID() {
            return (value as! CFURL) as URL
        }
        if let raw = value as? String {
            return URL(string: raw)
        }
        return nil
    }

    /// Permission-free check using public WindowServer metadata (`kCGWindowOwnerPID`, `kCGWindowLayer`,
    /// `kCGWindowBounds`) to verify a click started on the actual Dock bar window (not the desktop wallpaper).
    private static func isQuartzPointInsideDockBarWindow(_ qPoint: CGPoint) -> Bool {
        guard let dockPID = systemDockPID(),
              let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in infoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == dockPID,
                  let layer = info[kCGWindowLayer as String] as? Int, layer >= 10,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict),
                  rect.contains(qPoint) else {
                continue
            }
            return true
        }
        return false
    }
}

/// Inspects and restores minimized (`⌘M`) windows for target apps so clicking an icon in
/// RightSideDock reliably brings back minimized windows instead of mis-triggering `hide()`.
enum AppWindowHelper {
    /// Permission-free check: returns `true` if `pid` currently has at least one normal-layer
    /// window visible on screen (minimized windows are off-screen and therefore excluded).
    static func hasOnScreenWindow(pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let alpha = info[kCGWindowAlpha as String] as? Double, alpha > 0.01,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict),
                  rect.width >= 40, rect.height >= 40 else {
                continue
            }
            return true
        }
        return false
    }

    /// Returns minimized `AXWindow` elements for `pid` (requires Accessibility permission).
    static func minimizedAXWindows(for pid: pid_t) -> [AXUIElement] {
        guard AXIsProcessTrusted() else { return [] }
        let appElem = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else {
            return []
        }
        return windows.filter { win in
            var minVal: CFTypeRef?
            guard AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &minVal) == .success,
                  let boolNum = minVal as? NSNumber else {
                return false
            }
            return boolNum.boolValue
        }
    }

    /// Unminimizes the first minimized window of `pid` if found. Returns `true` if a window was restored.
    @discardableResult
    static func unminimizeOneWindow(for pid: pid_t) -> Bool {
        guard let first = minimizedAXWindows(for: pid).first else { return false }
        let status = AXUIElementSetAttributeValue(first, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        _ = AXUIElementPerformAction(first, kAXRaiseAction as CFString)
        return status == .success
    }

    /// Unminimizes all minimized windows of `pid`.
    static func unminimizeAllWindows(for pid: pid_t) {
        for win in minimizedAXWindows(for: pid) {
            _ = AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = AXUIElementPerformAction(win, kAXRaiseAction as CFString)
        }
    }
}
