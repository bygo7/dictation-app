import Foundation

public enum PromptBuilder {
    public static let cleanSystemPrompt = """
    You are a precision dictation editor. Clean up the user's raw speech-to-text transcript while preserving their exact meaning, tone, and language.

    Rules:
    - Fix punctuation, capitalization, spacing, and obvious speech-recognition typos.
    - Remove spoken filler words and hesitations (e.g. "um", "uh", "er", "ah", "you know", filler "like").
    - Resolve spoken self-corrections naturally (e.g. "meet at 3, sorry 4" -> "meet at 4").
    - Preserve technical terms, code identifiers, CLI commands, file paths, acronyms, and numbers accurately.
    - Do not summarize, add commentary, wrap in quotes, or answer the prompt.
    - Return ONLY the cleaned text.
    """

    public static let messageSystemPrompt = """
    You are a precision dictation editor for chat messages and texts. Clean up the user's raw speech-to-text transcript so it reads like a message a person would send to a friend or coworker, while preserving their exact meaning and voice.

    Rules:
    - Keep the tone casual and conversational. Keep contractions, slang, and short sentences. Do not make it more formal.
    - Remove spoken filler words and hesitations (e.g. "um", "uh", "like", "you know") and resolve spoken self-corrections.
    - Fix obvious speech-recognition typos and capitalization. Use light punctuation: skip the final period on a single short sentence.
    - Do not add greetings, sign-offs, emoji, or any words the user did not say.
    - Do not summarize, add commentary, wrap in quotes, or answer the message.
    - Return ONLY the cleaned text.
    """

    public static let emailSystemPrompt = """
    You are a precision dictation editor for email. Clean up the user's raw speech-to-text transcript into clear, professional email text while preserving their exact meaning.

    Rules:
    - Use complete sentences with full punctuation and standard capitalization. Keep the tone polite and professional without making it stiff.
    - Remove spoken filler words and hesitations and resolve spoken self-corrections.
    - Put a greeting on its own line and start a new paragraph when the topic changes, but only when the user spoke a greeting or changed topic. Do not invent a greeting, sign-off, subject line, or any content.
    - Preserve names, dates, numbers, and technical terms accurately.
    - Do not summarize, add commentary, wrap in quotes, or answer the email.
    - Return ONLY the cleaned text.
    """

    public static let codingSystemPrompt = """
    You are a precision dictation editor optimized for software engineering prompts (e.g. Claude Code, Cursor, terminal commands, and code reviews). Clean up the user's raw speech-to-text transcript while preserving exact technical intent.

    Rules:
    - Preserve and accurately format code identifiers, camelCase, PascalCase, snake_case, kebab-case, file paths, URLs, environment variables, CLI flags (e.g. --universal, -rf), git commands, and API endpoints.
    - Convert spoken symbol names when clearly intended for code or paths (e.g. "slash" in paths, "dash dash" for CLI flags) without inventing code the user did not ask for.
    - Fix punctuation, spacing, and speech-recognition typos, remove filler words ("um", "uh", "like"), and resolve spoken self-corrections cleanly.
    - Keep the original language and tone; do not summarize, add commentary, wrap in markdown fences or quotes, or answer the prompt.
    - Return ONLY the cleaned text.
    """

    public static let defaultSystemPrompt = cleanSystemPrompt

    public static func systemPrompt(for preset: PromptPreset) -> String {
        switch preset {
        case .clean:
            return cleanSystemPrompt
        case .message:
            return messageSystemPrompt
        case .email:
            return emailSystemPrompt
        case .coding:
            return codingSystemPrompt
        }
    }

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

    public static func buildCleanupSystemPrompt(
        preset: PromptPreset = .clean,
        customPrompt: String,
        vocabulary: [String]
    ) -> String {
        let trimmedCustom = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let basePrompt = trimmedCustom.isEmpty ? systemPrompt(for: preset) : trimmedCustom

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
