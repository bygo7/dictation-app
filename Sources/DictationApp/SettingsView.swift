import DictationCore
import SwiftUI

enum SettingsTab: Hashable {
    case general
    case prompt
    case permissions
}

struct SettingsView: View {
    @ObservedObject var coordinator: DictationCoordinator
    @ObservedObject var navigation: SettingsNavigationState

    @State private var draft: AppConfig
    @State private var vocabularyText: String
    @State private var showAPIKey = false
    @State private var saveMessage: String?
    @State private var saveIsError = false

    init(coordinator: DictationCoordinator, navigation: SettingsNavigationState) {
        self.coordinator = coordinator
        self.navigation = navigation
        let current = coordinator.config
        self._draft = State(initialValue: current)
        self._vocabularyText = State(initialValue: PromptBuilder.formatVocabulary(current.customVocabulary))
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $navigation.selectedTab) {
                generalTab
                    .tabItem { Label("General", systemImage: "gearshape") }
                    .tag(SettingsTab.general)

                promptTab
                    .tabItem { Label("Prompt & Dictionary", systemImage: "text.quote") }
                    .tag(SettingsTab.prompt)

                permissionsTab
                    .tabItem { Label("Permissions", systemImage: "lock.shield") }
                    .tag(SettingsTab.permissions)
            }
            .padding(.top, 12)
            .padding(.horizontal, 16)

            Divider()

            HStack(spacing: 12) {
                if let saveMessage {
                    Label(
                        saveMessage,
                        systemImage: saveIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(saveIsError ? .orange : .green)
                    .lineLimit(1)
                } else {
                    Text(coordinator.configStore.activeConfigURL(for: draft).path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Button("Save") {
                    saveSettings()
                }
                .keyboardShortcut("s", modifiers: [.command])
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 540, height: 510)
        .onAppear {
            syncFromCoordinator()
            coordinator.refreshPermissionsAndListener()
        }
        .onChange(of: coordinator.config) { _, newConfig in
            draft = newConfig
            vocabularyText = PromptBuilder.formatVocabulary(newConfig.customVocabulary)
        }
    }

    private var generalTab: some View {
        Form {
            Section("Groq API") {
                HStack(spacing: 8) {
                    if showAPIKey {
                        TextField("gsk_...", text: $draft.groqAPIKey)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField("gsk_...", text: $draft.groqAPIKey)
                            .textFieldStyle(.roundedBorder)
                    }
                    Button(showAPIKey ? "Hide" : "Show") {
                        showAPIKey.toggle()
                    }
                    .controlSize(.small)
                }

                if draft.isUsingEnvironmentAPIKey() {
                    Label("Using GROQ_API_KEY from environment", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else if draft.resolvedAPIKey() == nil {
                    Label("Add a Groq API key or export GROQ_API_KEY", systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Hotkey & Hands-Free") {
                Picker("Hotkey", selection: $draft.hotkey) {
                    ForEach(HotkeyOption.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .pickerStyle(.menu)

                Toggle("Double-tap hotkey for Hands-Free mode", isOn: $draft.enableDoubleTapHandsFree)

                if draft.enableDoubleTapHandsFree {
                    Text("Double-tap \(draft.hotkey.shortName) within 0.4s to lock recording hands-free. Tap again or click Stop to paste; press Esc to cancel.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if draft.hotkey == .capsLock {
                    Text("Caps Lock lock state is cleared automatically after release. Works best when System Settings → Keyboard → Modifier Keys keeps Caps Lock set to Caps Lock (default).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Label(
                        coordinator.isHotkeyListenerActive ? "Global listener active" : "Listener waiting for permissions",
                        systemImage: coordinator.isHotkeyListenerActive ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(coordinator.isHotkeyListenerActive ? .green : .orange)
                    Spacer()
                    Text("Taps < \(Int(draft.minimumRecordingDuration * 1000))ms ignored")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Transcription & Cleanup") {
                TextField("Whisper Model", text: $draft.whisperModel)
                    .textFieldStyle(.roundedBorder)

                TextField("Language Hint (optional, e.g. en, ko)", text: $draft.language)
                    .textFieldStyle(.roundedBorder)

                Toggle("Enable LLM Cleanup", isOn: $draft.enableLLMCleanup)

                Toggle("Append trailing space after pasted text", isOn: $draft.appendTrailingSpace)

                if draft.enableLLMCleanup {
                    TextField("Cleanup Model", text: $draft.cleanupModel)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Section("Config & Sync") {
                Toggle("Sync config via iCloud Drive", isOn: $draft.useICloudSync)
                Text(
                    coordinator.configStore.isICloudDriveAvailable
                        ? "iCloud path: ~/Library/Mobile Documents/com~apple~CloudDocs/CapsFlow/config.json"
                        : "iCloud Drive not detected on this Mac. Local config: ~/.config/capsflow/config.json"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var promptTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Prompt Mode Preset", selection: $draft.promptPreset) {
                    ForEach(PromptPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .pickerStyle(.segmented)

                Text(draft.promptPreset.shortDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Custom Cleanup System Prompt (Optional)")
                        .font(.headline)
                    Spacer()
                    Button("Use Preset Default") {
                        draft.customPrompt = ""
                    }
                    .controlSize(.small)
                }

                Text("Leave empty to use the selected preset (\(draft.promptPreset.displayName)). Non-empty text overrides the preset.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextEditor(text: $draft.customPrompt)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 125)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Custom Dictionary / Vocabulary")
                    .font(.headline)
                Text("Comma or newline separated terms (names, frameworks, acronyms). Sent to both Whisper and LLM cleanup.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextEditor(text: $vocabularyText)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 95)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
            }

            Spacer()
        }
        .padding(.vertical, 8)
    }

    private var permissionsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("macOS requires three permissions for global hold-to-talk dictation and auto-pasting.")
                .font(.callout)
                .foregroundStyle(.secondary)

            PermissionRow(
                title: "Microphone",
                detail: "Captures speech while holding your dictation hotkey.",
                isGranted: coordinator.permissions.isMicrophoneGranted,
                onRequest: { coordinator.requestMicrophonePermission() },
                onOpenSettings: { PermissionsManager.openMicrophoneSettings() }
            )

            PermissionRow(
                title: "Input Monitoring",
                detail: "Detects your global hold-to-talk modifier key from any app.",
                isGranted: coordinator.permissions.inputMonitoring,
                onRequest: { coordinator.requestInputMonitoringPermission() },
                onOpenSettings: { PermissionsManager.openInputMonitoringSettings() }
            )

            PermissionRow(
                title: "Accessibility",
                detail: "Pastes cleaned text into your active app via Cmd+V.",
                isGranted: coordinator.permissions.accessibility,
                onRequest: { coordinator.requestAccessibilityPermission() },
                onOpenSettings: { PermissionsManager.openAccessibilitySettings() }
            )

            Spacer()

            HStack {
                Text("After toggling Accessibility or Input Monitoring in System Settings, click Refresh (or relaunch the app).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh Status") {
                    coordinator.refreshPermissionsAndListener()
                }
            }
        }
        .padding(.vertical, 10)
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

private struct PermissionRow: View {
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
