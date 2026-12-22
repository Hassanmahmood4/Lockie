import Carbon.HIToolbox
import SwiftUI

/// A system-wide shortcut through Carbon's RegisterEventHotKey, which needs no
/// Accessibility permission. Event driven: no polling.
@MainActor
final class GlobalShortcut {
    struct Combo: Codable, Equatable, Sendable {
        /// A virtual key code, such as kVK_ANSI_L.
        var keyCode: UInt32
        /// Carbon modifier flags: controlKey, optionKey, shiftKey, cmdKey.
        var modifiers: UInt32

        static let standard = Combo(
            keyCode: UInt32(kVK_ANSI_L),
            modifiers: UInt32(controlKey | optionKey | cmdKey)
        )

        /// The shortcut as macOS writes it in menus, such as "⌃⌥⌘L".
        var displayString: String {
            var text = ""
            if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
            if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
            if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
            if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
            return text + (Self.keyNames[Int(keyCode)] ?? "?")
        }

        var swiftUIShortcut: KeyboardShortcut {
            var flags: SwiftUI.EventModifiers = []
            if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
            if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
            if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
            if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
            let character = (Self.keyNames[Int(keyCode)] ?? "?").lowercased().first ?? "?"
            return KeyboardShortcut(KeyEquivalent(character), modifiers: flags)
        }

        /// Letters and digits only.
        static func isSupported(keyCode: UInt16) -> Bool {
            keyNames[Int(keyCode)] != nil
        }

        private static let keyNames: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
            kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
            kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
            kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
            kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
            kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        ]
    }

    private let action: @MainActor () -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    /// Returns false if macOS refuses the combination, for example because
    /// another app already owns it.
    @discardableResult
    func register(_ combo: Combo) -> Bool {
        unregister()

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handlerStatus = InstallEventHandler(
            GetEventDispatcherTarget(),
            globalShortcutHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
        guard handlerStatus == noErr else { return false }

        let hotKeyID = EventHotKeyID(signature: globalShortcutSignature, id: 1)
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.modifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &hotKeyRef
        )
        guard status == noErr else {
            unregister()
            return false
        }
        return true
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
    }

    fileprivate func fire() {
        action()
    }
}

/// "LKWG"
private let globalShortcutSignature: OSType = 0x4C4B_5747

/// Carbon delivers hot key events on the main thread.
private func globalShortcutHandler(
    _: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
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
    guard status == noErr, hotKeyID.signature == globalShortcutSignature else {
        return OSStatus(eventNotHandledErr)
    }

    let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(userData).takeUnretainedValue()
    MainActor.assumeIsolated { shortcut.fire() }
    return noErr
}
