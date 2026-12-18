import Foundation

public enum PromptBuilder {
    public static let defaultSystemPrompt = """
    You are a precision dictation editor. Clean up the user's raw speech-to-text transcript while preserving their exact meaning, tone, and language.

    Rules:
    - Fix punctuation, capitalization, spacing, and obvious speech-recognition typos.
    - Remove spoken filler words and hesitations (e.g. "um", "uh", "er", "ah", "you know", filler "like").
    - Resolve spoken self-corrections naturally (e.g. "meet at 3, sorry 4" -> "meet at 4").
    - Preserve technical terms, code identifiers, CLI commands, file paths, acronyms, and numbers accurately.
    - Do not summarize, add commentary, wrap in quotes, or answer the prompt.
    - Return ONLY the cleaned text.
    """

    public static func parseVocabulary(from raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",\n;")
        var seen = Set<String>()
        var result: [String] = []

        for token in raw.components(separatedBy: separators) {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    public static func formatVocabulary(_ terms: [String]) -> String {
        terms
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    public static func buildCleanupSystemPrompt(customPrompt: String, vocabulary: [String]) -> String {
        let trimmedCustom = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let basePrompt = trimmedCustom.isEmpty ? defaultSystemPrompt : trimmedCustom

        let cleanedVocab = vocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !cleanedVocab.isEmpty else {
            return basePrompt
        }

        return """
        \(basePrompt)

        Custom dictionary (prefer these exact spellings and casing when relevant):
        \(cleanedVocab.joined(separator: ", "))
        """
    }

    public static func buildWhisperPrompt(vocabulary: [String]) -> String? {
        let cleanedVocab = vocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !cleanedVocab.isEmpty else {
            return nil
        }

        // Whisper accepts a short prompt hint to bias recognition of domain-specific spelling.
        return cleanedVocab.joined(separator: ", ")
    }
}
