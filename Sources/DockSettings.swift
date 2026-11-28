import Cocoa
import Carbon.HIToolbox

enum DockEdge: String, Codable, CaseIterable {
    case right
    case left

    var title: String {
        switch self {
        case .right: return tr("屏幕右侧", "Right Edge")
        case .left: return tr("屏幕左侧", "Left Edge")
        }
    }
}

enum DockVerticalAlignment: String, Codable, CaseIterable {
    case top
    case center
    case bottom

    var title: String {
        switch self {
        case .top: return tr("偏上", "Top")
        case .center: return tr("垂直居中", "Center")
        case .bottom: return tr("偏下", "Bottom")
        }
    }
}

enum DockScreenMode: Codable, Equatable {
    case primary
    case mouse
    case specific(displayID: UInt32, name: String)

    private enum CodingKeys: String, CodingKey {
        case type, displayID, name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "mouse":
            self = .mouse
        case "specific":
            let id = try c.decode(UInt32.self, forKey: .displayID)
            let name = try c.decodeIfPresent(String.self, forKey: .name) ?? tr("显示器", "Display")
            self = .specific(displayID: id, name: name)
        default:
            self = .primary
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .primary:
            try c.encode("primary", forKey: .type)
        case .mouse:
            try c.encode("mouse", forKey: .type)
        case let .specific(displayID, name):
            try c.encode("specific", forKey: .type)
            try c.encode(displayID, forKey: .displayID)
            try c.encode(name, forKey: .name)
        }
    }
}

/// Carbon-compatible global shortcut binding (requires at least one modifier key).
struct HotkeyBinding: Codable, Equatable {
    var keyCode: UInt32
    /// Carbon modifier mask (`cmdKey`, `optionKey`, `controlKey`, `shiftKey`).
    var carbonModifiers: UInt32

    /// Default non-conflicting shortcut: Control + Option + D (`⌃⌥D`).
    static let defaultToggle = HotkeyBinding(
        keyCode: UInt32(kVK_ANSI_D),
        carbonModifiers: UInt32(controlKey | optionKey)
    )

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        return mask
    }

    var displayString: String {
        var parts = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts += "⌘" }
        parts += Self.keyName(for: keyCode)
        return parts
    }

    static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        case kVK_ANSI_Grave: return "`"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key\(keyCode)"
        }
    }
}

/// User-configurable appearance, positioning, auto-hide, and interaction settings.
/// Defaults match the Stage A visual contract (38pt icon, 11pt spacing, 16pt margin, 1.22x hover).
struct DockSettings: Equatable {
    static let settingsKey = "DockSettings"
    static let legacyAutoHideKey = "DockAutoHide"

    var language: AppLanguage = .system

    var iconSize: CGFloat = 38
    var iconSpacing: CGFloat = 11
    var edgeMargin: CGFloat = 16
    var hoverScale: CGFloat = 1.22

    var edge: DockEdge = .right
    var verticalAlignment: DockVerticalAlignment = .center
    var screenMode: DockScreenMode = .primary

    var autoHide: Bool = false
    var collapseDelay: TimeInterval = 0.35
    var animationDuration: TimeInterval = 0.18
    var edgeTriggerWidth: CGFloat = 6

    var clickActiveToHide: Bool = true
    var hotkey: HotkeyBinding? = .defaultToggle

    // MARK: Derived layout metrics

    static let outerShadowPadding: CGFloat = 14

    var buttonSize: CGFloat { round(iconSize + 2) }
    var dockVisualWidth: CGFloat { max(52, round(iconSize + 22)) }
    var panelWidth: CGFloat { dockVisualWidth + Self.outerShadowPadding * 2 }

    func openFrame(visibleFrame visible: NSRect, height: CGFloat) -> NSRect {
        let pad = Self.outerShadowPadding
        let width = panelWidth
        let visualWidth = dockVisualWidth

        let x: CGFloat
        switch edge {
        case .right:
            x = visible.maxX - edgeMargin - visualWidth - pad
        case .left:
            x = visible.minX + edgeMargin - pad
        }

        let y: CGFloat
        let verticalBreathing = max(8, 24 - pad)
        switch verticalAlignment {
        case .center:
            y = visible.midY - height / 2
        case .top:
            y = visible.maxY - height - verticalBreathing
        case .bottom:
            y = visible.minY + verticalBreathing
        }

        let clampedY = min(max(y, visible.minY - pad), max(visible.minY - pad, visible.maxY - height + pad))
        return NSRect(x: round(x), y: round(clampedY), width: width, height: height)
    }

    func collapsedOriginX(visibleFrame visible: NSRect) -> CGFloat {
        let pad = Self.outerShadowPadding
        switch edge {
        case .right:
            return visible.maxX - pad
        case .left:
            return visible.minX - dockVisualWidth - pad
        }
    }

    /// Determines which screen edge (left/right) and vertical alignment (top/center/bottom)
    /// a dragged Dock should snap to, using `referencePoint` (by default the Dock bar's center).
    static func snappedPosition(
        for referencePoint: NSPoint,
        in visibleFrame: NSRect
    ) -> (edge: DockEdge, alignment: DockVerticalAlignment) {
        let edge: DockEdge = referencePoint.x < visibleFrame.midX ? .left : .right
        let third = visibleFrame.height / 3.0
        let alignment: DockVerticalAlignment
        if referencePoint.y >= visibleFrame.maxY - third {
            alignment = .top
        } else if referencePoint.y <= visibleFrame.minY + third {
            alignment = .bottom
        } else {
            alignment = .center
        }
        return (edge, alignment)
    }

    /// Snaps based on the midpoint of the entire Dock bar (`barFrame.midX`, `barFrame.midY`),
    /// so grabbing the top handle vs. bottom area produces consistent, predictable snapping.
    static func snappedPosition(
        forBarFrame barFrame: NSRect,
        in visibleFrame: NSRect
    ) -> (edge: DockEdge, alignment: DockVerticalAlignment) {
        snappedPosition(for: NSPoint(x: barFrame.midX, y: barFrame.midY), in: visibleFrame)
    }

    /// Returns the index of the screen containing `point`, or the nearest screen if the bar's
    /// midpoint was dragged slightly past an outer screen boundary.
    static func closestScreenIndex(for point: NSPoint, screenFrames: [NSRect]) -> Int? {
        guard !screenFrames.isEmpty else { return nil }
        if let hit = screenFrames.firstIndex(where: { NSMouseInRect(point, $0, false) }) {
            return hit
        }
        return screenFrames.enumerated().min { lhs, rhs in
            squaredDistance(from: point, to: lhs.element) < squaredDistance(from: point, to: rhs.element)
        }?.offset
    }

    private static func squaredDistance(from point: NSPoint, to rect: NSRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }

    mutating func clamp() {
        iconSize = min(max(round(iconSize), 28), 56)
        iconSpacing = min(max(round(iconSpacing), 4), 18)
        edgeMargin = min(max(round(edgeMargin), 4), 40)
        hoverScale = min(max((hoverScale * 100).rounded() / 100, 1.0), 1.45)
        collapseDelay = min(max((collapseDelay * 100).rounded() / 100, 0.05), 2.0)
        animationDuration = min(max((animationDuration * 100).rounded() / 100, 0.05), 0.60)
        edgeTriggerWidth = min(max(round(edgeTriggerWidth), 2), 24)
        if let hk = hotkey, hk.carbonModifiers == 0 {
            hotkey = nil
        }
    }

    func clamped() -> DockSettings {
        var copy = self
        copy.clamp()
        return copy
    }

    static func load(from defaults: UserDefaults = DockStore.defaults) -> DockSettings {
        if let data = defaults.data(forKey: settingsKey),
           var decoded = try? PropertyListDecoder().decode(DockSettings.self, from: data) {
            decoded.clamp()
            L10n.preference = decoded.language
            return decoded
        }
        var initial = DockSettings()
        if defaults.object(forKey: legacyAutoHideKey) != nil {
            initial.autoHide = defaults.bool(forKey: legacyAutoHideKey)
        }
        L10n.preference = initial.language
        return initial
    }

    func save(to defaults: UserDefaults = DockStore.defaults) {
        let normalized = clamped()
        do {
            let data = try PropertyListEncoder().encode(normalized)
            defaults.set(data, forKey: Self.settingsKey)
            // Keep legacy key synced so older builds or external inspection still see DockAutoHide.
            defaults.set(normalized.autoHide, forKey: Self.legacyAutoHideKey)
        } catch {
            NSLog("RightSideDock: failed to save settings: %@", error.localizedDescription)
        }
    }
}

extension DockSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case language
        case iconSize, iconSpacing, edgeMargin, hoverScale
        case edge, verticalAlignment, screenMode
        case autoHide, collapseDelay, animationDuration, edgeTriggerWidth
        case clickActiveToHide, hotkey
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = DockSettings()
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? def.language
        iconSize = try c.decodeIfPresent(CGFloat.self, forKey: .iconSize) ?? def.iconSize
        iconSpacing = try c.decodeIfPresent(CGFloat.self, forKey: .iconSpacing) ?? def.iconSpacing
        edgeMargin = try c.decodeIfPresent(CGFloat.self, forKey: .edgeMargin) ?? def.edgeMargin
        hoverScale = try c.decodeIfPresent(CGFloat.self, forKey: .hoverScale) ?? def.hoverScale
        edge = try c.decodeIfPresent(DockEdge.self, forKey: .edge) ?? def.edge
        verticalAlignment = try c.decodeIfPresent(DockVerticalAlignment.self, forKey: .verticalAlignment) ?? def.verticalAlignment
        screenMode = try c.decodeIfPresent(DockScreenMode.self, forKey: .screenMode) ?? def.screenMode
        autoHide = try c.decodeIfPresent(Bool.self, forKey: .autoHide) ?? def.autoHide
        collapseDelay = try c.decodeIfPresent(TimeInterval.self, forKey: .collapseDelay) ?? def.collapseDelay
        animationDuration = try c.decodeIfPresent(TimeInterval.self, forKey: .animationDuration) ?? def.animationDuration
        edgeTriggerWidth = try c.decodeIfPresent(CGFloat.self, forKey: .edgeTriggerWidth) ?? def.edgeTriggerWidth
        clickActiveToHide = try c.decodeIfPresent(Bool.self, forKey: .clickActiveToHide) ?? def.clickActiveToHide
        if c.contains(.hotkey) {
            hotkey = try c.decodeIfPresent(HotkeyBinding.self, forKey: .hotkey)
        } else {
            hotkey = def.hotkey
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(language, forKey: .language)
        try c.encode(iconSize, forKey: .iconSize)
        try c.encode(iconSpacing, forKey: .iconSpacing)
        try c.encode(edgeMargin, forKey: .edgeMargin)
        try c.encode(hoverScale, forKey: .hoverScale)
        try c.encode(edge, forKey: .edge)
        try c.encode(verticalAlignment, forKey: .verticalAlignment)
        try c.encode(screenMode, forKey: .screenMode)
        try c.encode(autoHide, forKey: .autoHide)
        try c.encode(collapseDelay, forKey: .collapseDelay)
        try c.encode(animationDuration, forKey: .animationDuration)
        try c.encode(edgeTriggerWidth, forKey: .edgeTriggerWidth)
        try c.encode(clickActiveToHide, forKey: .clickActiveToHide)
        try c.encode(hotkey, forKey: .hotkey)
    }
}

let appDefaultVersion = "1.3.0"

/// Portable JSON backup containing both the pinned items and all Dock settings.
struct DockBackup: Codable, Equatable {
    var schemaVersion: Int = 1
    var appVersion: String
    var exportedAt: String
    var entries: [DockEntry]
    var settings: DockSettings

    static func make(entries: [DockEntry], settings: DockSettings) -> DockBackup {
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? appDefaultVersion
        let formatter = ISO8601DateFormatter()
        return DockBackup(
            schemaVersion: 1,
            appVersion: version,
            exportedAt: formatter.string(from: Date()),
            entries: entries,
            settings: settings.clamped()
        )
    }

    func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func decodeJSON(_ data: Data) throws -> DockBackup {
        var backup = try JSONDecoder().decode(DockBackup.self, from: data)
        backup.settings.clamp()
        return backup
    }
}

extension NSScreen {
    var displayID: UInt32? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
