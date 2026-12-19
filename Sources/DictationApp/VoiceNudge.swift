import AppKit
import Combine
import DictationCore
import SwiftUI

/// Shows a gentle "use your voice" toast at most once a day, between 10 am and 6 pm,
/// on days with no dictation yet. Only runs when the user turned reminders on.
@MainActor
final class VoiceNudgeScheduler {
    private enum Keys {
        static let lastDictation = "wren.lastDictationAt"
        static let lastNudge = "wren.lastNudgeAt"
    }

    private let coordinator: DictationCoordinator
    private let defaults: UserDefaults
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    init(coordinator: DictationCoordinator, defaults: UserDefaults = .standard) {
        self.coordinator = coordinator
        self.defaults = defaults
    }

    func start() {
        coordinator.$lastDictationAt
            .compactMap { $0 }
            .sink { [weak self] date in self?.defaults.set(date, forKey: Keys.lastDictation) }
            .store(in: &cancellables)

        // A check every 15 minutes is plenty for a once-a-day reminder.
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.checkAndShow() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        dismissTask?.cancel()
        panel?.orderOut(nil)
    }

    private func checkAndShow(now: Date = Date()) {
        let config = coordinator.config
        guard config.enableVoiceNudges, config.hasCompletedOnboarding, coordinator.state == .idle else { return }

        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: now)
        guard (10..<18).contains(hour) else { return }
        if let last = defaults.object(forKey: Keys.lastDictation) as? Date, calendar.isDate(last, inSameDayAs: now) { return }
        if let last = defaults.object(forKey: Keys.lastNudge) as? Date, calendar.isDate(last, inSameDayAs: now) { return }

        defaults.set(now, forKey: Keys.lastNudge)
        show(hotkey: config.hotkey.shortName)
    }

    private func show(hotkey: String) {
        let hosting = NSHostingView(rootView: NudgeToast(hotkey: hotkey) { [weak self] in self?.hide() })
        hosting.frame = NSRect(x: 0, y: 0, width: 340, height: 74)

        let panel = self.panel ?? NSPanel(
            contentRect: hosting.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.maxX - 340 - 16, y: frame.maxY - 74 - 12))
        }
        panel.orderFrontRegardless()
        self.panel = panel

        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    private func hide() {
        dismissTask?.cancel()
        panel?.orderOut(nil)
    }
}

private struct NudgeToast: View {
    let hotkey: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            WrenBrandMark(size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("Writing something long?")
                    .font(.system(size: 13, weight: .semibold))
                Text("Hold \(hotkey) and say it. Wren types it for you.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss reminder")
        }
        .padding(.horizontal, 14)
        .frame(width: 340, height: 74)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
