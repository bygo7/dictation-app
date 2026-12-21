import AppKit
import DictationCore
import SwiftUI

/// Restarts Wren, and remembers which setup step to open afterward.
enum RestartHelper {
    private static let resumeKey = "wren.onboarding.resumeStep"

    /// Returns the saved step once, then forgets it.
    static func takeResumeStep() -> Int? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: resumeKey) != nil else { return nil }
        let value = defaults.integer(forKey: resumeKey)
        defaults.removeObject(forKey: resumeKey)
        return value
    }

    /// Setup is not showing, so a saved step no longer applies.
    static func discardResumeStep() {
        UserDefaults.standard.removeObject(forKey: resumeKey)
        UserDefaults.standard.removeObject(forKey: progressKey)
    }

    private static let progressKey = "wren.onboarding.lastStep"

    /// Remembers the setup page on screen, so quitting and reopening Wren continues from it.
    static func saveProgress(_ step: Int) {
        UserDefaults.standard.set(step, forKey: progressKey)
    }

    static func savedProgress() -> Int? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: progressKey) != nil else { return nil }
        return defaults.integer(forKey: progressKey)
    }

    @MainActor
    static func relaunch(resumeStep: Int? = nil) {
        if let resumeStep { UserDefaults.standard.set(resumeStep, forKey: resumeKey) }
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Wait for this copy to quit, then open Wren again.
        helper.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? helper.run()
        NSApp.terminate(nil)
    }
}

/// Input Monitoring is the one permission that needs three steps and a restart, and macOS
/// sometimes leaves Wren out of the list. This guide covers both. It is used on its own
/// setup page and on the Permissions page in the main window.
struct InputMonitoringGuide: View {
    let theme: WizardTheme
    let granted: Bool
    let hotkey: String
    /// Setup step to open after the restart. Nil outside the setup wizard.
    var resumeStep: Int? = nil
    let onAllow: () -> Void

    @State private var showNotListed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if granted {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(theme.success)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Input Monitoring is on").font(.system(size: 15, weight: .semibold))
                        Text("Wren can see when you press \(hotkey) in any app.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(theme.ink2)
                    }
                }
            } else {
                step(1, title: "Click Allow", detail: "macOS opens Privacy & Security, Input Monitoring.") {
                    Button("Allow", action: onAllow)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                }

                step(2, title: "Switch Wren on in the list", detail: "Look for Wren and turn its switch on.") {
                    EmptyView()
                }

                notListed

                step(3, title: "Restart Wren", detail: "macOS only applies this permission to apps that start afterward. Wren closes and opens again.") {
                    Button("Restart Wren") { RestartHelper.relaunch(resumeStep: resumeStep) }
                        .controlSize(.regular)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.rule, lineWidth: 1))
        .animation(.easeOut(duration: 0.2), value: granted)
    }

    private func step<Action: View>(_ number: Int, title: String, detail: String, @ViewBuilder action: () -> Action) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accentText)
                .frame(width: 24, height: 24)
                .background(theme.accentWash, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            action()
        }
    }

    /// Opens under step 2, because that is where people get stuck.
    private var notListed: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { showNotListed.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(showNotListed ? 90 : 0))
                    Text("Wren isn't in the list?")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(theme.accentText)
            }
            .buttonStyle(.plain)

            if showNotListed {
                VStack(alignment: .leading, spacing: 10) {
                    Text("This happens when you move or update Wren. Add it yourself:")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.ink2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("1. Click the + button under the list.")
                        Text("2. Choose Wren in your Applications folder, then click Open.")
                        Text("3. Switch Wren on.")
                    }
                    .font(.system(size: 12.5))
                    HStack(spacing: 8) {
                        Button("Show Wren in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                        Button("Open Input Monitoring settings") {
                            PermissionsManager.openInputMonitoringSettings()
                        }
                    }
                    .controlSize(.small)
                    Text("Already switched on but it still says off? Remove Wren with the − button, add it again, then restart.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.leading, 38)
    }
}
