import Foundation

/// Pure state machine governing when the Dock collapses or expands.
struct DockVisibility {
    private var collapseAfter: TimeInterval?
    private var mousePressHeldDock = false
    /// When auto-hide is enabled, a global hotkey press pins the Dock open until toggled
    /// again or until the pointer enters the Dock (handing control back to pointer tracking).
    private(set) var hotkeyPinned = false
    /// When auto-hide is disabled, the global hotkey can manually hide/show the Dock.
    private(set) var manuallyHidden = false

    /// If non-nil, the `systemUptime` timestamp at which the Dock should collapse.
    var pendingCollapseTime: TimeInterval? { collapseAfter }

    mutating func toggleByHotkey(autoHideEnabled: Bool, currentlyCollapsed: Bool) {
        if autoHideEnabled {
            if currentlyCollapsed {
                hotkeyPinned = true
                collapseAfter = nil
            } else {
                hotkeyPinned = false
                collapseAfter = 0 // Collapse immediately on explicit toggle-off.
            }
        } else {
            manuallyHidden.toggle()
        }
    }

    mutating func dismissHotkeyPin() {
        hotkeyPinned = false
    }

    mutating func shouldCollapse(
        enabled: Bool,
        collapseDelay: TimeInterval = 0.35,
        pointerInZone: Bool,
        interactionOpen: Bool,
        mousePressed: Bool,
        now: TimeInterval
    ) -> Bool {
        if !mousePressed {
            mousePressHeldDock = false
        } else if pointerInZone {
            mousePressHeldDock = true
        }

        if !enabled {
            hotkeyPinned = false
            collapseAfter = nil
            return manuallyHidden && !interactionOpen
        }

        manuallyHidden = false

        if pointerInZone {
            // Once the pointer reaches the Dock, normal auto-hide takes over on exit.
            hotkeyPinned = false
        }

        if pointerInZone || interactionOpen || mousePressHeldDock || hotkeyPinned {
            collapseAfter = nil
            return false
        }

        if let collapseAfter { return now >= collapseAfter }
        collapseAfter = now + max(0.05, collapseDelay)
        return false
    }
}
