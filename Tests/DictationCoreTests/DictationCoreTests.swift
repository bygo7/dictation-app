import CoreGraphics
import Foundation
@testable import DictationCore


final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, String))?
    nonisolated(unsafe) static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var req = request
        if req.httpBody == nil, let stream = req.httpBodyStream {
            stream.open(); defer { stream.close() }
            var d = Data(); var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: 4096); if n <= 0 { break }; d.append(buf, count: n) }
            req.httpBody = d
        }
        Self.requests.append(req)
        let (code, body) = Self.handler!(req)
        let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    static func makeClient(_ h: @escaping (URLRequest) -> (Int, String)) -> GroqClient {
        handler = h; requests = []
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [StubURLProtocol.self]
        return GroqClient(session: URLSession(configuration: c))
    }
    static func body(_ r: URLRequest) -> String { String(data: r.httpBody ?? Data(), encoding: .utf8) ?? "" }
}

func chatJSON(_ text: String) -> String { "{\"choices\":[{\"message\":{\"content\":\"\(text)\"}}]}" }

#if canImport(Testing)
import Testing

@Suite("DictationCore Tests", .serialized)
struct DictationCoreTests {
    @Test("WAVEncoder generates valid 16kHz mono 16-bit PCM header and payload")
    func wavEncoderHeaderAndPayload() {
        let samples: [Int16] = [0, 1000, -1000, Int16.max, Int16.min]
        let wav = WAVEncoder.encode(samples: samples)

        let expectedPayloadSize = samples.count * MemoryLayout<Int16>.size
        #expect(wav.count == WAVEncoder.headerSize + expectedPayloadSize)

        #expect(String(data: wav.subdata(in: 0..<4), encoding: .ascii) == "RIFF")
        #expect(readUInt32LE(wav, at: 4) == UInt32(36 + expectedPayloadSize))
        #expect(String(data: wav.subdata(in: 8..<12), encoding: .ascii) == "WAVE")
        #expect(String(data: wav.subdata(in: 12..<16), encoding: .ascii) == "fmt ")
        #expect(readUInt32LE(wav, at: 16) == 16)          // PCM subchunk size
        #expect(readUInt16LE(wav, at: 20) == 1)           // PCM format
        #expect(readUInt16LE(wav, at: 22) == 1)           // Mono
        #expect(readUInt32LE(wav, at: 24) == 16_000)      // Sample rate
        #expect(readUInt32LE(wav, at: 28) == 32_000)      // Byte rate
        #expect(readUInt16LE(wav, at: 32) == 2)           // Block align
        #expect(readUInt16LE(wav, at: 34) == 16)          // Bits per sample
        #expect(String(data: wav.subdata(in: 36..<40), encoding: .ascii) == "data")
        #expect(readUInt32LE(wav, at: 40) == UInt32(expectedPayloadSize))

        // Verify second sample (1000) is little-endian at offset 46..48
        #expect(Int16(bitPattern: readUInt16LE(wav, at: 46)) == 1000)
        #expect(abs(WAVEncoder.durationSeconds(sampleCount: 4_000) - 0.25) < 0.0001)
    }

    @Test("ConfigStore persists config, syncs to iCloud path, and resolves GROQ_API_KEY fallback")
    func configStoreRoundTripAndEnvFallback() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("wren-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let localURL = tempRoot.appendingPathComponent("local/config.json")
        let iCloudRoot = tempRoot.appendingPathComponent("iCloudDrive", isDirectory: true)
        try FileManager.default.createDirectory(at: iCloudRoot, withIntermediateDirectories: true)

        let store = ConfigStore(localConfigURL: localURL, legacyLocalConfigURLs: [], iCloudDriveRootURL: iCloudRoot)

        var config = AppConfig(
            groqAPIKey: "",
            enableLLMCleanup: true,
            language: "en",
            customPrompt: "Keep it brief.",
            customVocabulary: ["SwiftPM", "CGEventTap"],
            hotkey: .fnGlobe,
            useICloudSync: true
        )

        #expect(config.resolvedAPIKey(environment: ["GROQ_API_KEY": "gsk_from_env"]) == "gsk_from_env")
        #expect(config.isUsingEnvironmentAPIKey(environment: ["GROQ_API_KEY": "gsk_from_env"]))

        config.groqAPIKey = "gsk_explicit"
        #expect(config.resolvedAPIKey(environment: ["GROQ_API_KEY": "gsk_from_env"]) == "gsk_explicit")
        #expect(!config.isUsingEnvironmentAPIKey(environment: ["GROQ_API_KEY": "gsk_from_env"]))

        try store.save(config)

        #expect(FileManager.default.fileExists(atPath: localURL.path))
        #expect(FileManager.default.fileExists(atPath: store.iCloudConfigURL.path))

        let loaded = store.load()
        #expect(loaded == config)
    }

    @Test("PromptBuilder parses custom vocabulary and builds Whisper & LLM prompts")
    func promptBuilderFormattingAndVocabularyParsing() {
        let parsed = PromptBuilder.parseVocabulary(from: "SwiftPM, Groq\nCGEventTap; swiftpm,  AVAudioEngine ")
        #expect(parsed == ["SwiftPM", "Groq", "CGEventTap", "AVAudioEngine"])

        let defaultPrompt = PromptBuilder.buildCleanupSystemPrompt(customPrompt: "   ", vocabulary: [])
        #expect(defaultPrompt == PromptBuilder.defaultSystemPrompt)
        #expect(PromptBuilder.buildWhisperPrompt(vocabulary: []) == nil)

        let customWithVocab = PromptBuilder.buildCleanupSystemPrompt(
            customPrompt: "Return concise markdown.",
            vocabulary: parsed
        )
        #expect(customWithVocab.hasPrefix("Return concise markdown."))
        #expect(customWithVocab.contains("SwiftPM, Groq, CGEventTap, AVAudioEngine"))
        #expect(PromptBuilder.buildWhisperPrompt(vocabulary: parsed) == "SwiftPM, Groq, CGEventTap, AVAudioEngine")
    }

    @Test("AppConfig defaults hotkey to Caps Lock while keeping other options selectable")
    func capsLockDefaultAndOptions() throws {
        let defaultConfig = AppConfig()
        #expect(defaultConfig.hotkey == .capsLock)
        #expect(HotkeyOption.capsLock.keyCode == 57)
        #expect(HotkeyOption.capsLock.modifierFlag == .maskAlphaShift)
        #expect(HotkeyOption.allCases.contains(.rightOption))
        #expect(HotkeyOption.allCases.contains(.fnGlobe))

        let decodedEmpty = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        #expect(decodedEmpty.hotkey == .capsLock)
    }

    @Test("HotkeyListener handles Caps Lock press/release, suppression, and lock-state reset")
    func capsLockHotkeyListenerHandling() {
        let counter = TestCounter()
        let listener = HotkeyListener(hotkey: .capsLock) {
            counter.incrementReset()
        }
        listener.onKeyDown = { counter.incrementDown() }
        listener.onKeyUp = { counter.incrementUp() }

        // CGEventTap press & release (keyCode 57 / .maskAlphaShift)
        let suppressedDown = listener.processFlagsChanged(keyCode: 57, flags: .maskAlphaShift, timestamp: 1.0)
        #expect(suppressedDown)
        #expect(counter.down == 1)
        #expect(counter.up == 0)

        let suppressedUp = listener.processFlagsChanged(keyCode: 57, flags: [], timestamp: 1.5)
        #expect(suppressedUp)
        #expect(counter.down == 1)
        #expect(counter.up == 1)
        #expect(counter.reset == 1)

        // Physical HID hold-to-talk with latched flagsChanged cleared mid-hold
        listener.processHIDCapsLock(isPressed: true, timestamp: 10.0)
        #expect(counter.down == 2)

        let suppressedLatch = listener.processFlagsChanged(keyCode: 57, flags: .maskAlphaShift, timestamp: 10.1)
        #expect(suppressedLatch)
        #expect(counter.down == 2)
        #expect(counter.up == 1)
        #expect(counter.reset == 2)

        let suppressedClear = listener.processFlagsChanged(keyCode: 57, flags: [], timestamp: 10.11)
        #expect(suppressedClear)
        #expect(counter.up == 1)

        listener.processHIDCapsLock(isPressed: false, timestamp: 11.0)
        #expect(counter.up == 2)
        #expect(counter.reset == 3)

        // Switching to Right Option leaves Caps Lock unsuppressed
        listener.updateHotkey(.rightOption)
        let capsSuppressedForRightOption = listener.processFlagsChanged(keyCode: 57, flags: .maskAlphaShift, timestamp: 20.0)
        #expect(!capsSuppressedForRightOption)
        #expect(counter.down == 2)
        #expect(counter.reset == 3)
    }

    @Test("Fallback chain and trailing space")
    func fallbackChainAndTrailingSpace() async throws {
        // STT 429 -> whisper-large-v3
        var client = StubURLProtocol.makeClient { r in
            StubURLProtocol.body(r).contains("whisper-large-v3-turbo") ? (429, "{}") : (200, "{\"text\":\" hi \"}")
        }
        #expect(try await client.transcribe(wavData: Data([1]), apiKey: "k") == "hi")
        #expect(StubURLProtocol.requests.count == 2)

        // STT 429 on whisper-large-v3 itself does not retry
        client = StubURLProtocol.makeClient { _ in (429, "{}") }
        do {
            _ = try await client.transcribe(wavData: Data([1]), apiKey: "k", model: GroqClient.fallbackWhisperModel)
            Issue.record("Expected 429 error")
        } catch GroqError.httpError(let status, _) {
            #expect(status == 429)
        }
        #expect(StubURLProtocol.requests.count == 1)

        // Cleanup 429 on primary -> gpt-oss-20b with reasoning_effort low, max_tokens 512
        client = StubURLProtocol.makeClient { r in
            let b = StubURLProtocol.body(r)
            return b.contains("qwen/") ? (429, "{}") : (200, chatJSON("Clean."))
        }
        #expect(await client.cleanupWithFallback(transcript: "raw", apiKey: "k", systemPrompt: "s") == "Clean.")
        #expect(StubURLProtocol.requests.count == 2)
        let first = StubURLProtocol.body(StubURLProtocol.requests[0])
        let second = StubURLProtocol.body(StubURLProtocol.requests[1])
        #expect(first.contains("\"reasoning_effort\":\"none\""))
        #expect(second.contains("openai/gpt-oss-20b") && second.contains("\"reasoning_effort\":\"low\"") && second.contains("\"max_tokens\":512"))

        // Cleanup 400/404 on primary -> gpt-oss-20b
        client = StubURLProtocol.makeClient { r in
            StubURLProtocol.body(r).contains("qwen/") ? (404, "{}") : (200, chatJSON("Fixed."))
        }
        #expect(await client.cleanupWithFallback(transcript: "raw", apiKey: "k", systemPrompt: "s") == "Fixed.")

        // Both fail (empty / 429) -> raw transcript
        client = StubURLProtocol.makeClient { r in
            StubURLProtocol.body(r).contains("qwen/") ? (200, chatJSON("")) : (429, "{}")
        }
        #expect(await client.cleanupWithFallback(transcript: "raw text", apiKey: "k", systemPrompt: "s") == "raw text")

        #expect(AppConfig().textForPaste("a") == "a ")
        #expect(AppConfig().textForPaste("") == "")
        #expect(AppConfig(appendTrailingSpace: false).textForPaste("a") == "a")
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        #expect(decoded.appendTrailingSpace)
    }

    @Test("PromptPreset defaults, persistence, and PromptBuilder preset prompts")
    func promptPresetsAndBuilder() throws {
        #expect(AppConfig().promptPreset == .clean)
        #expect(PromptPreset.allCases == [.clean, .bilingualEnKr, .coding])

        // Legacy config without promptPreset decodes to .clean
        let legacyDecoded = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        #expect(legacyDecoded.promptPreset == .clean)

        // Round-trip encoding/decoding for each preset
        for preset in PromptPreset.allCases {
            let encoded = try JSONEncoder().encode(AppConfig(promptPreset: preset))
            let decoded = try JSONDecoder().decode(AppConfig.self, from: encoded)
            #expect(decoded.promptPreset == preset)
        }

        // Preset-specific prompts when customPrompt is empty
        let clean = PromptBuilder.buildCleanupSystemPrompt(preset: .clean, customPrompt: "", vocabulary: [])
        let bilingual = PromptBuilder.buildCleanupSystemPrompt(preset: .bilingualEnKr, customPrompt: "", vocabulary: [])
        let coding = PromptBuilder.buildCleanupSystemPrompt(preset: .coding, customPrompt: "", vocabulary: ["SwiftPM"])

        #expect(clean == PromptBuilder.cleanSystemPrompt)
        #expect(bilingual == PromptBuilder.bilingualEnKrSystemPrompt)
        #expect(bilingual.contains("Korean"))
        #expect(bilingual.contains("English"))
        #expect(coding.hasPrefix(PromptBuilder.codingSystemPrompt))
        #expect(coding.contains("camelCase"))
        #expect(coding.contains("snake_case"))
        #expect(coding.contains("SwiftPM"))

        // Non-empty customPrompt overrides preset
        let overridden = PromptBuilder.buildCleanupSystemPrompt(preset: .coding, customPrompt: "Custom override.", vocabulary: [])
        #expect(overridden == "Custom override.")
    }

    @Test("GroqClient.verifyAPIKey validates against GET /openai/v1/models")
    func verifyAPIKey() async throws {
        var client = StubURLProtocol.makeClient { _ in (200, "{\"data\":[]}") }
        try await client.verifyAPIKey("gsk_valid")
        #expect(StubURLProtocol.requests.count == 1)
        #expect(StubURLProtocol.requests[0].httpMethod == "GET")
        #expect(StubURLProtocol.requests[0].url == GroqClient.modelsEndpoint)
        #expect(StubURLProtocol.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer gsk_valid")

        client = StubURLProtocol.makeClient { _ in (401, "{\"error\":{\"message\":\"Invalid API Key\"}}") }
        do {
            try await client.verifyAPIKey("gsk_bad")
            Issue.record("Expected 401 error")
        } catch GroqError.httpError(let status, _) {
            #expect(status == 401)
        }

        do {
            try await client.verifyAPIKey("   ")
            Issue.record("Expected missingAPIKey error")
        } catch GroqError.missingAPIKey {
            // expected
        }
    }

    @Test("HotkeyGestureStateMachine distinguishes hold-to-talk, double-tap hands-free, and Escape cancel")
    func hotkeyGestureStateMachine() throws {
        var machine = HotkeyGestureStateMachine(enableDoubleTapHandsFree: true, holdThreshold: 0.25, doubleTapWindow: 0.40)

        // 1. Hold-to-talk (>0.25s)
        #expect(machine.handleKeyDown(at: 1.00) == .startHoldRecording)
        #expect(machine.isRecordingActive)
        #expect(!machine.isHandsFreeActive)
        #expect(machine.handleKeyUp(at: 1.50) == .stopRecording)
        #expect(!machine.isRecordingActive)

        // 2. Single quick tap (<0.25s) followed by pause (>0.40s) stays hold-to-talk
        #expect(machine.handleKeyDown(at: 2.00) == .startHoldRecording)
        #expect(machine.handleKeyUp(at: 2.10) == .stopRecording)
        #expect(machine.handleKeyDown(at: 2.60) == .startHoldRecording)
        #expect(machine.handleKeyUp(at: 3.10) == .stopRecording)

        // 3. Double-tap within 0.40s enters Hands-Free Mode
        #expect(machine.handleKeyDown(at: 5.00) == .startHoldRecording)
        #expect(machine.handleKeyUp(at: 5.10) == .stopRecording)
        #expect(machine.handleKeyDown(at: 5.25) == .enterHandsFreeRecording)
        #expect(machine.isHandsFreeActive)
        // Releasing the second tap keeps recording active
        #expect(machine.handleKeyUp(at: 5.35) == nil)
        #expect(machine.isHandsFreeActive)

        // Tapping hotkey again while in Hands-Free stops and transcribes
        #expect(machine.handleKeyDown(at: 10.00) == .stopHandsFreeRecording)
        #expect(!machine.isHandsFreeActive)
        #expect(machine.handleKeyUp(at: 10.08) == nil)
        #expect(machine.mode == .idle)

        // 4. Escape cancels Hands-Free Mode without pasting
        #expect(machine.handleKeyDown(at: 12.00) == .startHoldRecording)
        #expect(machine.handleKeyUp(at: 12.08) == .stopRecording)
        #expect(machine.handleKeyDown(at: 12.20) == .enterHandsFreeRecording)
        #expect(machine.handleKeyUp(at: 12.28) == nil)
        #expect(machine.handleEscape() == .cancelRecording)
        #expect(machine.mode == .idle)
        #expect(machine.handleEscape() == nil)

        // 5. Disabled double-tap never enters Hands-Free
        var disabled = HotkeyGestureStateMachine(enableDoubleTapHandsFree: false)
        #expect(disabled.handleKeyDown(at: 1.00) == .startHoldRecording)
        #expect(disabled.handleKeyUp(at: 1.08) == .stopRecording)
        #expect(disabled.handleKeyDown(at: 1.20) == .startHoldRecording)
        #expect(!disabled.isHandsFreeActive)

        // 6. HotkeyListener routes HID double-tap and Escape keyDown
        let actions = ActionCollector()
        let listener = HotkeyListener(hotkey: .capsLock, enableDoubleTapHandsFree: true, capsLockStateResetter: {})
        listener.onGestureAction = { actions.append($0) }

        listener.processHIDCapsLock(isPressed: true, timestamp: 1.00)
        listener.processHIDCapsLock(isPressed: false, timestamp: 1.08)
        listener.processHIDCapsLock(isPressed: true, timestamp: 1.20)
        listener.processHIDCapsLock(isPressed: false, timestamp: 1.28)
        #expect(listener.processKeyDown(keyCode: 53)) // Escape cancels and is suppressed
        #expect(!listener.processKeyDown(keyCode: 53)) // Escape when idle is not suppressed

        #expect(actions.all == [.startHoldRecording, .stopRecording, .enterHandsFreeRecording, .cancelRecording])

        // AppConfig default + backward-compatible decoding for enableDoubleTapHandsFree
        #expect(AppConfig().enableDoubleTapHandsFree)
        let decodedEmpty = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        #expect(decodedEmpty.enableDoubleTapHandsFree)
    }

    @Test("whisperLanguage sends one chosen language and auto-detects for several or none")
    func whisperLanguageRules() {
        #expect(AppConfig(languages: ["ko"]).whisperLanguage == "ko")
        #expect(AppConfig(languages: ["en", "ko"]).whisperLanguage == nil)
        #expect(AppConfig(languages: []).whisperLanguage == nil)
        #expect(AppConfig(language: "ja", languages: []).whisperLanguage == "ja")
        #expect(AppConfig(language: "ja", languages: ["en", "ko"]).whisperLanguage == nil)
    }

    @Test("Older configs with a key count as set up; new fields get safe defaults")
    func onboardingFlagDefaults() throws {
        let withKey = try JSONDecoder().decode(AppConfig.self, from: Data(#"{"groqAPIKey":"gsk_x"}"#.utf8))
        #expect(withKey.hasCompletedOnboarding)
        #expect(withKey.languages.isEmpty)
        #expect(withKey.inputDeviceUID.isEmpty)
        #expect(!withKey.enableVoiceNudges)

        let empty = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        #expect(!empty.hasCompletedOnboarding)

        let explicit = try JSONDecoder().decode(AppConfig.self, from: Data(#"{"groqAPIKey":"gsk_x","hasCompletedOnboarding":false}"#.utf8))
        #expect(!explicit.hasCompletedOnboarding)
    }

    @Test("ConfigStore migrates legacy dictation-app config to the wren path automatically")
    func configStoreMigratesLegacyConfig() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("wren-migration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let legacyURL = tempRoot.appendingPathComponent("dictation-app/config.json")
        let newURL = tempRoot.appendingPathComponent("wren/config.json")
        let iCloudRoot = tempRoot.appendingPathComponent("iCloudDrive", isDirectory: true)

        let legacyStore = ConfigStore(localConfigURL: legacyURL, legacyLocalConfigURLs: [], iCloudDriveRootURL: iCloudRoot)
        let legacyConfig = AppConfig(groqAPIKey: "gsk_legacy_key", promptPreset: .coding, hotkey: .rightOption)
        try legacyStore.save(legacyConfig)

        let migratedStore = ConfigStore(localConfigURL: newURL, legacyLocalConfigURLs: [legacyURL], iCloudDriveRootURL: iCloudRoot)
        let loaded = migratedStore.load()
        #expect(loaded == legacyConfig)
        #expect(FileManager.default.fileExists(atPath: newURL.path))
    }

    @Test("ConfigStore prefers the CapsFlow config over the older dictation-app config")
    func configStoreMigratesNewestLegacyFirst() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("wren-migration-order-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let capsflowURL = tempRoot.appendingPathComponent("capsflow/config.json")
        let oldestURL = tempRoot.appendingPathComponent("dictation-app/config.json")
        let newURL = tempRoot.appendingPathComponent("wren/config.json")
        let iCloudRoot = tempRoot.appendingPathComponent("iCloudDrive", isDirectory: true)

        let capsflowConfig = AppConfig(groqAPIKey: "gsk_capsflow", promptPreset: .clean, hotkey: .rightOption)
        let oldestConfig = AppConfig(groqAPIKey: "gsk_oldest", promptPreset: .coding, hotkey: .rightOption)
        try ConfigStore(localConfigURL: capsflowURL, legacyLocalConfigURLs: [], iCloudDriveRootURL: iCloudRoot).save(capsflowConfig)
        try ConfigStore(localConfigURL: oldestURL, legacyLocalConfigURLs: [], iCloudDriveRootURL: iCloudRoot).save(oldestConfig)

        let store = ConfigStore(localConfigURL: newURL, legacyLocalConfigURLs: [capsflowURL, oldestURL], iCloudDriveRootURL: iCloudRoot)
        #expect(store.load() == capsflowConfig)
    }
}

#elseif canImport(XCTest)
import XCTest

final class DictationCoreXCTests: XCTestCase {
    func testWAVEncoderProducesValid16kHzMonoPCMHeaderAndPayload() {
        let samples: [Int16] = [0, 1000, -1000, Int16.max, Int16.min]
        let wav = WAVEncoder.encode(samples: samples)
        let expectedPayloadSize = samples.count * MemoryLayout<Int16>.size
        XCTAssertEqual(wav.count, WAVEncoder.headerSize + expectedPayloadSize)
        XCTAssertEqual(String(data: wav.subdata(in: 0..<4), encoding: .ascii), "RIFF")
        XCTAssertEqual(readUInt32LE(wav, at: 24), 16_000)
        XCTAssertEqual(Int16(bitPattern: readUInt16LE(wav, at: 46)), 1000)
        XCTAssertEqual(WAVEncoder.durationSeconds(sampleCount: 4_000), 0.25, accuracy: 0.0001)
    }

    func testConfigStoreRoundTripAndEnvFallback() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("dictation-app-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let localURL = tempRoot.appendingPathComponent("local/config.json")
        let iCloudRoot = tempRoot.appendingPathComponent("iCloudDrive", isDirectory: true)
        try FileManager.default.createDirectory(at: iCloudRoot, withIntermediateDirectories: true)

        let store = ConfigStore(localConfigURL: localURL, legacyLocalConfigURLs: [], iCloudDriveRootURL: iCloudRoot)
        var config = AppConfig(groqAPIKey: "", customVocabulary: ["SwiftPM"], hotkey: .fnGlobe, useICloudSync: true)
        XCTAssertEqual(config.resolvedAPIKey(environment: ["GROQ_API_KEY": "gsk_from_env"]), "gsk_from_env")
        config.groqAPIKey = "gsk_explicit"
        try store.save(config)
        XCTAssertEqual(store.load(), config)
    }

    func testPromptBuilderFormattingAndVocabularyParsing() {
        let parsed = PromptBuilder.parseVocabulary(from: "SwiftPM, Groq\nCGEventTap; swiftpm")
        XCTAssertEqual(parsed, ["SwiftPM", "Groq", "CGEventTap"])
        let prompt = PromptBuilder.buildCleanupSystemPrompt(customPrompt: "", vocabulary: parsed)
        XCTAssertTrue(prompt.contains("SwiftPM, Groq, CGEventTap"))
        XCTAssertEqual(PromptBuilder.buildWhisperPrompt(vocabulary: parsed), "SwiftPM, Groq, CGEventTap")
    }

    func testCapsLockDefaultAndHotkeyListenerHandling() throws {
        XCTAssertEqual(AppConfig().hotkey, .capsLock)
        XCTAssertEqual(HotkeyOption.capsLock.keyCode, 57)
        XCTAssertEqual(HotkeyOption.capsLock.modifierFlag, .maskAlphaShift)

        let decodedEmpty = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(decodedEmpty.hotkey, .capsLock)

        let counter = TestCounter()
        let listener = HotkeyListener(hotkey: .capsLock) {
            counter.incrementReset()
        }
        listener.onKeyDown = { counter.incrementDown() }
        listener.onKeyUp = { counter.incrementUp() }

        XCTAssertTrue(listener.processFlagsChanged(keyCode: 57, flags: .maskAlphaShift, timestamp: 1.0))
        XCTAssertEqual(counter.down, 1)
        XCTAssertTrue(listener.processFlagsChanged(keyCode: 57, flags: [], timestamp: 1.5))
        XCTAssertEqual(counter.up, 1)
        XCTAssertEqual(counter.reset, 1)

        listener.processHIDCapsLock(isPressed: true, timestamp: 10.0)
        XCTAssertEqual(counter.down, 2)
        XCTAssertTrue(listener.processFlagsChanged(keyCode: 57, flags: .maskAlphaShift, timestamp: 10.1))
        XCTAssertEqual(counter.reset, 2)
        listener.processHIDCapsLock(isPressed: false, timestamp: 11.0)
        XCTAssertEqual(counter.up, 2)
        XCTAssertEqual(counter.reset, 3)
    }

    func testFallbackChainAndTrailingSpace() async throws {
        var client = StubURLProtocol.makeClient { r in
            StubURLProtocol.body(r).contains("whisper-large-v3-turbo") ? (429, "{}") : (200, "{\"text\":\" hi \"}")
        }
        let text = try await client.transcribe(wavData: Data([1]), apiKey: "k")
        XCTAssertEqual(text, "hi")
        XCTAssertEqual(StubURLProtocol.requests.count, 2)

        client = StubURLProtocol.makeClient { r in
            StubURLProtocol.body(r).contains("qwen/") ? (429, "{}") : (200, chatJSON("Clean."))
        }
        let cleaned = await client.cleanupWithFallback(transcript: "raw", apiKey: "k", systemPrompt: "s")
        XCTAssertEqual(cleaned, "Clean.")
        XCTAssertEqual(StubURLProtocol.requests.count, 2)
        let second = StubURLProtocol.body(StubURLProtocol.requests[1])
        XCTAssertTrue(second.contains("\"reasoning_effort\":\"low\"") && second.contains("\"max_tokens\":512"))

        client = StubURLProtocol.makeClient { r in
            StubURLProtocol.body(r).contains("qwen/") ? (200, chatJSON("")) : (429, "{}")
        }
        let fallback = await client.cleanupWithFallback(transcript: "raw text", apiKey: "k", systemPrompt: "s")
        XCTAssertEqual(fallback, "raw text")

        XCTAssertEqual(AppConfig().textForPaste("a"), "a ")
        XCTAssertEqual(AppConfig().textForPaste(""), "")
        XCTAssertEqual(AppConfig(appendTrailingSpace: false).textForPaste("a"), "a")
    }

    func testPromptPresetsAndVerifyAPIKey() async throws {
        XCTAssertEqual(AppConfig().promptPreset, .clean)
        XCTAssertEqual(PromptPreset.allCases, [.clean, .bilingualEnKr, .coding])

        let legacyDecoded = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(legacyDecoded.promptPreset, .clean)

        let bilingual = PromptBuilder.buildCleanupSystemPrompt(preset: .bilingualEnKr, customPrompt: "", vocabulary: [])
        XCTAssertEqual(bilingual, PromptBuilder.bilingualEnKrSystemPrompt)

        let coding = PromptBuilder.buildCleanupSystemPrompt(preset: .coding, customPrompt: "", vocabulary: ["SwiftPM"])
        XCTAssertTrue(coding.hasPrefix(PromptBuilder.codingSystemPrompt))
        XCTAssertTrue(coding.contains("SwiftPM"))

        let overridden = PromptBuilder.buildCleanupSystemPrompt(preset: .coding, customPrompt: "Custom.", vocabulary: [])
        XCTAssertEqual(overridden, "Custom.")

        let client = StubURLProtocol.makeClient { _ in (200, "{\"data\":[]}") }
        try await client.verifyAPIKey("gsk_valid")
        XCTAssertEqual(StubURLProtocol.requests.first?.url, GroqClient.modelsEndpoint)
    }
}
#endif

private final class ActionCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [HotkeyGestureAction] = []

    var all: [HotkeyGestureAction] { lock.withLock { items } }
    func append(_ action: HotkeyGestureAction) { lock.withLock { items.append(action) } }
}

private final class TestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _down = 0
    private var _up = 0
    private var _reset = 0

    var down: Int { lock.withLock { _down } }
    var up: Int { lock.withLock { _up } }
    var reset: Int { lock.withLock { _reset } }

    func incrementDown() { lock.withLock { _down += 1 } }
    func incrementUp() { lock.withLock { _up += 1 } }
    func incrementReset() { lock.withLock { _reset += 1 } }
}

private func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
    let lo = UInt16(data[offset])
    let hi = UInt16(data[offset + 1]) << 8
    return lo | hi
}

private func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
    let b0 = UInt32(data[offset])
    let b1 = UInt32(data[offset + 1]) << 8
    let b2 = UInt32(data[offset + 2]) << 16
    let b3 = UInt32(data[offset + 3]) << 24
    return b0 | b1 | b2 | b3
}

