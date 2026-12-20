import Combine
import Foundation

public enum DictationState: Equatable, Sendable {
    case idle
    case recording(handsFree: Bool)
    case processing(stage: String)
    case error(message: String)

    public var isRecording: Bool {
        if case .recording = self { return true }
        return false
    }

    public var isHandsFreeRecording: Bool {
        if case .recording(let handsFree) = self { return handsFree }
        return false
    }
}

@MainActor
public final class DictationCoordinator: ObservableObject {
    @Published public private(set) var state: DictationState = .idle
    @Published public private(set) var audioLevel: Float = 0.0
    @Published public private(set) var permissions: PermissionSnapshot
    @Published public private(set) var isHotkeyListenerActive: Bool = false
    @Published public private(set) var lastTranscript: String = ""
    @Published public private(set) var lastError: String?
    @Published public var config: AppConfig
    /// Finished dictations, newest first. Home and History read from this.
    public let history = HistoryStore()
    /// True while the user holds the hotkey. Drives the onboarding shortcut test.
    @Published public private(set) var isHotkeyPressed: Bool = false
    /// Live level from the onboarding mic test, 0...1.
    @Published public private(set) var micTestLevel: Float = 0
    @Published public private(set) var micTestError: String?
    /// When the last dictation was pasted. Drives the voice nudge.
    @Published public private(set) var lastDictationAt: Date?
    /// While true, hotkey gestures do not start recordings (the shortcut test uses this).
    public var isDictationSuspended: Bool = false {
        didSet { if isDictationSuspended { hotkeyListener.resetGestureState() } }
    }

    public let configStore: ConfigStore

    private let audioRecorder: AudioRecorder
    private let hotkeyListener: HotkeyListener
    private let groqClient: GroqClient
    private let clipboardPaster: ClipboardPaster
    private var errorDismissTask: Task<Void, Never>?
    private var activePipelineTask: Task<Void, Never>?
    private let micLevelMonitor = MicLevelMonitor()

    public init(
        configStore: ConfigStore = ConfigStore(),
        groqClient: GroqClient = GroqClient(),
        audioRecorder: AudioRecorder = AudioRecorder(),
        clipboardPaster: ClipboardPaster? = nil
    ) {
        self.configStore = configStore
        self.groqClient = groqClient
        self.audioRecorder = audioRecorder
        self.clipboardPaster = clipboardPaster ?? ClipboardPaster()

        let loadedConfig = configStore.load()
        self.config = loadedConfig
        self.permissions = PermissionsManager.currentStatus()
        self.hotkeyListener = HotkeyListener(
            hotkey: loadedConfig.hotkey,
            enableDoubleTapHandsFree: loadedConfig.enableDoubleTapHandsFree
        )

        self.audioRecorder.onAudioLevel = { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self, self.state.isRecording else { return }
                self.audioLevel = (self.audioLevel * 0.55) + (level * 0.45)
            }
        }

        self.hotkeyListener.onKeyDown = { [weak self] in
            Task { @MainActor [weak self] in self?.isHotkeyPressed = true }
        }
        self.hotkeyListener.onKeyUp = { [weak self] in
            Task { @MainActor [weak self] in self?.isHotkeyPressed = false }
        }

        self.hotkeyListener.onGestureAction = { [weak self] action in
            Task { @MainActor [weak self] in
                self?.handleGestureAction(action)
            }
        }
    }

    public func start() {
        // macOS lists an app under Input Monitoring only after the app asks for it once.
        // Ask at launch, without opening System Settings, so Wren is always in the list
        // and the user only has to switch it on.
        if !PermissionsManager.isInputMonitoringGranted() {
            PermissionsManager.requestInputMonitoring(openSettingsIfDenied: false)
        }
        refreshPermissionsAndListener()
    }

    public func stop() {
        stopMicTest()
        errorDismissTask?.cancel()
        activePipelineTask?.cancel()
        audioRecorder.cancel()
        hotkeyListener.stop()
        isHotkeyListenerActive = false
    }

    public func refreshPermissionsAndListener() {
        permissions = PermissionsManager.currentStatus()
        if !hotkeyListener.isRunning {
            isHotkeyListenerActive = hotkeyListener.start()
        } else if permissions.accessibility && !hotkeyListener.isActiveEventTap {
            hotkeyListener.stop()
            isHotkeyListenerActive = hotkeyListener.start()
        } else {
            isHotkeyListenerActive = true
        }
        // Once Input Monitoring is granted, start() also starts the Caps Lock keyboard
        // monitor if it isn't running yet (start() is safe to call again).
        if permissions.inputMonitoring && hotkeyListener.isRunning {
            _ = hotkeyListener.start()
        }
    }

    public func saveConfig(_ updated: AppConfig) -> String? {
        do {
            try configStore.save(updated)
            config = updated
            hotkeyListener.updateHotkey(updated.hotkey)
            hotkeyListener.updateDoubleTapHandsFree(updated.enableDoubleTapHandsFree)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public func toggleLLMCleanup() {
        var updated = config
        updated.enableLLMCleanup.toggle()
        if let err = saveConfig(updated) {
            presentError(err)
        }
    }

    public func setPromptPreset(_ preset: PromptPreset) {
        var updated = config
        updated.promptPreset = preset
        // A custom prompt overrides every preset, so picking a preset means leaving it.
        updated.customPrompt = ""
        if let err = saveConfig(updated) {
            presentError(err)
        }
    }

    public func verifyAPIKey(_ apiKey: String) async throws {
        try await groqClient.verifyAPIKey(apiKey)
    }

    public func copyLastTranscript() {
        guard !lastTranscript.isEmpty else { return }
        clipboardPaster.copyToClipboard(lastTranscript)
    }

    public func requestMicrophonePermission() {
        Task {
            _ = await PermissionsManager.requestMicrophone()
            refreshPermissionsAndListener()
        }
    }

    public func requestAccessibilityPermission() {
        PermissionsManager.requestAccessibilityPrompt()
        refreshPermissionsAndListener()
    }

    public func requestInputMonitoringPermission() {
        PermissionsManager.requestInputMonitoring()
        refreshPermissionsAndListener()
    }

    /// Starts the onboarding mic test on the configured microphone.
    public func startMicTest() {
        micTestError = nil
        micTestLevel = 0
        do {
            try micLevelMonitor.start(deviceUID: config.inputDeviceUID) { [weak self] level in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.micTestLevel = (self.micTestLevel * 0.6) + (level * 0.4)
                }
            }
        } catch {
            micTestError = error.localizedDescription
        }
    }

    public func stopMicTest() {
        micLevelMonitor.stop()
        micTestLevel = 0
    }

    public var effectiveAPIKey: String? {
        config.resolvedAPIKey()
    }

    public var isUsingEnvironmentAPIKey: Bool {
        config.isUsingEnvironmentAPIKey()
    }

    public func stopHandsFreeRecording() {
        guard state.isRecording else { return }
        hotkeyListener.resetGestureState()
        finishRecording(isHandsFree: true)
    }

    public func cancelRecording() {
        guard state.isRecording else { return }
        hotkeyListener.resetGestureState()
        audioRecorder.cancel()
        audioLevel = 0
        state = .idle
    }

    private func handleGestureAction(_ action: HotkeyGestureAction) {
        if isDictationSuspended {
            hotkeyListener.resetGestureState()
            return
        }
        switch action {
        case .startHoldRecording:
            startRecording(handsFree: false)
        case .enterHandsFreeRecording:
            startRecording(handsFree: true)
        case .stopRecording:
            finishRecording(isHandsFree: false)
        case .stopHandsFreeRecording:
            finishRecording(isHandsFree: true)
        case .cancelRecording:
            cancelRecording()
        }
    }

    private func startRecording(handsFree: Bool) {
        guard state == .idle || isErrorState else {
            hotkeyListener.resetGestureState()
            return
        }

        errorDismissTask?.cancel()

        guard effectiveAPIKey != nil else {
            hotkeyListener.resetGestureState()
            presentError(GroqError.missingAPIKey.localizedDescription)
            return
        }

        permissions = PermissionsManager.currentStatus()
        if !permissions.isMicrophoneGranted {
            hotkeyListener.resetGestureState()
            if permissions.microphone == .notDetermined {
                requestMicrophonePermission()
                presentError("Grant Microphone permission to start dictating.")
            } else {
                presentError("Microphone permission denied. Enable it in Settings → Permissions.")
            }
            return
        }

        do {
            audioLevel = 0
            audioRecorder.inputDeviceUID = config.inputDeviceUID
            try audioRecorder.start()
            state = .recording(handsFree: handsFree)
            lastError = nil
        } catch {
            hotkeyListener.resetGestureState()
            presentError(error.localizedDescription)
        }
    }

    private func finishRecording(isHandsFree: Bool) {
        guard state.isRecording else {
            return
        }

        let minimumDuration = isHandsFree ? 0.05 : max(0.05, config.minimumRecordingDuration)
        let result = audioRecorder.stop(minimumDuration: minimumDuration)
        audioLevel = 0

        switch result {
        case .tooShort:
            state = .idle
            return
        case .audio(let wavData, let duration):
            processAudio(wavData: wavData, audioSeconds: duration)
        }
    }

    private func processAudio(wavData: Data, audioSeconds: Double) {
        guard let apiKey = effectiveAPIKey else {
            presentError(GroqError.missingAPIKey.localizedDescription)
            return
        }

        let currentConfig = config
        state = .processing(stage: "Transcribing…")

        activePipelineTask?.cancel()
        activePipelineTask = Task { [weak self] in
            guard let self else { return }
            do {
                let whisperPrompt = PromptBuilder.buildWhisperPrompt(vocabulary: currentConfig.customVocabulary)
                let rawText = try await groqClient.transcribe(
                    wavData: wavData,
                    apiKey: apiKey,
                    model: currentConfig.whisperModel,
                    language: currentConfig.whisperLanguage,
                    prompt: whisperPrompt
                )

                guard !Task.isCancelled else { return }

                let trimmedRaw = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedRaw.isEmpty else {
                    self.state = .idle
                    return
                }

                let finalText: String
                if currentConfig.enableLLMCleanup {
                    self.state = .processing(stage: "Cleaning up…")
                    let systemPrompt = PromptBuilder.buildCleanupSystemPrompt(
                        preset: currentConfig.promptPreset,
                        customPrompt: currentConfig.customPrompt,
                        vocabulary: currentConfig.customVocabulary
                    )
                    finalText = await groqClient.cleanupWithFallback(
                        transcript: trimmedRaw,
                        apiKey: apiKey,
                        model: currentConfig.cleanupModel,
                        systemPrompt: systemPrompt
                    )
                } else {
                    finalText = trimmedRaw
                }

                guard !Task.isCancelled else { return }

                self.lastTranscript = finalText
                try await clipboardPaster.paste(
                    text: currentConfig.textForPaste(finalText),
                    restoreDelayMs: currentConfig.pasteRestoreDelayMs
                )
                self.lastDictationAt = Date()
                self.history.record(
                    text: finalText,
                    audioSeconds: audioSeconds,
                    mode: currentConfig.customPrompt.isEmpty ? currentConfig.promptPreset.rawValue : "custom"
                )
                self.state = .idle
            } catch {
                if !Task.isCancelled {
                    self.presentError(error.localizedDescription)
                }
            }
        }
    }

    private var isErrorState: Bool {
        if case .error = state { return true }
        return false
    }

    private func presentError(_ message: String) {
        lastError = message
        state = .error(message: message)

        errorDismissTask?.cancel()
        errorDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if case .error = self.state {
                self.state = .idle
            }
        }
    }
}
