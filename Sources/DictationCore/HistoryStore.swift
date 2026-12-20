import Combine
import Foundation

/// One finished dictation, kept on this Mac so Home can show history and stats.
public struct DictationEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let text: String
    public let wordCount: Int
    public let audioSeconds: Double
    public let mode: String

    public init(id: UUID = UUID(), date: Date = Date(), text: String, audioSeconds: Double, mode: String) {
        self.id = id
        self.date = date
        self.text = text
        self.wordCount = DictationEntry.countWords(in: text)
        self.audioSeconds = audioSeconds
        self.mode = mode
    }

    /// Korean and other unspaced scripts have no spaces between every word, so count
    /// whitespace-separated tokens. That is close enough for a "words dictated" card.
    public static func countWords(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }
}

public struct DictationStats: Equatable, Sendable {
    public var totalWords: Int
    public var minutesSaved: Int
    public var dayStreak: Int
    public var averageWPM: Int
}

@MainActor
public final class HistoryStore: ObservableObject {
    @Published public private(set) var entries: [DictationEntry] = []

    private let fileURL: URL
    private static let maxEntries = 2_000
    /// Typing speed used to estimate time saved. The average typist manages about 40 wpm.
    private nonisolated static let typingWPM = 40.0

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? HistoryStore.defaultFileURL()
        load()
    }

    /// Folder for Wren's own files. `WREN_CONFIG_DIR` overrides it, which lets tests and
    /// screenshots run against sample data without touching the real files.
    public nonisolated static func supportDirectory() -> URL {
        if let override = ProcessInfo.processInfo.environment["WREN_CONFIG_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("wren", isDirectory: true)
    }

    public nonisolated static func defaultFileURL() -> URL {
        supportDirectory().appendingPathComponent("history.json")
    }

    public func record(text: String, audioSeconds: Double, mode: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        entries.insert(DictationEntry(text: trimmed, audioSeconds: audioSeconds, mode: mode), at: 0)
        if entries.count > HistoryStore.maxEntries {
            entries.removeLast(entries.count - HistoryStore.maxEntries)
        }
        save()
    }

    public func delete(_ entry: DictationEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    public func clear() {
        entries = []
        save()
    }

    public var stats: DictationStats {
        HistoryStore.stats(for: entries)
    }

    public nonisolated static func stats(for entries: [DictationEntry], now: Date = Date(), calendar: Calendar = .current) -> DictationStats {
        let words = entries.reduce(0) { $0 + $1.wordCount }
        let spokenSeconds = entries.reduce(0) { $0 + $1.audioSeconds }
        let typingSeconds = Double(words) / typingWPM * 60
        let savedSeconds = max(0, typingSeconds - spokenSeconds)
        let wpm = spokenSeconds >= 1 ? Int((Double(words) / spokenSeconds * 60).rounded()) : 0

        let days = Set(entries.map { calendar.startOfDay(for: $0.date) })
        var streak = 0
        var day = calendar.startOfDay(for: now)
        // A streak that ended yesterday still counts until today is over.
        if !days.contains(day), let yesterday = calendar.date(byAdding: .day, value: -1, to: day) {
            day = yesterday
        }
        while days.contains(day) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }

        return DictationStats(
            totalWords: words,
            minutesSaved: Int((savedSeconds / 60).rounded()),
            dayStreak: streak,
            averageWPM: wpm
        )
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = (try? decoder.decode([DictationEntry].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
