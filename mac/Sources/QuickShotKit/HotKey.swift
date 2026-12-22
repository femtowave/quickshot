import Carbon.HIToolbox

struct Shortcut {
    let name: String, keyCode: Int, modifiers: Int

    static let choices = [
        Shortcut(name: "⌥S", keyCode: kVK_ANSI_S, modifiers: optionKey),
        Shortcut(name: "⌃⌥S", keyCode: kVK_ANSI_S, modifiers: controlKey | optionKey),
        Shortcut(name: "⌥⇧S", keyCode: kVK_ANSI_S, modifiers: optionKey | shiftKey),
        Shortcut(name: "⌃⌥Q", keyCode: kVK_ANSI_Q, modifiers: controlKey | optionKey),
        Shortcut(name: "F8", keyCode: kVK_F8, modifiers: 0),
    ]
    static let pause = Shortcut(name: "⌥P", keyCode: kVK_ANSI_P, modifiers: optionKey)
}

/// System-wide shortcuts through Carbon, which needs no Accessibility permission.
@MainActor
final class HotKeys {
    static let capture: UInt32 = 1, pause: UInt32 = 2
    private static let signature: OSType = 0x5153_4854 // QSHT

    var pressed: ((UInt32) -> Void)?
    private var registered: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, let context else { return OSStatus(eventNotHandledErr) }
            let number = id.id, address = UInt(bitPattern: context)
            MainActor.assumeIsolated {
                guard let context = UnsafeRawPointer(bitPattern: address) else { return }
                Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue().pressed?(number)
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Replaces the shortcut for `id`. The old one stays active if the new one is busy.
    func register(_ shortcut: Shortcut, id: UInt32) -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(shortcut.modifiers),
                                         EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        guard status == noErr, let ref else { return false }
        unregister(id)
        registered[id] = ref
        return true
    }
    func unregister(_ id: UInt32) {
        if let ref = registered.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
    }
}
