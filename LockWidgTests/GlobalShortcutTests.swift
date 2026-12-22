import Carbon.HIToolbox
import SwiftUI
import Testing
@testable import LockWidg

@MainActor
struct GlobalShortcutTests {
    @Test func standardShortcutDisplay() {
        #expect(GlobalShortcut.Combo.standard.displayString == "⌃⌥⌘L")
    }

    @Test func modifierOrderMatchesMacOSMenus() {
        let combo = GlobalShortcut.Combo(
            keyCode: UInt32(kVK_ANSI_7),
            modifiers: UInt32(cmdKey | shiftKey | optionKey | controlKey)
        )
        #expect(combo.displayString == "⌃⌥⇧⌘7")
    }

    @Test func swiftUIShortcutMatchesCombo() {
        let shortcut = GlobalShortcut.Combo.standard.swiftUIShortcut
        #expect(shortcut.key == KeyEquivalent("l"))
        #expect(shortcut.modifiers == [.control, .option, .command])
    }
}
