import AppKit
import DictationCore
import SwiftUI

@MainActor
final class OnboardingWindowController {
    private let coordinator: DictationCoordinator
    private var window: NSWindow?

    init(coordinator: DictationCoordinator) {
        self.coordinator = coordinator
    }

    func show() {
        coordinator.refreshPermissionsAndListener()

        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hostingController = NSHostingController(
            rootView: OnboardingView(coordinator: coordinator) { [weak self] in
                self?.close()
            }
        )

        let window = NSWindow(contentViewController: hostingController)
        window.title = "CapsFlow — Setup Wizard"
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()

        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
    }
}

enum OnboardingStep: Int, CaseIterable {
    case apiKey = 0
    case permissions = 1
    case tryItNow = 2

    var title: String {
        switch self {
        case .apiKey:
            return "Free Groq Key"
        case .permissions:
            return "Permissions"
        case .tryItNow:
            return "Live Test"
        }
    }

    var number: Int { rawValue + 1 }
}

private enum KeyTestStatus: Equatable {
    case idle
    case testing
    case verified
    case failed(String)
}

struct OnboardingView: View {
    @ObservedObject var coordinator: DictationCoordinator
    let onFinish: () -> Void

    @State private var currentStep: OnboardingStep = .apiKey
    @State private var apiKeyInput: String = ""
    @State private var showAPIKey = false
    @State private var keyTestStatus: KeyTestStatus = .idle
    @State private var playgroundText: String = ""
    @Environment(\.colorScheme) private var colorScheme
    @State private var refreshTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    private static let groqKeysURL = URL(string: "https://console.groq.com/keys")!

    var body: some View {
        VStack(spacing: 0) {
            headerView
            Divider()

            Group {
                switch currentStep {
                case .apiKey:
                    apiKeyStep
                case .permissions:
                    permissionsStep
                case .tryItNow:
                    tryItNowStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(20)

            Divider()
            footerView
        }
        .frame(width: 620, height: 590)
        .background(colorScheme == .dark ? BrandPalette.obsidianSurface : Color(nsColor: .windowBackgroundColor))
        .onAppear {
            apiKeyInput = coordinator.config.groqAPIKey
            coordinator.refreshPermissionsAndListener()
            if coordinator.effectiveAPIKey != nil && !coordinator.permissions.allGranted {
                currentStep = .permissions
            }
        }
        .onReceive(refreshTimer) { _ in
            if currentStep == .permissions || currentStep == .tryItNow {
                coordinator.refreshPermissionsAndListener()
            }
        }
    }

    private var headerView: some View {
        VStack(spacing: 16) {
            HStack(spacing: 14) {
                CapsFlowBrandMark(size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to CapsFlow")
                        .font(.system(size: 20, weight: .bold))
                    Text("Hold Caps Lock. Words flow.")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(BrandPalette.flowGradient)
                }
                Spacer()
            }

            HStack(spacing: 0) {
                ForEach(OnboardingStep.allCases, id: \.self) { step in
                    stepPill(step)
                    if step != OnboardingStep.allCases.last {
                        Rectangle()
                            .fill(isStepDone(step) ? BrandPalette.emerald.opacity(0.7) : Color.primary.opacity(0.12))
                            .frame(height: 2)
                            .frame(maxWidth: 28)
                            .animation(.easeOut(duration: 0.25), value: isStepDone(step))
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 38)
        .padding(.bottom, 16)
    }

    private func stepPill(_ step: OnboardingStep) -> some View {
        let selected = currentStep == step
        let done = isStepDone(step)
        return Button {
            if currentStep == .apiKey {
                persistAPIKeyIfChanged()
            }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { currentStep = step }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: stepSymbol(for: step))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(done ? BrandPalette.emerald : (selected ? BrandPalette.indigo : .secondary))
                    .contentTransition(.symbolEffect(.replace))
                Text("\(step.number). \(step.title)")
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule().fill(selected ? BrandPalette.indigo.opacity(0.18) : Color.primary.opacity(0.05))
            )
            .overlay(
                Capsule().strokeBorder(selected ? BrandPalette.indigo.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func isStepDone(_ step: OnboardingStep) -> Bool {
        switch step {
        case .apiKey: return keyTestStatus == .verified || coordinator.effectiveAPIKey != nil
        case .permissions: return coordinator.permissions.allGranted
        case .tryItNow: return !playgroundText.isEmpty
        }
    }

    private var apiKeyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("1. Connect your free Groq API key")
                .font(.title3.weight(.semibold))

            Text("CapsFlow uses Groq's ultra-fast Whisper & LLM endpoints directly — no subscriptions, no middleman.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack {
                Button {
                    NSWorkspace.shared.open(Self.groqKeysURL)
                } label: {
                    Label("Get Free Groq API Key", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.borderedProminent)
                .tint(BrandPalette.indigo)

                Text("console.groq.com/keys")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Groq API Key")
                    .font(.subheadline.weight(.medium))

                HStack(spacing: 8) {
                    if showAPIKey {
                        TextField("gsk_...", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField("gsk_...", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)
                    }

                    Button(showAPIKey ? "Hide" : "Show") {
                        showAPIKey.toggle()
                    }
                    .controlSize(.small)

                    Button {
                        testAPIKey()
                    } label: {
                        if case .testing = keyTestStatus {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 56)
                        } else {
                            Text("Test Key")
                        }
                    }
                    .disabled(effectiveCandidateKey.isEmpty || keyTestStatus == .testing)
                }
                .onChange(of: apiKeyInput) { _, _ in
                    if case .verified = keyTestStatus { keyTestStatus = .idle }
                    if case .failed = keyTestStatus { keyTestStatus = .idle }
                }

                if coordinator.isUsingEnvironmentAPIKey && apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Label("Detected GROQ_API_KEY from your shell environment. You can test it directly or paste a key above.", systemImage: "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }

                keyStatusView
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()

            Text("Saved locally to ~/.config/capsflow/config.json with 0600 permissions.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
    }

    @ViewBuilder
    private var keyStatusView: some View {
        switch keyTestStatus {
        case .idle:
            EmptyView()
        case .testing:
            Label("Verifying key against Groq /openai/v1/models…", systemImage: "hourglass")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .verified:
            Label("API key verified and saved!", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("2. Grant macOS Permissions")
                .font(.title3.weight(.semibold))

            Text("macOS needs three permissions for global hold-to-talk recording and auto-pasting. This checklist refreshes automatically.")
                .font(.callout)
                .foregroundStyle(.secondary)

            PermissionCard(
                title: "Microphone",
                systemImage: "mic.fill",
                detail: "Records your voice while holding \(coordinator.config.hotkey.shortName).",
                isGranted: coordinator.permissions.isMicrophoneGranted,
                onRequest: { coordinator.requestMicrophonePermission() },
                onOpenSettings: { PermissionsManager.openMicrophoneSettings() }
            )

            PermissionCard(
                title: "Input Monitoring",
                systemImage: "keyboard",
                detail: "Detects your global hold-to-talk hotkey from any app.",
                isGranted: coordinator.permissions.inputMonitoring,
                onRequest: { coordinator.requestInputMonitoringPermission() },
                onOpenSettings: { PermissionsManager.openInputMonitoringSettings() }
            )

            PermissionCard(
                title: "Accessibility",
                systemImage: "accessibility",
                detail: "Pastes cleaned text into your active app via Cmd+V.",
                isGranted: coordinator.permissions.accessibility,
                onRequest: { coordinator.requestAccessibilityPermission() },
                onOpenSettings: { PermissionsManager.openAccessibilitySettings() }
            )

            HStack {
                if coordinator.permissions.allGranted {
                    Label("All permissions granted — ready to dictate!", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                } else {
                    Text("Toggle CapsFlow on in System Settings, then return here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh Now") {
                    coordinator.refreshPermissionsAndListener()
                }
                .controlSize(.small)
            }

            Spacer()
        }
    }

    private var tryItNowStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("3. Try it now")
                .font(.title3.weight(.semibold))

            Text("Click the box below, **hold \(coordinator.config.hotkey.displayName)** to talk (release to paste), or **double-tap \(coordinator.config.hotkey.shortName)** for Hands-Free mode (tap again or click Stop to paste, Esc to cancel).")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                stateBadge
                Spacer()
                if !playgroundText.isEmpty {
                    Button("Clear") {
                        playgroundText = ""
                    }
                    .controlSize(.small)
                }
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $playgroundText)
                    .font(.system(size: 14))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 190)
                    .background(Color.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                coordinator.state.isRecording
                                    ? AnyShapeStyle(BrandPalette.flowGradient)
                                    : AnyShapeStyle(Color.primary.opacity(0.12)),
                                lineWidth: coordinator.state.isRecording ? 2 : 1
                            )
                    )
                    .shadow(color: coordinator.state.isRecording ? BrandPalette.indigo.opacity(0.45) : .clear, radius: 12)
                    .animation(.easeInOut(duration: 0.25), value: coordinator.state.isRecording)

                if playgroundText.isEmpty {
                    HStack(spacing: 8) {
                        KeycapView(label: "⇪", accent: BrandPalette.indigo, width: 30, height: 26)
                        Text("Click here, hold or double-tap \(coordinator.config.hotkey.shortName), and speak…")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                    .allowsHitTesting(false)
                }
            }

            if !coordinator.permissions.allGranted || coordinator.effectiveAPIKey == nil {
                Label(
                    "Complete Steps 1 & 2 first if dictation doesn't trigger yet.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            } else {
                Text("Tip: Switch between Clean, Bilingual EN-KR, and Coding modes anytime from the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    @ViewBuilder
    private var stateBadge: some View {
        switch coordinator.state {
        case .idle:
            Label("Ready — Hold or 2× Tap \(coordinator.config.hotkey.shortName)", systemImage: "mic")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        case .recording(let handsFree):
            Label(
                handsFree
                    ? "Hands-Free… Tap \(coordinator.config.hotkey.shortName) or click Stop (Esc to cancel)"
                    : "Recording… Release \(coordinator.config.hotkey.shortName) to paste",
                systemImage: handsFree ? "lock.fill" : "mic.fill"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(BrandPalette.coral)
        case .processing(let stage):
            Label(stage, systemImage: "ellipsis.circle")
                .font(.caption.weight(.medium))
                .foregroundStyle(.blue)
        case .error(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .lineLimit(1)
        }
    }

    private var footerView: some View {
        HStack {
            if currentStep != .apiKey {
                Button("Back") {
                    if let prev = OnboardingStep(rawValue: currentStep.rawValue - 1) {
                        currentStep = prev
                    }
                }
            } else {
                Button("Skip for Now") {
                    persistAPIKeyIfChanged()
                    onFinish()
                }
                .foregroundStyle(.secondary)
            }

            Spacer()

            if currentStep != .tryItNow {
                Button("Next") {
                    if currentStep == .apiKey {
                        persistAPIKeyIfChanged()
                    }
                    if let next = OnboardingStep(rawValue: currentStep.rawValue + 1) {
                        currentStep = next
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(BrandPalette.indigo)
            } else {
                Button("Finish") {
                    onFinish()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var effectiveCandidateKey: String {
        let typed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty {
            return typed
        }
        return coordinator.effectiveAPIKey ?? ""
    }

    private func stepSymbol(for step: OnboardingStep) -> String {
        switch step {
        case .apiKey:
            return (keyTestStatus == .verified || coordinator.effectiveAPIKey != nil) ? "checkmark.circle.fill" : "key.fill"
        case .permissions:
            return coordinator.permissions.allGranted ? "checkmark.circle.fill" : "lock.shield"
        case .tryItNow:
            return !playgroundText.isEmpty ? "checkmark.circle.fill" : "waveform"
        }
    }

    private func stepColor(for step: OnboardingStep) -> Color {
        switch step {
        case .apiKey:
            return (keyTestStatus == .verified || coordinator.effectiveAPIKey != nil) ? .green : .secondary
        case .permissions:
            return coordinator.permissions.allGranted ? .green : .orange
        case .tryItNow:
            return !playgroundText.isEmpty ? .green : .secondary
        }
    }

    private func persistAPIKeyIfChanged() {
        let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != coordinator.config.groqAPIKey else { return }
        var updated = coordinator.config
        updated.groqAPIKey = trimmed
        _ = coordinator.saveConfig(updated)
    }

    private func testAPIKey() {
        let keyToTest = effectiveCandidateKey
        guard !keyToTest.isEmpty else {
            keyTestStatus = .failed("Enter a Groq API key first.")
            return
        }

        keyTestStatus = .testing
        Task {
            do {
                try await coordinator.verifyAPIKey(keyToTest)
                persistAPIKeyIfChanged()
                keyTestStatus = .verified
            } catch {
                keyTestStatus = .failed(error.localizedDescription)
            }
        }
    }
}
