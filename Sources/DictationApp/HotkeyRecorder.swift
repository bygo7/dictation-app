import AppKit
import DictationCore
import SwiftUI

/// Shows the current hotkey and captures a new one: click, then press any key.
/// The change applies as soon as the key is pressed, so there is no Save step.
struct HotkeyRecorder: View {
    let hotkey: HotkeyOption
    let onChange: (HotkeyOption) -> Void
    /// Called with true while listening, so the app can pause dictation and not start recording
    /// when the person presses their old hotkey.
    var onRecordingChange: ((Bool) -> Void)? = nil

    @State private var isRecording = false
    @State private var monitor: Any?
    @State private var warning: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    Text(isRecording ? "…" : hotkey.symbol)
                        .font(.system(size: hotkey.symbol.count > 2 ? 13 : 17, weight: .semibold, design: .rounded))
                        .frame(minWidth: 40, minHeight: 36)
                        .padding(.horizontal, 6)
                        .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.keyEdge, lineWidth: 1))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(isRecording ? "Press any key" : hotkey.shortName)
                            .font(.system(size: 14, weight: .semibold))
                        Text(isRecording ? "Esc to cancel" : "Click to change")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.ink3)
                    }
                    Spacer(minLength: 8)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isRecording ? theme.accent : theme.rule, lineWidth: isRecording ? 2 : 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dictation key: \(hotkey.displayName). Click, then press a key to change it.")

            if let warning {
                Text(warning)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear { stopListening() }
    }

    private func toggle() {
        isRecording ? stopListening() : startListening()
    }

    private func startListening() {
        warning = nil
        isRecording = true
        onRecordingChange?(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event)
        }
    }

    private func stopListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if isRecording {
            isRecording = false
            onRecordingChange?(false)
        }
    }

    /// Returns nil to swallow the event so the key does not beep or type while listening.
    private func handle(_ event: NSEvent) -> NSEvent? {
        let option = HotkeyOption(keyCode: CGKeyCode(event.keyCode))

        if event.type == .keyDown {
            if event.isARepeat { return nil }
            if option.keyCode == 53 {  // Esc is how you cancel, and it also cancels a recording in Wren
                stopListening()
                return nil
            }
            choose(option)
            return nil
        }

        // A modifier key: take it when it goes down, and ignore the release.
        guard option.isModifier else { return event }
        let pressed = option.keyCode == 57 || event.modifierFlags.contains(Self.flag(for: option.keyCode))
        if pressed { choose(option) }
        return nil
    }

    private func choose(_ option: HotkeyOption) {
        warning = Self.warning(for: option)
        stopListening()
        if option != hotkey { onChange(option) }
    }

    private static func flag(for keyCode: CGKeyCode) -> NSEvent.ModifierFlags {
        switch keyCode {
        case 56, 60: return .shift
        case 58, 61: return .option
        case 59, 62: return .control
        case 54, 55: return .command
        case 63: return .function
        default: return []
        }
    }

    private static func warning(for option: HotkeyOption) -> String? {
        if option.isTypingKey {
            return "\(option.shortName) will not type while Wren is running. A function key, or Fn, Caps Lock or Right ⌥, usually works better."
        }
        if option.isShift {
            return "Shift also types capital letters, so Wren may start by accident. Fn, Caps Lock or Right ⌥ usually works better."
        }
        return nil
    }
}
