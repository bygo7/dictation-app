import Foundation
@testable import DictationCore

#if canImport(Testing)
import Testing

@Suite("DictationCore Tests")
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
            .appendingPathComponent("dictation-app-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let localURL = tempRoot.appendingPathComponent("local/config.json")
        let iCloudRoot = tempRoot.appendingPathComponent("iCloudDrive", isDirectory: true)
        try FileManager.default.createDirectory(at: iCloudRoot, withIntermediateDirectories: true)

        let store = ConfigStore(localConfigURL: localURL, iCloudDriveRootURL: iCloudRoot)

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

        let store = ConfigStore(localConfigURL: localURL, iCloudDriveRootURL: iCloudRoot)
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
}
#endif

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
