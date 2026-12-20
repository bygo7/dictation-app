import Foundation
import Testing
@testable import DictationCore

@Suite("HistoryStore")
struct HistoryStoreTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func entry(_ text: String, daysAgo: Int, seconds: Double, now: Date) -> DictationEntry {
        DictationEntry(date: calendar.date(byAdding: .day, value: -daysAgo, to: now)!, text: text, audioSeconds: seconds, mode: "clean")
    }

    @Test func countsWordsByWhitespace() {
        #expect(DictationEntry.countWords(in: "hello there  world") == 3)
        #expect(DictationEntry.countWords(in: "이번 PR에서 API 수정") == 4)
        #expect(DictationEntry.countWords(in: "   ") == 0)
    }

    @Test func emptyHistoryHasZeroStats() {
        let stats = HistoryStore.stats(for: [], now: Date(), calendar: calendar)
        #expect(stats == DictationStats(totalWords: 0, minutesSaved: 0, dayStreak: 0, averageWPM: 0))
    }

    @Test func streakCountsConsecutiveDays() {
        let now = Date()
        let throughToday = [entry("a b", daysAgo: 0, seconds: 2, now: now), entry("c d", daysAgo: 1, seconds: 2, now: now), entry("e f", daysAgo: 2, seconds: 2, now: now)]
        #expect(HistoryStore.stats(for: throughToday, now: now, calendar: calendar).dayStreak == 3)

        let endedYesterday = [entry("a b", daysAgo: 1, seconds: 2, now: now), entry("c d", daysAgo: 2, seconds: 2, now: now)]
        #expect(HistoryStore.stats(for: endedYesterday, now: now, calendar: calendar).dayStreak == 2)

        let gap = [entry("a b", daysAgo: 0, seconds: 2, now: now), entry("c d", daysAgo: 3, seconds: 2, now: now)]
        #expect(HistoryStore.stats(for: gap, now: now, calendar: calendar).dayStreak == 1)

        let stale = [entry("a b", daysAgo: 4, seconds: 2, now: now)]
        #expect(HistoryStore.stats(for: stale, now: now, calendar: calendar).dayStreak == 0)
    }

    @Test func averageSpeedAndTimeSaved() {
        let now = Date()
        // 120 words in 60 seconds is 120 wpm. Typing them at 40 wpm takes 3 minutes, so 2 are saved.
        let text = Array(repeating: "word", count: 120).joined(separator: " ")
        let stats = HistoryStore.stats(for: [entry(text, daysAgo: 0, seconds: 60, now: now)], now: now, calendar: calendar)
        #expect(stats.totalWords == 120)
        #expect(stats.averageWPM == 120)
        #expect(stats.minutesSaved == 2)
    }

    @MainActor
    @Test func recordPersistsAndReloads() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wren-history-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = HistoryStore(fileURL: url)
        store.record(text: "  ship it  ", audioSeconds: 3, mode: "clean")
        store.record(text: "   ", audioSeconds: 1, mode: "clean")
        #expect(store.entries.count == 1)
        #expect(store.entries.first?.text == "ship it")

        let reloaded = HistoryStore(fileURL: url)
        #expect(reloaded.entries.count == 1)
        #expect(reloaded.entries.first?.wordCount == 2)

        reloaded.clear()
        #expect(HistoryStore(fileURL: url).entries.isEmpty)
    }
}
