import CoreGraphics
import Foundation
import Testing
@testable import DictationCore

@Suite("HotkeyOption")
struct HotkeyOptionTests {
    @Test func oldSavedNamesStillDecode() throws {
        for (name, expected) in [("capsLock", HotkeyOption.capsLock), ("fnGlobe", .fnGlobe), ("rightOption", .rightOption), ("leftOption", .leftOption), ("rightCommand", .rightCommand), ("rightControl", .rightControl)] {
            let config = try JSONDecoder().decode(AppConfig.self, from: Data(#"{"hotkey":"\#(name)"}"#.utf8))
            #expect(config.hotkey == expected)
        }
    }

    @Test func anyKeySavesAndReloads() throws {
        let f5 = HotkeyOption(keyCode: 96)
        let encoded = try JSONEncoder().encode(AppConfig(hotkey: f5))
        #expect(String(data: encoded, encoding: .utf8)!.contains("\"key96\""))
        #expect(try JSONDecoder().decode(AppConfig.self, from: encoded).hotkey == f5)

        // The six keys from the old menu keep their old names, so older Wren versions can still read the file.
        let caps = try JSONEncoder().encode(AppConfig(hotkey: .capsLock))
        #expect(String(data: caps, encoding: .utf8)!.contains("\"capsLock\""))
    }

    @Test func unknownSavedValueFallsBackToCapsLock() throws {
        let config = try JSONDecoder().decode(AppConfig.self, from: Data(#"{"hotkey":"banana"}"#.utf8))
        #expect(config.hotkey == .capsLock)
    }

    @Test func classifiesKeys() {
        #expect(HotkeyOption(keyCode: 96).isTypingKey == false)   // F5
        #expect(HotkeyOption(keyCode: 0).isTypingKey == true)     // A
        #expect(HotkeyOption.fnGlobe.isTypingKey == false)
        #expect(HotkeyOption(keyCode: 56).isShift)
        #expect(HotkeyOption(keyCode: 96).isModifier == false)
        #expect(HotkeyOption.rightOption.isModifier)
        #expect(HotkeyOption(keyCode: 96).shortName == "F5")
        #expect(HotkeyOption(keyCode: 49).shortName == "Space")
    }

    @Test func regularKeyHotkeyHoldsAndReleases() {
        let listener = HotkeyListener(hotkey: HotkeyOption(keyCode: 96))
        let downs = Counter(), ups = Counter()
        listener.onKeyDown = { downs.bump() }
        listener.onKeyUp = { ups.bump() }

        #expect(listener.processHotkeyKey(isDown: true, timestamp: 1.0))
        #expect(listener.processHotkeyKey(isDown: true, timestamp: 1.1))   // a repeat must not restart it
        #expect(listener.processHotkeyKey(isDown: false, timestamp: 1.6))
        #expect(downs.value == 1)
        #expect(ups.value == 1)
    }

    @Test func modifierHotkeyIgnoresRegularKeyPath() {
        let listener = HotkeyListener(hotkey: .rightOption)
        #expect(listener.processHotkeyKey(isDown: true) == false)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func bump() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
