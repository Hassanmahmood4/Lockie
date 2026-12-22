import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Click, then press a key with Command, Option or Control. Escape cancels.
struct ShortcutRecorder: View {
    @Binding var combo: GlobalShortcut.Combo
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button {
                isRecording ? stop() : start()
            } label: {
                Text(isRecording ? "Type Shortcut" : combo.displayString)
                    .monospacedDigit()
                    .frame(minWidth: 90)
            }
            .accessibilityLabel(isRecording ? "Recording shortcut" : "Shortcut \(combo.displayString)")
            if combo != .standard && !isRecording {
                Button("Reset") { combo = .standard }
                    .buttonStyle(.link)
            }
        }
        .onChange(of: isRecording) { _, recording in
            if !recording { stop() }
        }
        .onDisappear { stop() }
    }

    private func start() {
        isRecording = true
        let binding = $combo
        let recording = $isRecording
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = event.keyCode
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            MainActor.assumeIsolated {
                if keyCode == UInt16(kVK_Escape) {
                    recording.wrappedValue = false
                    return
                }
                guard !flags.isDisjoint(with: [.command, .option, .control]),
                      GlobalShortcut.Combo.isSupported(keyCode: keyCode)
                else {
                    NSSound.beep()
                    return
                }
                binding.wrappedValue = GlobalShortcut.Combo(
                    keyCode: UInt32(keyCode),
                    modifiers: Self.carbonModifiers(flags)
                )
                recording.wrappedValue = false
            }
            // Swallow every key while recording.
            return nil
        }
    }

    private func stop() {
        isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }
}
