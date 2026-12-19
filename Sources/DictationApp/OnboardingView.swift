import AppKit
import DictationCore
import SwiftUI

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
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
        window.title = "Welcome to Wren"
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        // Never leave the hotkey suspended or the mic test running if the window closes mid-step.
        coordinator.isDictationSuspended = false
        coordinator.stopMicTest()
    }
}

// MARK: - Steps

enum OnboardingStep: Int, CaseIterable {
    case welcome
    case apiKey
    case permissions
    case microphone
    case shortcut
    case practice
    case mode
    case languages
    case nudge
    case done

    var progress: Double {
        Double(rawValue) / Double(OnboardingStep.allCases.count - 1)
    }
}

private enum KeyTestStatus: Equatable {
    case idle
    case testing
    case verified
    case failed(String)
}

// MARK: - Palette (Wren brand, light and dark)

private enum WizardColors {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.118, green: 0.102, blue: 0.090) : Color(red: 0.984, green: 0.973, blue: 0.953)
    }
    static func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.06) : .white
    }
    static func cardBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color(red: 0.918, green: 0.890, blue: 0.855)
    }
    /// Orange that passes 4.5:1 for text on cream; plain brand orange on dark.
    static func accentText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? BrandPalette.wrenOrange : Color(red: 0.706, green: 0.275, blue: 0.110)
    }
    static let orange = BrandPalette.wrenOrange
    static let ink = BrandPalette.ink
    static let green = Color(red: 0.13, green: 0.60, blue: 0.38)
}

// MARK: - View

struct OnboardingView: View {
    @ObservedObject var coordinator: DictationCoordinator
    let onFinish: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var step: OnboardingStep

    init(coordinator: DictationCoordinator, initialStep: OnboardingStep? = nil, onFinish: @escaping () -> Void) {
        self.coordinator = coordinator
        self.onFinish = onFinish
        _step = State(initialValue: initialStep ?? Self.startingStep(for: coordinator))
    }

    /// New users start at Welcome. People who finished setup before and reopened the wizard
    /// because something is missing start at the first step that needs them.
    @MainActor
    private static func startingStep(for coordinator: DictationCoordinator) -> OnboardingStep {
        guard coordinator.config.hasCompletedOnboarding else { return .welcome }
        if coordinator.effectiveAPIKey == nil { return .apiKey }
        if !coordinator.permissions.allGranted { return .permissions }
        return .welcome
    }
    @State private var apiKeyInput = ""
    @State private var showAPIKey = false
    @State private var keyTestStatus: KeyTestStatus = .idle
    @State private var practiceText = ""
    @State private var microphones: [AudioInputDevice] = []
    @State private var shortcutAnswer: Bool?
    @State private var refreshTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()
    @FocusState private var practiceFocused: Bool

    private static let groqKeysURL = URL(string: "https://console.groq.com/keys")!

    var body: some View {
        VStack(spacing: 0) {
            progressBar
                .padding(.top, 44)
                .padding(.horizontal, 48)

            Group {
                switch step {
                case .welcome: welcomeStep
                case .apiKey: apiKeyStep
                case .permissions: permissionsStep
                case .microphone: microphoneStep
                case .shortcut: shortcutStep
                case .practice: practiceStep
                case .mode: modeStep
                case .languages: languagesStep
                case .nudge: nudgeStep
                case .done: doneStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 64)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            .id(step)

            footer
                .padding(.horizontal, 48)
                .padding(.bottom, 28)
        }
        .frame(width: 880, height: 620)
        .background(WizardColors.background(scheme))
        .onAppear {
            apiKeyInput = coordinator.config.groqAPIKey
            coordinator.refreshPermissionsAndListener()
        }
        .onReceive(refreshTimer) { _ in
            if step == .permissions || step == .shortcut || step == .practice {
                coordinator.refreshPermissionsAndListener()
            }
        }
    }

    // MARK: Chrome

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(WizardColors.orange)
                    .frame(width: max(6, geo.size.width * step.progress))
                    .animation(.easeInOut(duration: 0.35), value: step)
            }
        }
        .frame(height: 5)
        .opacity(step == .welcome ? 0 : 1)
        .accessibilityElement()
        .accessibilityLabel("Setup progress")
        .accessibilityValue("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if step != .welcome && step != .done {
                Button("Back") { go(-1) }
                    .buttonStyle(WizardSecondaryButtonStyle())
            }
            Spacer()
            if let skip = skipTitle {
                Button(skip) { go(1) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }
            Button(primaryTitle) { primaryAction() }
                .buttonStyle(WizardPrimaryButtonStyle())
                .disabled(!canContinue)
                .keyboardShortcut(.defaultAction)
        }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: return "Get started"
        case .microphone: return "Yes, I see them"
        case .shortcut: return "Yes, it lit up"
        case .done: return "Start using Wren"
        default: return "Next"
        }
    }

    /// A quieter way past steps that may not work right away.
    private var skipTitle: String? {
        switch step {
        case .apiKey where coordinator.effectiveAPIKey == nil: return "Skip for now"
        case .permissions where !coordinator.permissions.allGranted: return "Continue anyway"
        case .practice where practiceText.isEmpty: return "Skip"
        default: return nil
        }
    }

    private var canContinue: Bool {
        switch step {
        case .apiKey: return coordinator.effectiveAPIKey != nil || !trimmedKey.isEmpty
        case .permissions: return coordinator.permissions.allGranted
        case .practice: return !practiceText.isEmpty
        default: return true
        }
    }

    private func primaryAction() {
        switch step {
        case .apiKey:
            persistAPIKeyIfChanged()
            go(1)
        case .done:
            var updated = coordinator.config
            updated.hasCompletedOnboarding = true
            _ = coordinator.saveConfig(updated)
            onFinish()
        default:
            go(1)
        }
    }

    private func go(_ delta: Int) {
        if step == .apiKey { persistAPIKeyIfChanged() }
        guard let next = OnboardingStep(rawValue: step.rawValue + delta) else { return }
        withAnimation(.easeInOut(duration: 0.25)) { step = next }
    }

    // MARK: Shared pieces

    private func stepHeader(_ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.system(size: 30, weight: .semibold))
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560)
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(24)
            .background(WizardColors.card(scheme), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(WizardColors.cardBorder(scheme)))
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05), radius: 18, y: 6)
    }

    private var hotkeyCap: some View {
        Text(coordinator.config.hotkey.shortName)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(WizardColors.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .foregroundStyle(WizardColors.accentText(scheme))
    }

    // MARK: 1. Welcome

    private var welcomeStep: some View {
        VStack(spacing: 26) {
            Spacer()
            WrenBrandMark(size: 104)
            VStack(spacing: 12) {
                Text("Welcome to Wren")
                    .font(.system(size: 40, weight: .bold))
                Text("Hold a key, talk, and Wren types it for you, cleaned up, in any app.")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Text("Setup takes about two minutes.")
                .font(.system(size: 13))
                .foregroundStyle(.tertiary)
            Spacer()
        }
    }

    // MARK: 2. API key

    private var trimmedKey: String {
        apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var apiKeyStep: some View {
        VStack(spacing: 28) {
            Spacer()
            stepHeader(
                "Connect your free Groq key",
                "Wren sends your voice straight to Groq for transcription. There's no Wren account and no subscription. Groq's free tier covers everyday dictation."
            )
            card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Group {
                            if showAPIKey {
                                TextField("gsk_…", text: $apiKeyInput)
                            } else {
                                SecureField("gsk_…", text: $apiKeyInput)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 14, design: .monospaced))
                        .accessibilityLabel("Groq API key")

                        Button(showAPIKey ? "Hide" : "Show") { showAPIKey.toggle() }
                        Button {
                            testAPIKey()
                        } label: {
                            if keyTestStatus == .testing {
                                ProgressView().controlSize(.small).frame(width: 40)
                            } else {
                                Text("Test")
                            }
                        }
                        .disabled(candidateKey.isEmpty || keyTestStatus == .testing)
                    }
                    .onChange(of: apiKeyInput) { _, _ in keyTestStatus = .idle }

                    HStack {
                        Button {
                            NSWorkspace.shared.open(Self.groqKeysURL)
                        } label: {
                            Label("Get a free key at console.groq.com", systemImage: "arrow.up.right.square")
                        }
                        .buttonStyle(.link)
                        Spacer()
                        keyStatusLabel
                    }

                    if coordinator.isUsingEnvironmentAPIKey && trimmedKey.isEmpty {
                        Label("Found GROQ_API_KEY in your shell environment. Wren will use it.", systemImage: "info.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 520)
            }
            Text("Saved only on this Mac, in ~/.config/wren/config.json.")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
            Spacer()
        }
    }

    @ViewBuilder
    private var keyStatusLabel: some View {
        switch keyTestStatus {
        case .idle:
            EmptyView()
        case .testing:
            Text("Checking…").font(.system(size: 12)).foregroundStyle(.secondary)
        case .verified:
            Label("Key works", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WizardColors.green)
        case .failed(let message):
            Label(message, systemImage: "xmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    private var candidateKey: String {
        trimmedKey.isEmpty ? (coordinator.effectiveAPIKey ?? "") : trimmedKey
    }

    private func persistAPIKeyIfChanged() {
        guard trimmedKey != coordinator.config.groqAPIKey else { return }
        var updated = coordinator.config
        updated.groqAPIKey = trimmedKey
        _ = coordinator.saveConfig(updated)
    }

    private func testAPIKey() {
        let key = candidateKey
        guard !key.isEmpty else { return }
        keyTestStatus = .testing
        Task {
            do {
                try await coordinator.verifyAPIKey(key)
                persistAPIKeyIfChanged()
                keyTestStatus = .verified
            } catch {
                keyTestStatus = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: 3. Permissions

    private var permissionsStep: some View {
        VStack(spacing: 26) {
            Spacer()
            stepHeader(
                "Let Wren do its job",
                "macOS asks you to allow each of these once. This list updates by itself when you switch one on."
            )
            card {
                VStack(spacing: 0) {
                    permissionRow(
                        title: "Let Wren hear you",
                        detail: "Records your voice only while you hold \(coordinator.config.hotkey.shortName).",
                        granted: coordinator.permissions.isMicrophoneGranted,
                        action: { coordinator.requestMicrophonePermission() }
                    )
                    Divider().padding(.vertical, 12)
                    permissionRow(
                        title: "Let Wren notice your shortcut",
                        detail: "Input Monitoring lets Wren see when you press \(coordinator.config.hotkey.shortName) in any app.",
                        granted: coordinator.permissions.inputMonitoring,
                        action: { coordinator.requestInputMonitoringPermission() }
                    )
                    Divider().padding(.vertical, 12)
                    permissionRow(
                        title: "Let Wren type for you",
                        detail: "Accessibility lets Wren paste the text where your cursor is.",
                        granted: coordinator.permissions.accessibility,
                        action: { coordinator.requestAccessibilityPermission() }
                    )
                }
                .frame(width: 560)
            }
            Group {
                if coordinator.permissions.allGranted {
                    Label("All set. Wren has everything it needs.", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(WizardColors.green)
                        .font(.system(size: 14, weight: .medium))
                } else {
                    Text("Switched one on and it's still unchecked? Quit Wren from the menu bar and open it again.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(height: 20)
            Spacer()
        }
    }

    private func permissionRow(title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if granted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(WizardColors.green)
                    .accessibilityLabel("Allowed")
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button("Allow", action: action)
                    .buttonStyle(WizardSecondaryButtonStyle(compact: true))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: granted)
    }

    // MARK: 4. Microphone

    private var microphoneStep: some View {
        VStack(spacing: 28) {
            Spacer()
            stepHeader(
                "Test your microphone",
                "Built-in and wired microphones work best. Bluetooth headsets are often less clear."
            )
            card {
                VStack(spacing: 20) {
                    Text("Say something. Do the bars move while you speak?")
                        .font(.system(size: 16, weight: .medium))
                    LevelBars(level: coordinator.micTestLevel, active: coordinator.permissions.isMicrophoneGranted)
                        .frame(height: 56)
                    if !coordinator.permissions.isMicrophoneGranted {
                        Text("Allow microphone access on the previous step first.")
                            .font(.system(size: 12)).foregroundStyle(.orange)
                    } else if let error = coordinator.micTestError {
                        Text(error).font(.system(size: 12)).foregroundStyle(.red)
                    }
                    Picker("Microphone", selection: microphoneSelection) {
                        Text("System default (\(AudioDevices.defaultInputDeviceName() ?? "none"))").tag("")
                        ForEach(microphones) { mic in
                            Text(mic.name).tag(mic.uid)
                        }
                    }
                    .frame(width: 400)
                }
                .frame(width: 520)
            }
            Spacer()
        }
        .onAppear {
            microphones = AudioDevices.inputDevices()
            coordinator.startMicTest()
        }
        .onDisappear { coordinator.stopMicTest() }
    }

    private var microphoneSelection: Binding<String> {
        Binding(
            get: { coordinator.config.inputDeviceUID },
            set: { uid in
                var updated = coordinator.config
                updated.inputDeviceUID = uid
                _ = coordinator.saveConfig(updated)
                coordinator.startMicTest()
            }
        )
    }

    // MARK: 5. Shortcut

    private var shortcutStep: some View {
        VStack(spacing: 28) {
            Spacer()
            stepHeader(
                "Choose your shortcut",
                "You'll hold this key to talk. Caps Lock is easy to reach and you rarely need it for anything else."
            )
            card {
                VStack(spacing: 22) {
                    Text("Press \(coordinator.config.hotkey.displayName). Does the key light up?")
                        .font(.system(size: 16, weight: .medium))
                    ShortcutKeycap(
                        label: coordinator.config.hotkey.shortName,
                        pressed: coordinator.isHotkeyPressed
                    )
                    Picker("Shortcut", selection: hotkeySelection) {
                        ForEach(HotkeyOption.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .frame(width: 320)

                    if shortcutAnswer == false {
                        Text(shortcutHelp)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 440)
                    } else {
                        Button("No, nothing happens") { shortcutAnswer = false }
                            .buttonStyle(.link)
                    }
                }
                .frame(width: 520)
            }
            Spacer()
        }
        .onAppear { coordinator.isDictationSuspended = true }
        .onDisappear { coordinator.isDictationSuspended = false }
    }

    private var shortcutHelp: String {
        if !coordinator.permissions.inputMonitoring {
            return "Wren can't see key presses yet. Go back and allow Input Monitoring, then quit and reopen Wren."
        }
        return "Try another key above. If you remapped Caps Lock in System Settings › Keyboard › Modifier Keys, Right Option or Fn usually works."
    }

    private var hotkeySelection: Binding<HotkeyOption> {
        Binding(
            get: { coordinator.config.hotkey },
            set: { option in
                var updated = coordinator.config
                updated.hotkey = option
                _ = coordinator.saveConfig(updated)
                shortcutAnswer = nil
            }
        )
    }

    // MARK: 6. Practice

    private static let practiceScript = """
    Hi Jamie,

    Um, I'm looking forward to working with you. Are you free to meet at 3 pm on Friday, wait, no, Saturday?

    Best,
    Alex
    """

    private var practiceStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 8) {
                Text("Now try dictating this email")
                    .font(.system(size: 30, weight: .semibold))
                HStack(spacing: 6) {
                    Text("Hold").fontWeight(.semibold)
                    hotkeyCap
                    Text("and read the gray text aloud. Release when you're done.")
                }
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 11, height: 11)
                    Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: 11, height: 11)
                    Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25)).frame(width: 11, height: 11)
                    Spacer()
                    practiceStatus
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                Divider()
                VStack(alignment: .leading, spacing: 0) {
                    emailField("To", "Jamie Park")
                    Divider()
                    emailField("Subject", "My first Wren message")
                    Divider()
                    ZStack(alignment: .topLeading) {
                        if practiceText.isEmpty {
                            Text(Self.practiceScript)
                                .font(.system(size: 14))
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $practiceText)
                            .font(.system(size: 14))
                            .scrollContentBackground(.hidden)
                            .focused($practiceFocused)
                            .accessibilityLabel("Practice email body")
                    }
                    .frame(height: 180)
                    .padding(.top, 6)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
            .background(WizardColors.card(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(coordinator.state.isRecording ? WizardColors.orange : WizardColors.cardBorder(scheme), lineWidth: coordinator.state.isRecording ? 2 : 1)
            )
            .animation(.easeInOut(duration: 0.2), value: coordinator.state.isRecording)

            Group {
                if !practiceText.isEmpty {
                    Label("That's it. Wren dropped the filler words and pasted clean text where your cursor was. It works the same in every app.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(WizardColors.green)
                } else if coordinator.effectiveAPIKey == nil || !coordinator.permissions.allGranted {
                    Label("Dictation needs the Groq key and all three permissions from the earlier steps.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else {
                    Text("Double-tap \(coordinator.config.hotkey.shortName) instead to talk hands-free, then tap it again to finish. Esc cancels.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 13))
            .frame(height: 34, alignment: .topLeading)
            Spacer(minLength: 0)
        }
        .frame(width: 700)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { practiceFocused = true }
        }
    }

    private func emailField(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text("\(label):").foregroundStyle(.secondary)
            Text(value)
        }
        .font(.system(size: 13.5))
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var practiceStatus: some View {
        switch coordinator.state {
        case .recording:
            Label("Listening…", systemImage: "waveform")
                .foregroundStyle(WizardColors.accentText(scheme))
        case .processing(let stage):
            Label(stage, systemImage: "ellipsis")
                .foregroundStyle(.secondary)
        case .error(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .lineLimit(1)
        case .idle:
            EmptyView()
        }
    }

    // MARK: 7. Mode

    private var modeStep: some View {
        VStack(spacing: 28) {
            Spacer()
            stepHeader(
                "Pick how Wren polishes your words",
                "You can switch modes any time from the menu bar."
            )
            HStack(spacing: 16) {
                ForEach(PromptPreset.allCases) { preset in
                    modeCard(preset)
                }
            }
            Spacer()
        }
    }

    private func modeCard(_ preset: PromptPreset) -> some View {
        let selected = coordinator.config.promptPreset == preset
        return Button {
            coordinator.setPromptPreset(preset)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: preset.iconName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(WizardColors.accentText(scheme))
                    Text(preset.displayName).font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(selected ? WizardColors.orange : Color.secondary.opacity(0.5))
                }
                Text(preset.shortDescription)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("You say").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.tertiary)
                    Text("“\(preset.exampleBefore)”").font(.system(size: 12.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Wren types").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.tertiary).padding(.top, 4)
                    Text(preset.exampleAfter).font(.system(size: 12.5, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer(minLength: 0)
            }
            .padding(18)
            .frame(width: 236, height: 310, alignment: .topLeading)
            .background(WizardColors.card(scheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? WizardColors.orange : WizardColors.cardBorder(scheme), lineWidth: selected ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: 8. Languages

    private var languagesStep: some View {
        VStack(spacing: 28) {
            Spacer()
            stepHeader(
                "Which languages do you speak?",
                "Pick one and Wren tells Whisper to expect it, which is more accurate. Pick several, or none, and Wren detects the language each time you talk."
            )
            card {
                VStack(spacing: 16) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(SpokenLanguage.all) { language in
                            languageChip(language)
                        }
                    }
                    Text(languageSummary)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 600)
            }
            Spacer()
        }
    }

    private func languageChip(_ language: SpokenLanguage) -> some View {
        let selected = coordinator.config.languages.contains(language.code)
        return Button {
            var updated = coordinator.config
            if selected {
                updated.languages.removeAll { $0 == language.code }
            } else {
                updated.languages.append(language.code)
            }
            _ = coordinator.saveConfig(updated)
        } label: {
            VStack(spacing: 2) {
                Text(language.nativeName).font(.system(size: 14, weight: .semibold))
                Text(language.name).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(selected ? WizardColors.orange.opacity(0.14) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? WizardColors.orange : Color.clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var languageSummary: String {
        let names = coordinator.config.languages.compactMap { SpokenLanguage.named($0)?.name }
        switch names.count {
        case 0: return "No language picked: Wren detects it each time."
        case 1: return "Wren will expect \(names[0])."
        default: return "Wren will detect \(names.joined(separator: ", ")) each time you talk."
        }
    }

    // MARK: 9. Nudge

    private var nudgeStep: some View {
        HStack(spacing: 56) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Get hours back every week")
                    .font(.system(size: 30, weight: .semibold))
                Text("Most people speak about three times faster than they type. Switch this on and Wren gives you a gentle reminder on days you haven't used your voice yet.")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                card {
                    Toggle(isOn: nudgeBinding) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Remind me to use my voice").font(.system(size: 14, weight: .semibold))
                            Text("At most once a day, between 10 am and 6 pm. Turn it off any time in Settings.")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(.switch)
                    .tint(WizardColors.orange)
                }
            }
            .frame(width: 400)

            SpeedComparison()
                .frame(width: 240, height: 300)
        }
    }

    private var nudgeBinding: Binding<Bool> {
        Binding(
            get: { coordinator.config.enableVoiceNudges },
            set: { on in
                var updated = coordinator.config
                updated.enableVoiceNudges = on
                _ = coordinator.saveConfig(updated)
            }
        )
    }

    // MARK: 10. Done

    private var doneStep: some View {
        VStack(spacing: 26) {
            Spacer()
            WrenBrandMark(size: 76)
            stepHeader("You're all set", "Wren lives in your menu bar. Here's everything you need to remember.")
            card {
                VStack(alignment: .leading, spacing: 14) {
                    cheatRow("Hold \(coordinator.config.hotkey.shortName)", "Talk, then release to paste.")
                    cheatRow("Double-tap \(coordinator.config.hotkey.shortName)", "Talk hands-free. Tap again to paste.")
                    cheatRow("Esc", "Cancel a recording.")
                    cheatRow(coordinator.config.promptPreset.displayName, "Your mode. Change it from the menu bar.")
                }
                .frame(width: 540, alignment: .leading)
            }
            Spacer()
        }
    }

    private func cheatRow(_ key: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Text(key)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 200, alignment: .leading)
                .foregroundStyle(WizardColors.accentText(scheme))
            Text(text).font(.system(size: 13.5))
        }
    }
}

// MARK: - Components

private struct WizardPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 22)
            .padding(.vertical, 11)
            .foregroundStyle(scheme == .dark ? BrandPalette.ink : .white)
            .background(
                Capsule().fill(scheme == .dark ? Color.white : BrandPalette.ink)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.35)
            .contentShape(Capsule())
    }
}

private struct WizardSecondaryButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 13 : 14, weight: .medium))
            .padding(.horizontal, compact ? 16 : 20)
            .padding(.vertical, compact ? 7 : 11)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.08)))
            .contentShape(Capsule())
    }
}

/// Twelve bars that rise from left to right with the mic level.
private struct LevelBars: View {
    let level: Float
    let active: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<12, id: \.self) { index in
                let threshold = Float(index) / 12
                let lit = active && level > threshold
                Capsule()
                    .fill(lit ? BrandPalette.wrenOrange : Color.primary.opacity(0.12))
                    .frame(width: 8, height: 18 + CGFloat(index) * 3.2)
            }
        }
        .animation(.easeOut(duration: 0.08), value: level)
        .accessibilityElement()
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(Int(level * 100)) percent")
    }
}

/// The shortcut key, lit orange while held.
private struct ShortcutKeycap: View {
    let label: String
    let pressed: Bool

    var body: some View {
        Text(label)
            .font(.system(size: 22, weight: .semibold, design: .rounded))
            .foregroundStyle(pressed ? .white : .primary)
            .frame(minWidth: 120, minHeight: 64)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(pressed ? BrandPalette.wrenOrange : Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(pressed ? BrandPalette.wrenOrange : Color.primary.opacity(0.15), lineWidth: 1.5)
            )
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: pressed)
            .accessibilityLabel("\(label) key")
            .accessibilityValue(pressed ? "Pressed" : "Not pressed")
    }
}

/// Typing vs. speaking speed. Typical figures: about 40 words a minute typed, 130 spoken.
private struct SpeedComparison: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .bottom, spacing: 22) {
            bar(label: "Typing", value: "~40 wpm", height: 84, symbol: "keyboard", highlighted: false)
            bar(label: "Speaking", value: "~130 wpm", height: 250, symbol: "mic.fill", highlighted: true)
        }
    }

    private func bar(label: String, value: String, height: CGFloat, symbol: String, highlighted: Bool) -> some View {
        VStack(spacing: 10) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(highlighted ? .white : .secondary)
                Spacer(minLength: 0)
                Text(value)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(highlighted ? .white : .primary)
            }
            .padding(.vertical, 16)
            .frame(width: 96, height: height)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(highlighted ? (scheme == .dark ? BrandPalette.wrenOrange : BrandPalette.ink) : Color.primary.opacity(0.07))
            )
            Text(label).font(.system(size: 12.5)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
