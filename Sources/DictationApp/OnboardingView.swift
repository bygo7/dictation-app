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

    /// Called after the person finishes setup, so the app can open Home.
    var onFinished: (() -> Void)?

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
                self?.onFinished?()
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
    case inputMonitoring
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

// MARK: - Design tokens (Wren brand, light and dark)
//
// Built with the Hallmark rules for app screens: one paper, one tinted well, one raised
// surface, hairline rules, tinted neutrals, and orange only as a signal (progress,
// selection and live states). Two weights (regular and semibold). Serif display for
// headlines, the system sans for everything else.

struct WizardTheme {
    let scheme: ColorScheme
    private var dark: Bool { scheme == .dark }

    var paper: Color { dark ? Color(wizardHex: 0x191512) : Color(wizardHex: 0xFBF8F3) }
    var well: Color { dark ? Color(wizardHex: 0x231F1A) : Color(wizardHex: 0xF3EDE4) }
    var raised: Color { dark ? Color(wizardHex: 0x2D2823) : Color(wizardHex: 0xFFFDFA) }
    var rule: Color { dark ? Color(wizardHex: 0x3B352F) : Color(wizardHex: 0xE5DDD1) }
    var ink: Color { dark ? Color(wizardHex: 0xF2ECE4) : Color(wizardHex: 0x1E1A17) }
    var ink2: Color { dark ? Color(wizardHex: 0xB5ACA2) : Color(wizardHex: 0x625950) }
    var ink3: Color { dark ? Color(wizardHex: 0x8C8379) : Color(wizardHex: 0x8A8075) }
    var accent: Color { BrandPalette.wrenOrange }
    /// Orange for text: 4.5:1 on cream, and readable on the dark paper.
    var accentText: Color { dark ? Color(wizardHex: 0xFF9C70) : Color(wizardHex: 0xB4461C) }
    var accentWash: Color { dark ? Color(wizardHex: 0x3D2A1F) : Color(wizardHex: 0xFFE9DD) }
    var keyEdge: Color { dark ? Color(wizardHex: 0x120F0D) : Color(wizardHex: 0xD9CFC2) }
    var accentEdge: Color { Color(wizardHex: 0xC8532A) }
    var success: Color { dark ? Color(wizardHex: 0x63C493) : Color(wizardHex: 0x1E7A4C) }
    var warning: Color { dark ? Color(wizardHex: 0xF2B14C) : Color(wizardHex: 0x9A5B00) }
    var danger: Color { dark ? Color(wizardHex: 0xF07B6E) : Color(wizardHex: 0xB3261E) }
}

extension Color {
    init(wizardHex hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Type scale on a 1.2 ratio from a 15 pt body.
private enum WizardType {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static let body = Font.system(size: 15)
    static let bodyStrong = Font.system(size: 15, weight: .semibold)
    static let small = Font.system(size: 12.5)
    static let smallStrong = Font.system(size: 12.5, weight: .semibold)
}

private enum WizardLayout {
    static let windowSize = CGSize(width: 880, height: 620)
    static let columnWidth: CGFloat = 352
    static let stageRadius: CGFloat = 20
    static let controlRadius: CGFloat = 10
}

// MARK: - View

struct OnboardingView: View {
    @ObservedObject var coordinator: DictationCoordinator
    let onFinish: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        // Input Monitoring needs Wren to restart, so the wizard saves where to continue.
        if let saved = RestartHelper.takeResumeStep(), let step = OnboardingStep(rawValue: saved) { return step }
        guard coordinator.config.hasCompletedOnboarding else {
            // Setup was never finished. Continue from the page the person left.
            if let last = RestartHelper.savedProgress(), let step = OnboardingStep(rawValue: last) { return step }
            return .welcome
        }
        if coordinator.effectiveAPIKey == nil { return .apiKey }
        if !coordinator.permissions.isMicrophoneGranted || !coordinator.permissions.accessibility { return .permissions }
        if !coordinator.permissions.inputMonitoring { return .inputMonitoring }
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

    private var theme: WizardTheme { WizardTheme(scheme: scheme) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            progressRule

            HStack(alignment: .top, spacing: 0) {
                leftColumn
                    .frame(width: WizardLayout.columnWidth)
                stagePanel
            }
        }
        .frame(width: WizardLayout.windowSize.width, height: WizardLayout.windowSize.height)
        .background(theme.paper)
        .foregroundStyle(theme.ink)
        .tint(theme.accent)
        .onAppear {
            apiKeyInput = coordinator.config.groqAPIKey
            coordinator.refreshPermissionsAndListener()
            if !coordinator.config.hasCompletedOnboarding { RestartHelper.saveProgress(step.rawValue) }
        }
        .onChange(of: step) { _, newStep in
            if !coordinator.config.hasCompletedOnboarding { RestartHelper.saveProgress(newStep.rawValue) }
        }
        .onReceive(refreshTimer) { _ in
            if step == .permissions || step == .inputMonitoring || step == .shortcut || step == .practice {
                coordinator.refreshPermissionsAndListener()
            }
        }
    }

    // MARK: Chrome

    /// Leaves room on the left for the window's own close and minimize buttons.
    private var topBar: some View {
        HStack(spacing: 10) {
            WrenBrandMark(size: 20)
            Text("Wren")
                .font(WizardType.display(16))
            Spacer()
            if step != .welcome && step != .done {
                Button {
                    go(-1)
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(WizardType.small)
                }
                .buttonStyle(WizardQuietButtonStyle())
                .keyboardShortcut("[", modifiers: .command)
            }
            Text("\(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
                .font(WizardType.small.monospacedDigit())
                .foregroundStyle(theme.ink2)
                .frame(minWidth: 44, alignment: .trailing)
                .accessibilityLabel("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
        }
        .padding(.leading, 84)
        .padding(.trailing, 28)
        .frame(height: 52)
    }

    private var progressRule: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(theme.rule)
                Rectangle()
                    .fill(theme.accent)
                    .frame(width: geo.size.width * max(0.02, step.progress))
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }

    private var stepTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .opacity.combined(with: .offset(y: 8)),
                removal: .opacity
            )
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 14) {
                    Text(copy.title)
                        .font(WizardType.display(step == .welcome ? 40 : 31))
                        .tracking(step == .welcome ? -0.8 : -0.5)
                        .lineSpacing(1)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle = copy.subtitle {
                        Text(subtitle)
                            .font(WizardType.body)
                            .foregroundStyle(theme.ink2)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                columnExtras
                    .padding(.top, 22)
                Spacer(minLength: 0)
            }
            .id(step)
            .transition(stepTransition)

            footer
        }
        .padding(.leading, 48)
        .padding(.trailing, 36)
        .padding(.top, 20)
        .padding(.bottom, 32)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Button(primaryTitle) { primaryAction() }
                .buttonStyle(WizardPrimaryButtonStyle())
                .disabled(!canContinue)
                .keyboardShortcut(.defaultAction)
            if let skip = skipTitle {
                Button(skip) { go(1) }
                    .buttonStyle(WizardQuietButtonStyle())
            }
            Spacer(minLength: 0)
        }
    }

    private var stagePanel: some View {
        ZStack {
            RoundedRectangle(cornerRadius: WizardLayout.stageRadius, style: .continuous)
                .fill(step == .practice ? theme.raised : theme.well)
            if step == .practice {
                RoundedRectangle(cornerRadius: WizardLayout.stageRadius, style: .continuous)
                    .strokeBorder(
                        coordinator.state.isRecording ? theme.accent : theme.rule,
                        lineWidth: coordinator.state.isRecording ? 2 : 1
                    )
            }
            stageContent
                .padding(step == .practice ? 0 : 36)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(step)
                .transition(stepTransition)
        }
        .clipShape(RoundedRectangle(cornerRadius: WizardLayout.stageRadius, style: .continuous))
        .padding(.top, 22)
        .padding(.trailing, 24)
        .padding(.bottom, 24)
        .animation(.easeOut(duration: 0.12), value: coordinator.state.isRecording)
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
        case .permissions where !corePermissionsGranted: return "Continue anyway"
        case .inputMonitoring where !coordinator.permissions.inputMonitoring: return "Continue anyway"
        case .practice where practiceText.isEmpty: return "Skip"
        default: return nil
        }
    }

    /// Microphone and Accessibility. Input Monitoring has its own page because it needs a restart.
    private var corePermissionsGranted: Bool {
        coordinator.permissions.isMicrophoneGranted && coordinator.permissions.accessibility
    }

    private var canContinue: Bool {
        switch step {
        case .apiKey: return coordinator.effectiveAPIKey != nil || !trimmedKey.isEmpty
        case .permissions: return corePermissionsGranted
        case .inputMonitoring: return coordinator.permissions.inputMonitoring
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
            RestartHelper.discardResumeStep()
            onFinish()
        default:
            go(1)
        }
    }

    private func go(_ delta: Int) {
        if step == .apiKey { persistAPIKeyIfChanged() }
        guard let next = OnboardingStep(rawValue: step.rawValue + delta) else { return }
        withAnimation(reduceMotion ? .linear(duration: 0.12) : .easeOut(duration: 0.28)) { step = next }
    }

    // MARK: Copy

    private var copy: (title: String, subtitle: String?) {
        let key = coordinator.config.hotkey.shortName
        switch step {
        case .welcome:
            return ("Welcome to Wren", "Hold a key, talk, and Wren types it for you, cleaned up, in any app.")
        case .apiKey:
            return ("Connect your free Groq key", "Wren sends your voice straight to Groq for transcription. There's no Wren account and no subscription. Groq's free tier covers everyday dictation.")
        case .permissions:
            return ("Let Wren do its job", "macOS asks you to allow each of these once. This list updates by itself when you switch one on.")
        case .inputMonitoring:
            return ("Let Wren see your shortcut", "This one takes a few more steps than the others, and Wren has to restart before it works.")
        case .microphone:
            return ("Test your microphone", "Built-in and wired microphones work best. Bluetooth headsets are often less clear.")
        case .shortcut:
            return ("Choose your shortcut", "You'll hold this key to talk. Caps Lock is easy to reach and you rarely need it for anything else.")
        case .practice:
            return ("Now try dictating this email", nil)
        case .mode:
            return ("Pick how Wren polishes your words", "You can switch modes any time from the menu bar.")
        case .languages:
            return ("Which languages do you speak?", "Pick one and Wren tells Whisper to expect it, which is more accurate. Pick several, or none, and Wren detects the language each time you talk.")
        case .nudge:
            return ("Get hours back every week", "Most people speak about three times faster than they type. Switch this on and Wren gives you a gentle reminder on days you haven't used your voice yet.")
        case .done:
            return ("You're all set", "Wren lives in your menu bar. Hold \(key) in any app to start.")
        }
    }

    // MARK: Left column extras

    @ViewBuilder
    private var columnExtras: some View {
        switch step {
        case .welcome:
            Text("Setup takes about two minutes.")
                .font(WizardType.small)
                .foregroundStyle(theme.ink2)
        case .permissions:
            if corePermissionsGranted {
                Label("Both are on.", systemImage: "checkmark.circle.fill")
                    .font(WizardType.smallStrong)
                    .foregroundStyle(theme.success)
            } else {
                Text("Switched one on and it's still unchecked? Give it a second. The list updates by itself.")
                    .font(WizardType.small)
                    .foregroundStyle(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .inputMonitoring:
            if coordinator.permissions.inputMonitoring {
                Label("Wren can see your shortcut.", systemImage: "checkmark.circle.fill")
                    .font(WizardType.smallStrong)
                    .foregroundStyle(theme.success)
            } else {
                Text("Wren remembers where you are, so the setup picks up again after the restart.")
                    .font(WizardType.small)
                    .foregroundStyle(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .microphone:
            fieldLabel("Microphone") {
                Picker("Microphone", selection: microphoneSelection) {
                    Text("System default (\(AudioDevices.defaultInputDeviceName() ?? "none"))").tag("")
                    ForEach(microphones) { mic in
                        Text(mic.name).tag(mic.uid)
                    }
                }
                .labelsHidden()
            }
        case .shortcut:
            fieldLabel("Shortcut") {
                HotkeyRecorder(
                    hotkey: coordinator.config.hotkey,
                    onChange: { hotkeySelection.wrappedValue = $0 },
                    onRecordingChange: { coordinator.isDictationSuspended = $0 || step == .shortcut }
                )
            }
        case .practice:
            practiceInstructions
        case .languages:
            Text(languageSummary)
                .font(WizardType.smallStrong)
                .foregroundStyle(theme.accentText)
                .fixedSize(horizontal: false, vertical: true)
        case .nudge:
            Toggle(isOn: nudgeBinding) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Remind me to use my voice").font(WizardType.bodyStrong)
                    Text("At most once a day, between 10 am and 6 pm. Turn it off any time in Settings.")
                        .font(WizardType.small)
                        .foregroundStyle(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)
        default:
            EmptyView()
        }
    }

    private func fieldLabel<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(WizardType.smallStrong)
                .foregroundStyle(theme.ink2)
            content()
                .frame(maxWidth: 260, alignment: .leading)
        }
    }

    // MARK: Stage

    @ViewBuilder
    private var stageContent: some View {
        switch step {
        case .welcome: welcomeStage
        case .apiKey: apiKeyStage
        case .permissions: permissionsStage
        case .inputMonitoring: inputMonitoringStage
        case .microphone: microphoneStage
        case .shortcut: shortcutStage
        case .practice: practiceStage
        case .mode: modeStage
        case .languages: languagesStage
        case .nudge: nudgeStage
        case .done: doneStage
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(WizardType.smallStrong)
            .foregroundStyle(theme.ink2)
    }

    private var hairline: some View {
        Rectangle().fill(theme.rule).frame(height: 1)
    }

    // MARK: 1. Welcome

    /// The product in one picture: the key you hold, what you say, what Wren types.
    private var welcomeStage: some View {
        let example = PromptPreset.allCases.first ?? coordinator.config.promptPreset
        return VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 14) {
                ShortcutKeycap(label: coordinator.config.hotkey.shortName, pressed: true, size: .small)
                Text("Hold to talk")
                    .font(WizardType.smallStrong)
                    .foregroundStyle(theme.ink2)
            }
            VStack(alignment: .leading, spacing: 8) {
                caption("You say")
                Text("“\(example.exampleBefore)”")
                    .font(WizardType.body)
                    .foregroundStyle(theme.ink2)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            hairline
            VStack(alignment: .leading, spacing: 8) {
                caption("Wren types")
                Text(example.exampleAfter)
                    .font(WizardType.display(28))
                    .tracking(-0.4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: 380, alignment: .leading)
    }

    // MARK: 2. API key

    private var trimmedKey: String {
        apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var apiKeyStage: some View {
        VStack(alignment: .leading, spacing: 16) {
            caption("Groq API key")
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
                .controlSize(.large)
                .accessibilityLabel("Groq API key")

                Button(showAPIKey ? "Hide" : "Show") { showAPIKey.toggle() }
                    .buttonStyle(WizardSecondaryButtonStyle())
                Button {
                    testAPIKey()
                } label: {
                    if keyTestStatus == .testing {
                        ProgressView().controlSize(.small).frame(width: 32)
                    } else {
                        Text("Test")
                    }
                }
                .buttonStyle(WizardSecondaryButtonStyle())
                .disabled(candidateKey.isEmpty || keyTestStatus == .testing)
            }
            .onChange(of: apiKeyInput) { _, _ in keyTestStatus = .idle }

            keyStatusLabel
                .frame(minHeight: 18, alignment: .leading)

            if coordinator.isUsingEnvironmentAPIKey && trimmedKey.isEmpty {
                Label("Found GROQ_API_KEY in your shell environment. Wren will use it.", systemImage: "info.circle")
                    .font(WizardType.small)
                    .foregroundStyle(theme.ink2)
            }

            hairline

            Button {
                NSWorkspace.shared.open(Self.groqKeysURL)
            } label: {
                Label("Get a free key at console.groq.com", systemImage: "arrow.up.right")
                    .font(WizardType.smallStrong)
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.accentText)

            Text("Saved only on this Mac, in ~/.config/wren/config.json.")
                .font(WizardType.small)
                .foregroundStyle(theme.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var keyStatusLabel: some View {
        switch keyTestStatus {
        case .idle:
            EmptyView()
        case .testing:
            Text("Checking…").font(WizardType.small).foregroundStyle(theme.ink2)
        case .verified:
            Label("Key works", systemImage: "checkmark.circle.fill")
                .font(WizardType.smallStrong)
                .foregroundStyle(theme.success)
        case .failed(let message):
            Label(message, systemImage: "xmark.circle.fill")
                .font(WizardType.small)
                .foregroundStyle(theme.danger)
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

    private var permissionsStage: some View {
        VStack(spacing: 0) {
            permissionRow(
                symbol: "mic",
                title: "Let Wren hear you",
                detail: "Records your voice only while you hold \(coordinator.config.hotkey.shortName).",
                granted: coordinator.permissions.isMicrophoneGranted,
                action: { coordinator.requestMicrophonePermission() }
            )
            hairline
            permissionRow(
                symbol: "text.cursor",
                title: "Let Wren type for you",
                detail: "Accessibility lets Wren paste the text where your cursor is.",
                granted: coordinator.permissions.accessibility,
                action: { coordinator.requestAccessibilityPermission() }
            )
        }
        .frame(maxWidth: .infinity)
    }

    private func permissionRow(symbol: String, title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(granted ? theme.success : theme.ink2)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(WizardType.bodyStrong)
                Text(detail)
                    .font(WizardType.small)
                    .foregroundStyle(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 20))
                    .foregroundStyle(theme.success)
                    .transition(.opacity)
            } else {
                Button("Allow", action: action)
                    .buttonStyle(WizardSecondaryButtonStyle())
            }
        }
        .padding(.vertical, 20)
        .animation(.easeOut(duration: 0.22), value: granted)
    }

    // MARK: 3b. Input Monitoring

    private var inputMonitoringStage: some View {
        InputMonitoringGuide(
            theme: theme,
            granted: coordinator.permissions.inputMonitoring,
            hotkey: coordinator.config.hotkey.shortName,
            resumeStep: OnboardingStep.microphone.rawValue,
            onAllow: { coordinator.requestInputMonitoringPermission() }
        )
    }

    // MARK: 4. Microphone

    private var microphoneStage: some View {
        VStack(spacing: 28) {
            Text("Say something. Do the bars move while you speak?")
                .font(WizardType.bodyStrong)
                .multilineTextAlignment(.center)
            LevelBars(level: coordinator.micTestLevel, active: coordinator.permissions.isMicrophoneGranted, theme: theme)
                .frame(height: 120)
            Group {
                if !coordinator.permissions.isMicrophoneGranted {
                    Text("Allow microphone access on the previous step first.")
                        .foregroundStyle(theme.warning)
                } else if let error = coordinator.micTestError {
                    Text(error).foregroundStyle(theme.danger)
                } else {
                    Text(" ")
                }
            }
            .font(WizardType.small)
            .multilineTextAlignment(.center)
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

    private var shortcutStage: some View {
        VStack(spacing: 30) {
            Text("Press \(coordinator.config.hotkey.displayName). Does the key light up?")
                .font(WizardType.bodyStrong)
                .multilineTextAlignment(.center)
            ShortcutKeycap(
                label: coordinator.config.hotkey.shortName,
                pressed: coordinator.isHotkeyPressed,
                size: .large
            )
            Group {
                if shortcutAnswer == false {
                    Text(shortcutHelp)
                        .font(WizardType.small)
                        .foregroundStyle(theme.ink2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Button("No, nothing happens") { shortcutAnswer = false }
                        .buttonStyle(WizardQuietButtonStyle())
                }
            }
            .frame(maxWidth: 360)
        }
        .onAppear { coordinator.isDictationSuspended = true }
        .onDisappear { coordinator.isDictationSuspended = false }
    }

    private var shortcutHelp: String {
        if !coordinator.permissions.inputMonitoring {
            return "Wren can't see key presses yet. Go back and allow Input Monitoring, then quit and reopen Wren."
        }
        return "Try another key on the left. If you remapped Caps Lock in System Settings › Keyboard › Modifier Keys, Right Option or Fn usually works."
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

    private var practiceInstructions: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                Text("Hold")
                KeyLabel(text: coordinator.config.hotkey.shortName, theme: theme)
                Text("to talk.")
            }
            .font(WizardType.body)
            .foregroundStyle(theme.ink2)
            Text("Read the gray text aloud, then release when you're done.")
                .font(WizardType.body)
                .foregroundStyle(theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, -8)

            Group {
                if !practiceText.isEmpty {
                    Label("That's it. Wren dropped the filler words and pasted clean text where your cursor was. It works the same in every app.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(theme.success)
                } else if coordinator.effectiveAPIKey == nil || !coordinator.permissions.allGranted {
                    Label("Dictation needs the Groq key and all three permissions from the earlier steps.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(theme.warning)
                } else {
                    Text("Double-tap \(coordinator.config.hotkey.shortName) instead to talk hands-free, then tap it again to finish. Esc cancels.")
                        .foregroundStyle(theme.ink2)
                }
            }
            .font(WizardType.small)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A compose sheet: no fake window chrome, just the fields of an email.
    private var practiceStage: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("New message").font(WizardType.smallStrong)
                Spacer()
                practiceStatus.font(WizardType.small)
            }
            .padding(.horizontal, 24)
            .frame(height: 48)
            hairline
            emailField("To", "Jamie Park")
            hairline
            emailField("Subject", "My first Wren message")
            hairline
            ZStack(alignment: .topLeading) {
                if practiceText.isEmpty {
                    Text(Self.practiceScript)
                        .font(.system(size: 15))
                        .foregroundStyle(theme.ink3)
                        .lineSpacing(4)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $practiceText)
                    .font(.system(size: 15))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .focused($practiceFocused)
                    .accessibilityLabel("Practice email body")
            }
            .padding(.horizontal, 19)
            .padding(.vertical, 12)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { practiceFocused = true }
        }
    }

    private func emailField(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(theme.ink2).frame(width: 56, alignment: .leading)
            Text(value)
        }
        .font(WizardType.small)
        .padding(.horizontal, 24)
        .frame(height: 40)
    }

    @ViewBuilder
    private var practiceStatus: some View {
        switch coordinator.state {
        case .recording:
            Label("Listening…", systemImage: "waveform")
                .foregroundStyle(theme.accentText)
        case .processing(let stage):
            Label(stage, systemImage: "ellipsis")
                .foregroundStyle(theme.ink2)
        case .error(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.warning)
                .lineLimit(1)
        case .idle:
            EmptyView()
        }
    }

    // MARK: 7. Mode

    private var modeStage: some View {
        VStack(spacing: 10) {
            ForEach(PromptPreset.allCases) { preset in
                modeRow(preset)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func modeRow(_ preset: PromptPreset) -> some View {
        let selected = coordinator.config.promptPreset == preset
        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                coordinator.setPromptPreset(preset)
            }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: preset.iconName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(selected ? theme.accentText : theme.ink2)
                        .frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(preset.displayName).font(WizardType.bodyStrong)
                        Text(preset.shortDescription)
                            .font(WizardType.small)
                            .foregroundStyle(theme.ink2)
                            .lineLimit(selected ? nil : 1)
                            .fixedSize(horizontal: false, vertical: selected)
                    }
                    Spacer(minLength: 8)
                    RadioDot(selected: selected, theme: theme)
                }
                if selected {
                    VStack(alignment: .leading, spacing: 6) {
                        caption("You say")
                        Text("“\(preset.exampleBefore)”")
                            .font(WizardType.small)
                            .foregroundStyle(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        caption("Wren types").padding(.top, 6)
                        Text(preset.exampleAfter)
                            .font(WizardType.smallStrong)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 32)
                    .transition(.opacity)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? theme.raised : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? theme.accent : theme.rule, lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: 8. Languages

    private var languagesStage: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(SpokenLanguage.all) { language in
                languageChip(language)
            }
        }
        .frame(maxWidth: .infinity)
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
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.nativeName).font(WizardType.bodyStrong)
                    Text(language.name).font(WizardType.small).foregroundStyle(theme.ink2)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accentText)
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? theme.accentWash : theme.raised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? theme.accent : Color.clear, lineWidth: 1.5)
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

    private var nudgeStage: some View {
        SpeedComparison(theme: theme)
            .frame(maxWidth: 380)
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

    private var doneStage: some View {
        let key = coordinator.config.hotkey.shortName
        return VStack(alignment: .leading, spacing: 0) {
            cheatRow(verb: "Hold", keys: [key], "Talk, then release to paste.")
            hairline
            cheatRow(verb: "Double-tap", keys: [key], "Talk hands-free. Tap again to paste.")
            hairline
            cheatRow(verb: "Press", keys: ["Esc"], "Cancel a recording.")
            hairline
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text("Your mode")
                    .font(WizardType.smallStrong)
                    .foregroundStyle(theme.ink2)
                    .frame(width: 150, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text(coordinator.config.promptPreset.displayName).font(WizardType.bodyStrong)
                    Text("Change it from the menu bar.").font(WizardType.small).foregroundStyle(theme.ink2)
                }
            }
            .padding(.vertical, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cheatRow(verb: String, keys: [String], _ text: String) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verb).font(WizardType.smallStrong).foregroundStyle(theme.ink2)
                HStack(spacing: 6) {
                    ForEach(keys, id: \.self) { KeyLabel(text: $0, theme: theme).fixedSize() }
                }
            }
            .frame(width: 150, alignment: .leading)
            Text(text).font(WizardType.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 18)
    }
}

// MARK: - Components

private struct WizardPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let theme = WizardTheme(scheme: scheme)
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 20)
            .frame(height: 40)
            .foregroundStyle(theme.paper)
            .background(
                RoundedRectangle(cornerRadius: WizardLayout.controlRadius, style: .continuous)
                    .fill(theme.ink)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// Outlined: a border, no fill change, never louder than the primary.
private struct WizardSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let theme = WizardTheme(scheme: scheme)
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed ? theme.well : theme.raised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(theme.rule)
            )
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Rectangle())
    }
}

/// Text only: Back, Skip and help links.
private struct WizardQuietButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let theme = WizardTheme(scheme: scheme)
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(configuration.isPressed ? theme.ink : theme.ink2)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
    }
}

private struct RadioDot: View {
    let selected: Bool
    let theme: WizardTheme

    var body: some View {
        ZStack {
            Circle().strokeBorder(selected ? theme.accent : theme.rule, lineWidth: 1.5)
            if selected {
                Circle().fill(theme.accent).padding(5)
            }
        }
        .frame(width: 18, height: 18)
    }
}

/// A small keycap for key names inside text and lists.
private struct KeyLabel: View {
    let text: String
    let theme: WizardTheme

    var body: some View {
        Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(theme.raised)
                    .shadow(color: theme.keyEdge, radius: 0, y: 1.5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(theme.rule)
            )
            .padding(.bottom, 1.5)
    }
}

/// Bars that rise from left to right with the mic level.
private struct LevelBars: View {
    let level: Float
    let active: Bool
    let theme: WizardTheme

    private let count = 18

    var body: some View {
        HStack(alignment: .center, spacing: 7) {
            ForEach(0..<count, id: \.self) { index in
                let threshold = Float(index) / Float(count)
                let lit = active && level > threshold
                Capsule()
                    .fill(lit ? theme.accent : theme.rule)
                    .frame(width: 8, height: barHeight(index))
            }
        }
        .animation(.easeOut(duration: 0.08), value: level)
        .accessibilityElement()
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(Int(level * 100)) percent")
    }

    /// A gentle arch so the row reads as a voice shape, tallest in the middle.
    private func barHeight(_ index: Int) -> CGFloat {
        let middle = Double(count - 1) / 2
        let distance = abs(Double(index) - middle) / middle
        return 28 + CGFloat((1 - distance * distance) * 84)
    }
}

/// The shortcut key with a visible edge. While held, the face lights orange and sinks.
private struct ShortcutKeycap: View {
    enum Size { case small, large }

    let label: String
    let pressed: Bool
    var size: Size = .large

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        let large = size == .large
        let radius: CGFloat = large ? 16 : 10
        let depth: CGFloat = large ? 6 : 4
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        Text(label)
            .font(.system(size: large ? 28 : 15, weight: .semibold, design: .rounded))
            .foregroundStyle(pressed ? Color.white : theme.ink)
            .padding(.horizontal, large ? 28 : 14)
            .frame(minWidth: large ? 200 : 96, minHeight: large ? 96 : 42)
            .background(shape.fill(pressed ? theme.accent : theme.raised))
            .overlay(shape.strokeBorder(pressed ? theme.accentEdge : theme.rule, lineWidth: 1))
            .offset(y: pressed ? depth - 2 : 0)
            .background(
                shape
                    .fill(pressed ? theme.accentEdge : theme.keyEdge)
                    .offset(y: depth)
            )
            .padding(.bottom, depth)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .accessibilityLabel("\(label) key")
            .accessibilityValue(pressed ? "Pressed" : "Not pressed")
    }
}

/// Typing vs. speaking speed. Typical figures: about 40 words a minute typed, 130 spoken.
private struct SpeedComparison: View {
    let theme: WizardTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            row(label: "Typing", symbol: "keyboard", value: "~40", fraction: 40.0 / 130.0, highlighted: false)
            row(label: "Speaking", symbol: "mic", value: "~130", fraction: 1, highlighted: true)
            Text("Words per minute, typical")
                .font(WizardType.small)
                .foregroundStyle(theme.ink2)
        }
    }

    private func row(label: String, symbol: String, value: String, fraction: CGFloat, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(label, systemImage: symbol)
                    .font(WizardType.bodyStrong)
                    .foregroundStyle(highlighted ? theme.ink : theme.ink2)
                Spacer()
                Text(value)
                    .font(WizardType.display(34).monospacedDigit())
                    .foregroundStyle(highlighted ? theme.accentText : theme.ink2)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.rule)
                    Capsule()
                        .fill(highlighted ? theme.accent : theme.ink3)
                        .frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 12)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): about \(value.dropFirst()) words a minute")
    }
}
