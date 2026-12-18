import Foundation

public enum GroqError: LocalizedError, Sendable {
    case missingAPIKey
    case invalidResponse
    case httpError(statusCode: Int, message: String)
    case emptyTranscription

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Missing Groq API key. Add it in Settings or set GROQ_API_KEY."
        case .invalidResponse:
            return "Received an invalid response from Groq."
        case .httpError(let statusCode, let message):
            if statusCode == 401 {
                return "Invalid Groq API key (401). Check Settings or GROQ_API_KEY."
            }
            if statusCode == 429 {
                return "Groq rate limit exceeded (429). Please try again shortly."
            }
            return "Groq API error (\(statusCode)): \(message)"
        case .emptyTranscription:
            return "No speech detected in recording."
        }
    }
}

public final class GroqClient: Sendable {
    public static let transcriptionsEndpoint = URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!
    public static let chatCompletionsEndpoint = URL(string: "https://api.groq.com/openai/v1/chat/completions")!

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 60
            self.session = URLSession(configuration: config)
        }
    }

    public func transcribe(
        wavData: Data,
        apiKey: String,
        model: String = AppConfig.defaultWhisperModel,
        language: String? = nil,
        prompt: String? = nil
    ) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GroqError.missingAPIKey
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: Self.transcriptionsEndpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        request.httpBody = Self.buildMultipartBody(
            boundary: boundary,
            wavData: wavData,
            model: model,
            language: language,
            prompt: prompt
        )

        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response, data: data)

        let decoded = try JSONDecoder().decode(TranscriptionResponse.self, from: data)
        return decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func cleanup(
        transcript: String,
        apiKey: String,
        model: String = AppConfig.defaultCleanupModel,
        systemPrompt: String
    ) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GroqError.missingAPIKey
        }

        let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTranscript.isEmpty else {
            return ""
        }

        var request = URLRequest(url: Self.chatCompletionsEndpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload = ChatCompletionRequest(
            model: model,
            temperature: 0.0,
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: trimmedTranscript)
            ]
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response, data: data)

        let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        let cleaned = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return cleaned.isEmpty ? trimmedTranscript : cleaned
    }

    static func buildMultipartBody(
        boundary: String,
        wavData: Data,
        model: String,
        language: String?,
        prompt: String?
    ) -> Data {
        var body = Data()

        func appendField(name: String, value: String) {
            body.append(contentsOf: "--\(boundary)\r\n".utf8)
            body.append(contentsOf: "Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8)
            body.append(contentsOf: "\(value)\r\n".utf8)
        }

        appendField(name: "model", value: model)
        appendField(name: "response_format", value: "json")
        appendField(name: "temperature", value: "0")

        if let language = language?.trimmingCharacters(in: .whitespacesAndNewlines), !language.isEmpty {
            appendField(name: "language", value: language)
        }

        if let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            appendField(name: "prompt", value: prompt)
        }

        body.append(contentsOf: "--\(boundary)\r\n".utf8)
        body.append(contentsOf: "Content-Disposition: form-data; name=\"file\"; filename=\"dictation.wav\"\r\n".utf8)
        body.append(contentsOf: "Content-Type: audio/wav\r\n\r\n".utf8)
        body.append(wavData)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)

        return body
    }

    private func validateHTTPResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw GroqError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let apiMessage = (try? JSONDecoder().decode(GroqErrorEnvelope.self, from: data))?.error.message
            let fallback = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Request failed"
            throw GroqError.httpError(statusCode: http.statusCode, message: apiMessage ?? fallback)
        }
    }
}

private struct TranscriptionResponse: Decodable {
    let text: String
}

private struct ChatCompletionRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    let model: String
    let temperature: Double
    let messages: [Message]
}

private struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }
        let message: Message
    }
    let choices: [Choice]
}

private struct GroqErrorEnvelope: Decodable {
    struct ErrorDetail: Decodable {
        let message: String
    }
    let error: ErrorDetail
}
