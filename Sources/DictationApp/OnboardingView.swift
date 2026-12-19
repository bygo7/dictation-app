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
        window.styleMask = [.titled, .closable, .miniaturizable]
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
            return "Groq API Key"
        case .permissions:
            return "Permissions"
        case .tryItNow:
            return "Try It Now"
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
        .frame(width: 560, height: 470)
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
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "mic.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to CapsFlow")
                        .font(.headline)
                    Text("Get native hold-to-talk & hands-free AI dictation running in 60 seconds.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Step \(currentStep.number) of \(OnboardingStep.allCases.count)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                ForEach(OnboardingStep.allCases, id: \.self) { step in
                    Button {
                        if currentStep == .apiKey {
                            persistAPIKeyIfChanged()
                        }
                        currentStep = step
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: stepSymbol(for: step))
                                .foregroundStyle(stepColor(for: step))
                            Text("\(step.number). \(step.title)")
                                .font(.caption.weight(currentStep == step ? .semibold : .regular))
                                .foregroundStyle(currentStep == step ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(currentStep == step ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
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
            .padding(12)
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))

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

            OnboardingPermissionRow(
                title: "Microphone",
                detail: "Records your voice while holding \(coordinator.config.hotkey.shortName).",
                isGranted: coordinator.permissions.isMicrophoneGranted,
                onRequest: { coordinator.requestMicrophonePermission() },
                onOpenSettings: { PermissionsManager.openMicrophoneSettings() }
            )

            OnboardingPermissionRow(
                title: "Input Monitoring",
                detail: "Detects your global hold-to-talk hotkey from any app.",
                isGranted: coordinator.permissions.inputMonitoring,
                onRequest: { coordinator.requestInputMonitoringPermission() },
                onOpenSettings: { PermissionsManager.openInputMonitoringSettings() }
            )

            OnboardingPermissionRow(
                title: "Accessibility",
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
                    .font(.body)
                    .padding(6)
                    .frame(maxWidth: .infinity, minHeight: 140, maxHeight: 170)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                coordinator.state.isRecording ? Color.red : Color.secondary.opacity(0.3),
                                lineWidth: coordinator.state.isRecording ? 2 : 1
                            )
                    )

                if playgroundText.isEmpty {
                    Text("Click here, hold or double-tap \(coordinator.config.hotkey.shortName), speak, and paste…")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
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
            .foregroundStyle(.red)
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

private struct OnboardingPermissionRow: View {
    let title: String
    let detail: String
    let isGranted: Bool
    let onRequest: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: isGranted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.title3)
                .foregroundStyle(isGranted ? .green : .orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !isGranted {
                Button("Request") {
                    onRequest()
                }
                .controlSize(.small)
            }

            Button("Open Settings") {
                onOpenSettings()
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}
