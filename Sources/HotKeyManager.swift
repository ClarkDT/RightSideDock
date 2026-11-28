import Cocoa
import Carbon.HIToolbox

/// Global hotkey manager backed by Carbon's `RegisterEventHotKey` API.
/// Works without Accessibility / Input Monitoring permissions.
final class HotKeyManager {
    private static let hotKeySignature: OSType = 0x5253_444B // 'RSDK'
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private(set) var currentBinding: HotkeyBinding?
    var onTrigger: (() -> Void)?

    init() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, hotKeyID.signature == HotKeyManager.hotKeySignature else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { manager.onTrigger?() }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
    }

    deinit {
        unregister()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    @discardableResult
    func register(_ binding: HotkeyBinding?) -> Bool {
        if currentBinding == binding, (binding == nil || hotKeyRef != nil) {
            return true
        }
        unregister()
        guard let binding, binding.carbonModifiers != 0 else {
            currentBinding = nil
            return true
        }
        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: 1)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            binding.keyCode,
            binding.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRef = ref
            currentBinding = binding
            return true
        }
        NSLog("RightSideDock: RegisterEventHotKey failed with status %d", status)
        currentBinding = nil
        return false
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }
}

/// Interactive shortcut recorder button for Preferences:
/// click to start recording, press modifier+key to bind, Esc to cancel, Delete to clear.
final class ShortcutRecorderButton: NSButton {
    var binding: HotkeyBinding? {
        didSet { updateLabel() }
    }
    var onChange: ((HotkeyBinding?) -> Void)?

    private var isRecording = false {
        didSet { updateLabel() }
    }
    private var keyMonitor: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        target = self
        action = #selector(toggleRecording)
        updateLabel()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        stopRecording()
    }

    @objc private func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        guard !isRecording else { return }
        isRecording = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.isRecording else { return event }
            if Int(event.keyCode) == kVK_Escape {
                self.stopRecording()
                return nil
            }
            if Int(event.keyCode) == kVK_Delete || Int(event.keyCode) == kVK_ForwardDelete {
                self.binding = nil
                self.stopRecording()
                self.onChange?(nil)
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let carbonMods = HotkeyBinding.carbonModifiers(from: flags)
            guard carbonMods != 0 else {
                NSSound.beep()
                return nil
            }
            let newBinding = HotkeyBinding(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            self.binding = newBinding
            self.stopRecording()
            self.onChange?(newBinding)
            return nil
        }
    }

    func stopRecording() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if isRecording {
            isRecording = false
        }
    }

    func refreshLabel() {
        updateLabel()
    }

    private func updateLabel() {
        if isRecording {
            title = tr("请按下组合键（Esc 取消）", "Press shortcut (Esc to cancel)")
        } else if let binding {
            title = binding.displayString
        } else {
            title = tr("未设置（点击录制）", "None (Click to record)")
        }
    }
}
