import Carbon.HIToolbox
import CoreGraphics
import Foundation

public enum HotkeyOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case capsLock
    case rightOption
    case fnGlobe
    case leftOption
    case rightCommand
    case rightControl

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .capsLock:
            return "Caps Lock (⇪)"
        case .rightOption:
            return "Right Option (⌥)"
        case .fnGlobe:
            return "Fn / Globe (🌐)"
        case .leftOption:
            return "Left Option (⌥)"
        case .rightCommand:
            return "Right Command (⌘)"
        case .rightControl:
            return "Right Control (⌃)"
        }
    }

    public var shortName: String {
        switch self {
        case .capsLock:
            return "Caps Lock ⇪"
        case .rightOption:
            return "Right ⌥"
        case .fnGlobe:
            return "Fn / 🌐"
        case .leftOption:
            return "Left ⌥"
        case .rightCommand:
            return "Right ⌘"
        case .rightControl:
            return "Right ⌃"
        }
    }

    public var keyCode: CGKeyCode {
        switch self {
        case .capsLock:
            return CGKeyCode(kVK_CapsLock)
        case .rightOption:
            return CGKeyCode(kVK_RightOption)
        case .fnGlobe:
            return CGKeyCode(kVK_Function)
        case .leftOption:
            return CGKeyCode(kVK_Option)
        case .rightCommand:
            return CGKeyCode(kVK_RightCommand)
        case .rightControl:
            return CGKeyCode(kVK_RightControl)
        }
    }

    public var modifierFlag: CGEventFlags {
        switch self {
        case .capsLock:
            return .maskAlphaShift
        case .rightOption, .leftOption:
            return .maskAlternate
        case .fnGlobe:
            return .maskSecondaryFn
        case .rightCommand:
            return .maskCommand
        case .rightControl:
            return .maskControl
        }
    }
}

public enum PromptPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case clean
    case coding

    public var id: String { rawValue }

    /// Saved configs from earlier versions may name a mode that no longer exists, such as
    /// "bilingualEnKr". Fall back to Clean instead of failing to load the whole config.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = PromptPreset(rawValue: raw) ?? .clean
    }

    public var displayName: String {
        switch self {
        case .clean:
            return "Clean"
        case .coding:
            return "Coding"
        }
    }

    public var shortDescription: String {
        switch self {
        case .clean:
            return "General dictation: fixes punctuation, removes fillers, and resolves self-corrections."
        case .coding:
            return "Optimized for Claude Code / Cursor: preserves identifiers, file paths, CLI flags, and camelCase/snake_case."
        }
    }
}

/// Languages offered in onboarding and Settings. `code` is the ISO-639-1 code Whisper takes.
public struct SpokenLanguage: Identifiable, Hashable, Sendable {
    public let code: String
    public let name: String
    public let nativeName: String
    public var id: String { code }

    public static let all: [SpokenLanguage] = [
        SpokenLanguage(code: "en", name: "English", nativeName: "English"),
        SpokenLanguage(code: "ko", name: "Korean", nativeName: "한국어"),
        SpokenLanguage(code: "ja", name: "Japanese", nativeName: "日本語"),
        SpokenLanguage(code: "zh", name: "Chinese", nativeName: "中文"),
        SpokenLanguage(code: "es", name: "Spanish", nativeName: "Español"),
        SpokenLanguage(code: "fr", name: "French", nativeName: "Français"),
        SpokenLanguage(code: "de", name: "German", nativeName: "Deutsch"),
        SpokenLanguage(code: "pt", name: "Portuguese", nativeName: "Português"),
        SpokenLanguage(code: "it", name: "Italian", nativeName: "Italiano"),
        SpokenLanguage(code: "vi", name: "Vietnamese", nativeName: "Tiếng Việt"),
        SpokenLanguage(code: "hi", name: "Hindi", nativeName: "हिन्दी"),
        SpokenLanguage(code: "ru", name: "Russian", nativeName: "Русский")
    ]

    public static func named(_ code: String) -> SpokenLanguage? {
        all.first { $0.code == code }
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public static let defaultWhisperModel = "whisper-large-v3-turbo"
    public static let defaultCleanupModel = "qwen/qwen3.8-27b"
    public static let defaultMinimumDuration: Double = 0.25
    public static let defaultPasteRestoreDelayMs: Int = 150

    public var groqAPIKey: String
    public var whisperModel: String
    public var cleanupModel: String
    public var enableLLMCleanup: Bool
    public var language: String
    public var promptPreset: PromptPreset
    public var customPrompt: String
    public var customVocabulary: [String]
    public var hotkey: HotkeyOption
    public var enableDoubleTapHandsFree: Bool
    public var useICloudSync: Bool
    public var minimumRecordingDuration: Double
    public var pasteRestoreDelayMs: Int
    public var appendTrailingSpace: Bool
    /// Languages the user speaks (ISO-639-1). One language is sent to Whisper as a hint;
    /// several (or none) let Whisper detect the language on each recording.
    public var languages: [String]
    /// CoreAudio UID of the microphone to record from. Empty means the system default input.
    public var inputDeviceUID: String
    /// Show a gentle reminder to use voice on days with no dictation yet.
    public var enableVoiceNudges: Bool
    public var hasCompletedOnboarding: Bool

    public init(
        groqAPIKey: String = "",
        whisperModel: String = AppConfig.defaultWhisperModel,
        cleanupModel: String = AppConfig.defaultCleanupModel,
        enableLLMCleanup: Bool = true,
        language: String = "",
        promptPreset: PromptPreset = .clean,
        customPrompt: String = "",
        customVocabulary: [String] = [],
        hotkey: HotkeyOption = .capsLock,
        enableDoubleTapHandsFree: Bool = true,
        useICloudSync: Bool = false,
        minimumRecordingDuration: Double = AppConfig.defaultMinimumDuration,
        pasteRestoreDelayMs: Int = AppConfig.defaultPasteRestoreDelayMs,
        appendTrailingSpace: Bool = true,
        languages: [String] = [],
        inputDeviceUID: String = "",
        enableVoiceNudges: Bool = false,
        hasCompletedOnboarding: Bool = false
    ) {
        self.groqAPIKey = groqAPIKey
        self.whisperModel = whisperModel
        self.cleanupModel = cleanupModel
        self.enableLLMCleanup = enableLLMCleanup
        self.language = language
        self.promptPreset = promptPreset
        self.customPrompt = customPrompt
        self.customVocabulary = customVocabulary
        self.hotkey = hotkey
        self.enableDoubleTapHandsFree = enableDoubleTapHandsFree
        self.useICloudSync = useICloudSync
        self.minimumRecordingDuration = minimumRecordingDuration
        self.pasteRestoreDelayMs = pasteRestoreDelayMs
        self.appendTrailingSpace = appendTrailingSpace
        self.languages = languages
        self.inputDeviceUID = inputDeviceUID
        self.enableVoiceNudges = enableVoiceNudges
        self.hasCompletedOnboarding = hasCompletedOnboarding
    }

    enum CodingKeys: String, CodingKey {
        case groqAPIKey
        case whisperModel
        case cleanupModel
        case enableLLMCleanup
        case language
        case promptPreset
        case customPrompt
        case customVocabulary
        case hotkey
        case enableDoubleTapHandsFree
        case useICloudSync
        case minimumRecordingDuration
        case pasteRestoreDelayMs
        case appendTrailingSpace
        case languages
        case inputDeviceUID
        case enableVoiceNudges
        case hasCompletedOnboarding
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        groqAPIKey = try container.decodeIfPresent(String.self, forKey: .groqAPIKey) ?? ""
        whisperModel = try container.decodeIfPresent(String.self, forKey: .whisperModel) ?? Self.defaultWhisperModel
        cleanupModel = try container.decodeIfPresent(String.self, forKey: .cleanupModel) ?? Self.defaultCleanupModel
        enableLLMCleanup = try container.decodeIfPresent(Bool.self, forKey: .enableLLMCleanup) ?? true
        language = try container.decodeIfPresent(String.self, forKey: .language) ?? ""
        promptPreset = try container.decodeIfPresent(PromptPreset.self, forKey: .promptPreset) ?? .clean
        customPrompt = try container.decodeIfPresent(String.self, forKey: .customPrompt) ?? ""
        customVocabulary = try container.decodeIfPresent([String].self, forKey: .customVocabulary) ?? []
        hotkey = try container.decodeIfPresent(HotkeyOption.self, forKey: .hotkey) ?? .capsLock
        enableDoubleTapHandsFree = try container.decodeIfPresent(Bool.self, forKey: .enableDoubleTapHandsFree) ?? true
        useICloudSync = try container.decodeIfPresent(Bool.self, forKey: .useICloudSync) ?? false
        minimumRecordingDuration = try container.decodeIfPresent(Double.self, forKey: .minimumRecordingDuration) ?? Self.defaultMinimumDuration
        pasteRestoreDelayMs = try container.decodeIfPresent(Int.self, forKey: .pasteRestoreDelayMs) ?? Self.defaultPasteRestoreDelayMs
        appendTrailingSpace = try container.decodeIfPresent(Bool.self, forKey: .appendTrailingSpace) ?? true
        languages = try container.decodeIfPresent([String].self, forKey: .languages) ?? []
        inputDeviceUID = try container.decodeIfPresent(String.self, forKey: .inputDeviceUID) ?? ""
        enableVoiceNudges = try container.decodeIfPresent(Bool.self, forKey: .enableVoiceNudges) ?? false
        // Configs written before this field existed belong to people who already set the app up.
        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding)
            ?? !groqAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The language hint for Whisper: the one chosen language, else the legacy `language`
    /// field, else nil (auto-detect). Several chosen languages also mean auto-detect.
    public var whisperLanguage: String? {
        if languages.count == 1 { return languages[0] }
        if languages.count > 1 { return nil }
        let legacy = language.trimmingCharacters(in: .whitespacesAndNewlines)
        return legacy.isEmpty ? nil : legacy
    }

    public func textForPaste(_ text: String) -> String {
        appendTrailingSpace && !text.isEmpty ? text + " " : text
    }

    public func resolvedAPIKey(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        let configured = groqAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty {
            return configured
        }
        let envKey = environment["GROQ_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return envKey.isEmpty ? nil : envKey
    }

    public func isUsingEnvironmentAPIKey(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        let configured = groqAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard configured.isEmpty else { return false }
        let envKey = environment["GROQ_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !envKey.isEmpty
    }
}

public enum ConfigStoreError: LocalizedError {
    case iCloudDriveUnavailable(URL)

    public var errorDescription: String? {
        switch self {
        case .iCloudDriveUnavailable(let root):
            return "iCloud Drive folder not found at \(root.path). Enable iCloud Drive in System Settings first."
        }
    }
}

public final class ConfigStore: Sendable {
    public let localConfigURL: URL
    /// Older config locations, newest first. `load()` copies the first one it finds to `localConfigURL`.
    public let legacyLocalConfigURLs: [URL]
    public let iCloudDriveRootURL: URL
    public let iCloudConfigURL: URL
    /// The iCloud config written by the CapsFlow release. Read when `iCloudConfigURL` has none yet.
    public let legacyICloudConfigURL: URL

    public init(
        localConfigURL: URL = ConfigStore.defaultLocalConfigURL(),
        legacyLocalConfigURLs: [URL] = ConfigStore.defaultLegacyLocalConfigURLs(),
        iCloudDriveRootURL: URL = ConfigStore.defaultICloudDriveRootURL(),
        iCloudConfigURL: URL? = nil
    ) {
        self.localConfigURL = localConfigURL
        self.legacyLocalConfigURLs = legacyLocalConfigURLs
        self.iCloudDriveRootURL = iCloudDriveRootURL
        self.iCloudConfigURL = iCloudConfigURL ?? iCloudDriveRootURL
            .appendingPathComponent("Wren", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
        self.legacyICloudConfigURL = iCloudDriveRootURL
            .appendingPathComponent("CapsFlow", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public static func defaultLocalConfigURL() -> URL {
        localConfigURL(folder: "wren")
    }

    /// CapsFlow (v1.0) first, then the original dictation-app location.
    public static func defaultLegacyLocalConfigURLs() -> [URL] {
        [localConfigURL(folder: "capsflow"), localConfigURL(folder: "dictation-app")]
    }

    private static func localConfigURL(folder: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public static func defaultICloudDriveRootURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Mobile Documents", isDirectory: true)
            .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
    }

    public var isICloudDriveAvailable: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: iCloudDriveRootURL.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public func activeConfigURL(for config: AppConfig) -> URL {
        config.useICloudSync ? iCloudConfigURL : localConfigURL
    }

    public func load() -> AppConfig {
        if let local = readConfig(from: localConfigURL) {
            return preferICloud(local)
        }
        for legacyURL in legacyLocalConfigURLs
        where legacyURL.standardizedFileURL != localConfigURL.standardizedFileURL {
            if let migrated = readConfig(from: legacyURL) {
                try? writeConfig(migrated, to: localConfigURL)
                return preferICloud(migrated)
            }
        }
        return AppConfig()
    }

    private func preferICloud(_ local: AppConfig) -> AppConfig {
        guard local.useICloudSync else { return local }
        if var synced = readConfig(from: iCloudConfigURL) ?? readConfig(from: legacyICloudConfigURL) {
            synced.useICloudSync = true
            return synced
        }
        return local
    }

    public func save(_ config: AppConfig) throws {
        try writeConfig(config, to: localConfigURL)

        if config.useICloudSync {
            guard isICloudDriveAvailable else {
                throw ConfigStoreError.iCloudDriveUnavailable(iCloudDriveRootURL)
            }
            try writeConfig(config, to: iCloudConfigURL)
        }
    }

    private func readConfig(from url: URL) -> AppConfig? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch {
            return nil
        }
    }

    private func writeConfig(_ config: AppConfig, to url: URL) throws {
        let fm = FileManager.default
        let directory = url.deletingLastPathComponent()
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: url, options: .atomic)

        // Restrict permissions because config.json may store the Groq API key.
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
