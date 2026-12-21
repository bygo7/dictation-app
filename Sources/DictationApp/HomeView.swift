import AppKit
import DictationCore
import SwiftUI

// MARK: - Shared surface

/// A raised card with a hairline rule, the same surface the setup wizard uses.
struct WrenCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.rule.opacity(0.8), lineWidth: 1))
            .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.05), radius: 10, x: 0, y: 3)
    }
}

/// A switch row: label on the left, the switch on the right, tinted with the brand color.
struct WrenToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 12)
            Toggle("", isOn: configuration.$isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

// MARK: - Home

struct HomePage: View {
    @ObservedObject var coordinator: DictationCoordinator
    @ObservedObject var history: HistoryStore
    let openTab: (SettingsTab) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        let stats = history.stats
        VStack(alignment: .leading, spacing: 22) {
            header(theme)

            if let problem = setupProblem {
                Button { openTab(problem.tab) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(theme.warning)
                        Text(problem.message).font(.system(size: 13))
                        Spacer()
                        Text("Fix").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.accentText)
                    }
                    .padding(12)
                    .background(theme.accentWash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                StatTile(icon: "text.word.spacing", value: "\(stats.totalWords)", unit: stats.totalWords == 1 ? "word" : "words", label: "Dictated")
                StatTile(icon: "clock.badge.checkmark", value: "\(stats.minutesSaved)", unit: stats.minutesSaved == 1 ? "min" : "mins", label: "Time saved")
                StatTile(icon: "flame.fill", value: "\(stats.dayStreak)", unit: stats.dayStreak == 1 ? "day" : "days", label: "Streak")
                StatTile(icon: "gauge.with.needle", value: "\(stats.averageWPM)", unit: "wpm", label: "Average speed")
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Recent").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if !history.entries.isEmpty {
                        Button("See all") { openTab(.history) }
                            .buttonStyle(.plain)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.accentText)
                    }
                }
                if history.entries.isEmpty {
                    EmptyHistory(hotkey: coordinator.config.hotkey.shortName)
                } else {
                    WrenCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(history.entries.prefix(5).enumerated()), id: \.element.id) { index, entry in
                                if index > 0 { Rectangle().fill(theme.rule).frame(height: 1) }
                                HistoryRow(entry: entry, history: history, showsDate: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func header(_ theme: WizardTheme) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text("Hold")
                    Text(coordinator.config.hotkey.shortName)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.keyEdge, lineWidth: 1))
                    Text("to dictate anywhere")
                }
                .font(.system(size: 28, weight: .semibold, design: .serif))
                Text(coordinator.config.enableDoubleTapHandsFree
                     ? "Double-tap it to keep recording hands-free."
                     : "Release it and Wren types what you said.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.ink2)
            }
            Spacer()
            Button { openTab(.prompt) } label: {
                HStack(spacing: 6) {
                    Image(systemName: coordinator.config.promptPreset.iconName)
                    Text(modeName)
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.accentText)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(theme.accentWash, in: Capsule())
            }
            .buttonStyle(.plain)
            .help("Change mode")
        }
    }

    private var modeName: String {
        coordinator.config.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? coordinator.config.promptPreset.displayName
            : "Custom"
    }

    private var setupProblem: (message: String, tab: SettingsTab)? {
        if coordinator.effectiveAPIKey == nil {
            return ("Add a Groq API key so Wren can transcribe.", .general)
        }
        if !coordinator.permissions.allGranted {
            return ("Wren needs \(coordinator.permissions.missingSummary.joined(separator: ", ")) permission.", .permissions)
        }
        return nil
    }
}

private struct StatTile: View {
    let icon: String
    let value: String
    let unit: String
    let label: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        WrenCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.accentText)
                        .frame(width: 24, height: 24)
                        .background(theme.accentWash, in: Circle())
                    Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.ink2)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(.system(size: 28, weight: .semibold, design: .serif)).monospacedDigit()
                    Text(unit).font(.system(size: 12)).foregroundStyle(theme.ink3)
                }
            }
        }
    }
}

private struct EmptyHistory: View {
    let hotkey: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        WrenCard(padding: 28) {
            VStack(spacing: 8) {
                Image(systemName: "waveform").font(.system(size: 22)).foregroundStyle(theme.ink3)
                Text("Nothing dictated yet").font(.system(size: 14, weight: .semibold))
                Text("Hold \(hotkey), say something, and it shows up here.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.ink2)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - History

struct HistoryPage: View {
    @ObservedObject var coordinator: DictationCoordinator
    @ObservedObject var history: HistoryStore
    @State private var query = ""
    @State private var confirmClear = false
    @Environment(\.colorScheme) private var scheme

    private var filtered: [DictationEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return history.entries }
        return history.entries.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(theme.ink3)
                    TextField("Search \(history.entries.count) dictations", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.rule, lineWidth: 1))

                Button("Clear all") { confirmClear = true }
                    .disabled(history.entries.isEmpty)
                    .controlSize(.regular)
            }
            .confirmationDialog("Delete all dictation history?", isPresented: $confirmClear) {
                Button("Delete all", role: .destructive) { history.clear() }
            } message: {
                Text("History is stored only on this Mac. This cannot be undone.")
            }

            if filtered.isEmpty {
                if history.entries.isEmpty {
                    EmptyHistory(hotkey: coordinator.config.hotkey.shortName)
                } else {
                    Text("No dictations match \"\(query)\".")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.ink2)
                        .padding(.top, 8)
                }
            } else {
                ForEach(groupedDays, id: \.day) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(dayTitle(group.day)).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.ink3)
                        WrenCard(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                                    if index > 0 { Rectangle().fill(theme.rule).frame(height: 1) }
                                    HistoryRow(entry: entry, history: history, showsDate: false)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var groupedDays: [(day: Date, entries: [DictationEntry])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

private struct HistoryRow: View {
    let entry: DictationEntry
    @ObservedObject var history: HistoryStore
    let showsDate: Bool
    @State private var hovering = false
    @State private var copied = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = WizardTheme(scheme: scheme)
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                if showsDate {
                    Text(entry.date.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.ink2)
                }
                Text(entry.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.ink3)
            }
            .monospacedDigit()
            .frame(width: 64, alignment: .leading)
            .padding(.top, 1)
            Text(entry.text)
                .font(.system(size: 13))
                .lineLimit(showsDate ? 2 : 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            HStack(spacing: 4) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.text, forType: .string)
                    copied = true
                    Task { try? await Task.sleep(nanoseconds: 1_200_000_000); copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .frame(width: 24, height: 24)
                }
                .help("Copy")
                Button { history.delete(entry) } label: {
                    Image(systemName: "trash").frame(width: 24, height: 24)
                }
                .help("Delete")
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.ink2)
            .opacity(hovering ? 1 : 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(hovering ? theme.well.opacity(0.6) : .clear)
        .onHover { hovering = $0 }
    }
}
