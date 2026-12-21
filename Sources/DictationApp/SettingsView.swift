import DictationCore
import SwiftUI

enum SettingsTab: Hashable, CaseIterable {
    case home
    case history
    case prompt
    case hotkey
    case general
    case permissions

    /// Home and History show information. The other tabs edit settings and use the Save bar.
    var isEditable: Bool {
        switch self {
        case .home, .history, .permissions: return false
        default: return true
        }
    }
}

struct SettingsView: View {
    @ObservedObject var coordinator: DictationCoordinator
    @ObservedObject var navigation: SettingsNavigationState
    @ObservedObject var account: AccountStore

    @State private var draft: AppConfig
    @State private var vocabularyText: String
    @State private var showAPIKey = false
    @State private var saveMessage: String?
    @State private var saveIsError = false
    @State private var showCustomPrompt = false
    @State private var showLogin = false
    @Environment(\.colorScheme) private var colorScheme

    private var theme: WizardTheme { WizardTheme(scheme: colorScheme) }

    init(coordinator: DictationCoordinator, navigation: SettingsNavigationState, account: AccountStore) {
        self.coordinator = coordinator
        self.navigation = navigation
        self.account = account
        let current = coordinator.config
        self._draft = State(initialValue: current)
        self._vocabularyText = State(initialValue: PromptBuilder.formatVocabulary(current.customVocabulary))
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(theme.rule).frame(width: 1)
            VStack(spacing: 0) {
                if showLoginPage {
                    LoginPage(account: account) { showLogin = false }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if navigation.selectedTab != .home {
                                Text(title(for: navigation.selectedTab))
                                    .font(.system(size: 26, weight: .semibold, design: .serif))
                                    .padding(.bottom, 2)
                            }
                            switch navigation.selectedTab {
                            case .home:
                                HomePage(coordinator: coordinator, history: coordinator.history) { tab in
                                    withAnimation(.easeOut(duration: 0.15)) { navigation.selectedTab = tab }
                                }
                            case .history: HistoryPage(coordinator: coordinator, history: coordinator.history)
                            case .general: generalTab
                            case .prompt: promptTab
                            case .hotkey: hotkeyTab
                            case .permissions: permissionsTab
                            }
                        }
                        .padding(.horizontal, 32)
                        .padding(.top, 34)
                        .padding(.bottom, 24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if navigation.selectedTab.isEditable {
                        Rectangle().fill(theme.rule).frame(height: 1)
                        footer
                    }
                }
            }
        }
        .frame(width: 940, height: 640)
        .background(theme.paper)
        .foregroundStyle(theme.ink)
        .tint(theme.accent)
        .toggleStyle(WrenToggleStyle())
        .onAppear {
            syncFromCoordinator()
            coordinator.refreshPermissionsAndListener()
        }
        .onChange(of: coordinator.config) { _, newConfig in
            draft = newConfig
            vocabularyText = PromptBuilder.formatVocabulary(newConfig.customVocabulary)
        }
    }

    /// The login page shows by itself the first time the window opens, until the person signs in
    /// or chooses to continue without an account. After that it only shows when asked for.
    private var showLoginPage: Bool {
        showLogin || !account.hasSeenLogin
    }

    // MARK: Chrome

    private func title(for tab: SettingsTab) -> String {
        switch tab {
        case .home: return "Home"
        case .history: return "History"
        case .general: return "General"
        case .prompt: return "Modes & Dictionary"
        case .hotkey: return "Hotkey"
        case .permissions: return "Permissions"
        }
    }

    private func icon(for tab: SettingsTab) -> String {
        switch tab {
        case .home: return "house.fill"
        case .history: return "clock.fill"
        case .general: return "gearshape.fill"
        case .prompt: return "text.quote"
        case .hotkey: return "keyboard.fill"
        case .permissions: return "lock.shield.fill"
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                WrenBrandMark(size: 26)
                Text("Wren").font(.system(size: 17, weight: .semibold, design: .serif))
            }
            .padding(.horizontal, 10)
            .padding(.top, 38)
            .padding(.bottom, 18)

            navRow(.home)
            navRow(.history)
            sidebarHeading("Dictation")
            navRow(.prompt)
            navRow(.hotkey)
            sidebarHeading("App")
            navRow(.general)
            navRow(.permissions)

            Spacer()
            profileRow
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(width: 214)
        .background(theme.well)
    }

    private func sidebarHeading(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(theme.ink3)
            .padding(.horizontal, 10)
            .padding(.top, 16)
            .padding(.bottom, 4)
    }

    private func navRow(_ tab: SettingsTab) -> some View {
        SidebarRow(
            title: title(for: tab),
            systemImage: icon(for: tab),
            isSelected: navigation.selectedTab == tab && !showLoginPage
        ) {
            withAnimation(.easeOut(duration: 0.15)) {
                showLogin = false
                navigation.selectedTab = tab
            }
        }
    }

    private var profileRow: some View {
        Button { showLogin = true } label: {
            HStack(spacing: 10) {
                if let profile = account.account {
                    AvatarView(account: profile, size: 32)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(profile.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        Text(profile.email).font(.system(size: 11)).foregroundStyle(theme.ink3).lineLimit(1)
                    }
                } else {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(theme.ink3)
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Sign in").font(.system(size: 12.5, weight: .semibold))
                        Text("Optional").font(.system(size: 11)).foregroundStyle(theme.ink3)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.rule, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let saveMessage {
                Label(saveMessage, systemImage: saveIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(saveIsError ? BrandPalette.amber : BrandPalette.emerald)
                    .lineLimit(1)
            } else {
                Text(coordinator.configStore.activeConfigURL(for: draft).path)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("Save") { saveSettings() }
                .keyboardShortcut("s", modifiers: [.command])
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 12)
    }

    // MARK: General

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionCard(title: "Groq API", subtitle: "Used for Whisper transcription and LLM cleanup.") {
                HStack(spacing: 8) {
                    if showAPIKey {
                        TextField("gsk_...", text: $draft.groqAPIKey).textFieldStyle(.roundedBorder)
                    } else {
                        SecureField("gsk_...", text: $draft.groqAPIKey).textFieldStyle(.roundedBorder)
                    }
                    Button(showAPIKey ? "Hide" : "Show") { showAPIKey.toggle() }
                        .controlSize(.small)
                }
                if draft.isUsingEnvironmentAPIKey() {
                    StatusPill(text: "Using GROQ_API_KEY from environment", systemImage: "checkmark.circle.fill", color: BrandPalette.emerald)
                } else if draft.resolvedAPIKey() == nil {
                    StatusPill(text: "Add a Groq API key or export GROQ_API_KEY", systemImage: "exclamationmark.circle", color: BrandPalette.amber)
                }
            }

            SectionCard(title: "Transcription & Cleanup") {
                labeledField("Whisper model") {
                    TextField("Whisper Model", text: $draft.whisperModel)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }
                labeledField("Languages you speak (one: Whisper expects it; several or none: auto-detect)") {
                    Menu(languagesMenuTitle) {
                        ForEach(SpokenLanguage.all) { language in
                            Toggle("\(language.name) · \(language.nativeName)", isOn: languageBinding(language.code))
                        }
                    }
                    .frame(maxWidth: 320, alignment: .leading)
                }
                Toggle("Enable LLM cleanup", isOn: $draft.enableLLMCleanup)
                if draft.enableLLMCleanup {
                    labeledField("Cleanup model") {
                        TextField("Cleanup Model", text: $draft.cleanupModel)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    }
                }
                Toggle("Append trailing space after pasted text", isOn: $draft.appendTrailingSpace)
            }

            SectionCard(title: "Microphone & Reminders") {
                labeledField("Microphone") {
                    Picker("Microphone", selection: $draft.inputDeviceUID) {
                        Text("System default (\(AudioDevices.defaultInputDeviceName() ?? "none"))").tag("")
                        ForEach(AudioDevices.inputDevices()) { mic in
                            Text(mic.name).tag(mic.uid)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 320, alignment: .leading)
                }
                Toggle("Remind me to use my voice (at most once a day, 10 am to 6 pm)", isOn: $draft.enableVoiceNudges)
            }

            SectionCard(title: "Config & Sync") {
                Toggle("Sync config via iCloud Drive", isOn: $draft.useICloudSync)
                Text(
                    coordinator.configStore.isICloudDriveAvailable
                        ? "~/Library/Mobile Documents/com~apple~CloudDocs/Wren/config.json"
                        : "iCloud Drive not detected. Local config: ~/.config/wren/config.json"
                )
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
            }
        }
    }

    private var languagesMenuTitle: String {
        let names = draft.languages.compactMap { SpokenLanguage.named($0)?.name }
        return names.isEmpty ? "Auto-detect" : names.joined(separator: ", ")
    }

    private func languageBinding(_ code: String) -> Binding<Bool> {
        Binding(
            get: { draft.languages.contains(code) },
            set: { on in
                if on {
                    if !draft.languages.contains(code) { draft.languages.append(code) }
                } else {
                    draft.languages.removeAll { $0 == code }
                }
            }
        )
    }

    private func labeledField<Field: View>(_ label: String, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            field()
        }
    }

    // MARK: Modes & Dictionary

    private var promptTab: some View {
        let usingCustom = !draft.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 16) {
            SectionCard(title: "Mode", subtitle: "Choose how Wren polishes what you say.") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(PromptPreset.allCases) { preset in
                        ModeCard(
                            title: preset.displayName,
                            systemImage: preset.iconName,
                            accent: preset.accentColor,
                            badge: preset.compactBadge,
                            before: preset.exampleBefore,
                            after: preset.exampleAfter,
                            isSelected: !usingCustom && draft.promptPreset == preset
                        ) {
                            draft.promptPreset = preset
                            draft.customPrompt = ""
                        }
                    }
                }
                if usingCustom {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill").foregroundStyle(theme.warning)
                        Text("Your custom prompt is on, so it replaces these modes.")
                            .font(.system(size: 12))
                        Spacer()
                        Button("Use a mode instead") {
                            draft.customPrompt = ""
                            showCustomPrompt = false
                        }
                        .controlSize(.small)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { showCustomPrompt.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .rotationEffect(.degrees(showCustomPrompt ? 90 : 0))
                            .foregroundStyle(.secondary)
                        Text("Custom prompt (advanced)").font(.system(size: 13, weight: .semibold))
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showCustomPrompt {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Write your own cleanup instructions. Any text here overrides the modes above. Clear it to go back.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextEditor(text: $draft.customPrompt)
                            .font(.system(size: 12, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(height: 130)
                            .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.rule, lineWidth: 1))
                    }
                    .padding(.top, 10)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
            .onAppear { showCustomPrompt = usingCustom }

            SectionCard(
                title: "Custom Dictionary",
                subtitle: "Type names, product words and acronyms that Wren often gets wrong. Put a comma or a new line between words. Wren uses your spelling."
            ) {
                TextEditor(text: $vocabularyText)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 100)
                    .overlay(alignment: .topLeading) {
                        if vocabularyText.isEmpty {
                            Text("Example:\nKubernetes, Supabase, Dr. Okonkwo, Wren")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 14)
                                .allowsHitTesting(false)
                        }
                    }
                    .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.rule, lineWidth: 1))
            }
        }
    }

    // MARK: Hotkey & Hands-Free

    private var hotkeyTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                GestureCard(
                    keycap: coordinator.config.hotkey.shortName,
                    symbol: coordinator.config.hotkey.symbol,
                    gesture: "Hold",
                    title: "Push-to-Talk",
                    detail: "Hold to record, release to paste.",
                    accent: BrandPalette.wrenOrange,
                    taps: 1
                )
                GestureCard(
                    keycap: coordinator.config.hotkey.shortName,
                    symbol: coordinator.config.hotkey.symbol,
                    gesture: "2× Tap",
                    title: "Hands-Free Lock",
                    detail: draft.enableDoubleTapHandsFree
                        ? "Double-tap to lock. Tap again or Stop to paste. Esc cancels."
                        : "Turned off. Enable below.",
                    accent: BrandPalette.amber,
                    taps: 2
                )
                .opacity(draft.enableDoubleTapHandsFree ? 1 : 0.5)
            }

            SectionCard(title: "Hotkey") {
                HotkeyRecorder(
                    hotkey: coordinator.config.hotkey,
                    onChange: { newKey in
                        // Applies right away. The Save button is for the other settings.
                        var updated = coordinator.config
                        updated.hotkey = newKey
                        _ = coordinator.saveConfig(updated)
                        draft.hotkey = newKey
                    },
                    onRecordingChange: { coordinator.isDictationSuspended = $0 }
                )

                Toggle("Double-tap hotkey for Hands-Free mode", isOn: $draft.enableDoubleTapHandsFree)

                if coordinator.config.hotkey == .capsLock {
                    Text("Caps Lock state is cleared after release. Works best when System Settings → Keyboard → Modifier Keys keeps Caps Lock set to Caps Lock.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                HStack {
                    StatusPill(
                        text: coordinator.isHotkeyListenerActive ? "Global listener active" : "Listener waiting for permissions",
                        systemImage: coordinator.isHotkeyListenerActive ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                        color: coordinator.isHotkeyListenerActive ? BrandPalette.emerald : BrandPalette.amber
                    )
                    Spacer()
                    Text("Taps < \(Int(draft.minimumRecordingDuration * 1000))ms ignored")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Permissions

    private var permissionsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Wren needs three permissions for hold-to-talk dictation and typing into other apps.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            PermissionCard(
                title: "Microphone",
                systemImage: "mic.fill",
                detail: "Captures speech while holding your dictation hotkey.",
                isGranted: coordinator.permissions.isMicrophoneGranted,
                onRequest: { coordinator.requestMicrophonePermission() },
                onOpenSettings: { PermissionsManager.openMicrophoneSettings() }
            )
            PermissionCard(
                title: "Accessibility",
                systemImage: "accessibility",
                detail: "Pastes cleaned text into your active app via Cmd+V.",
                isGranted: coordinator.permissions.accessibility,
                onRequest: { coordinator.requestAccessibilityPermission() },
                onOpenSettings: { PermissionsManager.openAccessibilitySettings() }
            )

            if coordinator.permissions.inputMonitoring {
                PermissionCard(
                    title: "Input Monitoring",
                    systemImage: "keyboard",
                    detail: "Lets Wren see your hotkey in any app.",
                    isGranted: true,
                    onRequest: {},
                    onOpenSettings: { PermissionsManager.openInputMonitoringSettings() }
                )
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Input Monitoring")
                        .font(.system(size: 13, weight: .semibold))
                    InputMonitoringGuide(
                        theme: theme,
                        granted: false,
                        hotkey: coordinator.config.hotkey.shortName,
                        onAllow: { coordinator.requestInputMonitoringPermission() }
                    )
                }
                .padding(.top, 6)
            }

            HStack {
                Text("After toggling a permission in System Settings, click Refresh or relaunch the app.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh Status") { coordinator.refreshPermissionsAndListener() }
                    .controlSize(.small)
            }
        }
    }

    private func syncFromCoordinator() {
        draft = coordinator.config
        vocabularyText = PromptBuilder.formatVocabulary(coordinator.config.customVocabulary)
    }

    private func saveSettings() {
        var updated = draft
        updated.whisperModel = updated.whisperModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.whisperModel.isEmpty {
            updated.whisperModel = AppConfig.defaultWhisperModel
        }
        updated.cleanupModel = updated.cleanupModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.cleanupModel.isEmpty {
            updated.cleanupModel = AppConfig.defaultCleanupModel
        }
        updated.language = updated.language.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.customVocabulary = PromptBuilder.parseVocabulary(from: vocabularyText)

        if let error = coordinator.saveConfig(updated) {
            saveMessage = error
            saveIsError = true
        } else {
            draft = updated
            vocabularyText = PromptBuilder.formatVocabulary(updated.customVocabulary)
            saveMessage = "Settings saved"
            saveIsError = false
        }
    }
}

// MARK: - Sidebar Row

private struct SidebarRow: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? theme.accentText : theme.ink3)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? theme.ink : theme.ink2)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? theme.raised : (hovering ? theme.raised.opacity(0.55) : .clear))
                    .shadow(color: .black.opacity(isSelected ? 0.06 : 0), radius: 4, x: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? theme.rule : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Mode Card

private struct ModeCard: View {
    let title: String
    let systemImage: String
    let accent: Color
    let badge: String
    let before: String
    let after: String
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 26, height: 26)
                        .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(badge)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.14), in: Capsule())
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(before)
                        .foregroundStyle(.secondary)
                        .strikethrough(false)
                    HStack(alignment: .top, spacing: 4) {
                        Text("→").foregroundStyle(accent)
                        Text(after).foregroundStyle(.primary)
                    }
                }
                .font(.system(size: 10.5, design: .monospaced))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .padding(12)
            .cardSurface(cornerRadius: 12, highlight: isSelected ? theme.accent : (hovering ? theme.accent.opacity(0.4) : nil))
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(theme.accent)
                        .background(Circle().fill(theme.paper))
                        .offset(x: 5, y: -5)
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isSelected)
    }
}

// MARK: - Gesture Card

private struct GestureCard: View {
    let keycap: String
    let symbol: String
    let gesture: String
    let title: String
    let detail: String
    let accent: Color
    let taps: Int
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<taps, id: \.self) { _ in
                    KeycapView(label: symbol, accent: accent, pressed: pulse)
                }
            }
            .frame(height: 56)

            Text("\(gesture) \(keycap)")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(accent)
            VStack(spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .cardSurface()
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}
