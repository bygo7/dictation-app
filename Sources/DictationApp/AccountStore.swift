import AppKit
import CryptoKit
import DictationCore
import Foundation
import Network

/// The signed-in Google profile. Wren keeps only the name, email and picture link.
/// It never stores a Google token, because nothing in the app needs one yet.
struct WrenAccount: Codable, Equatable {
    var name: String
    var email: String
    var pictureURL: String?
    var signedInAt: Date

    var initials: String {
        let parts = name.split(separator: " ").prefix(2).compactMap { $0.first }
        let text = String(parts).uppercased()
        return text.isEmpty ? String(email.prefix(1)).uppercased() : text
    }
}

/// Google OAuth client for a "Desktop app" credential. The client ID is not a secret.
/// Google still wants the matching client secret in the token call for desktop clients,
/// and it also treats that value as public for installed apps.
struct GoogleOAuthConfig: Equatable {
    let clientID: String
    let clientSecret: String?

    /// Looks in ~/.config/wren/google_oauth.json first, then in the app's Info.plist.
    static func load() -> GoogleOAuthConfig? {
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/wren/google_oauth.json")
        if let data = try? Data(contentsOf: file),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: String],
           let id = json["clientID"], !id.isEmpty {
            return GoogleOAuthConfig(clientID: id, clientSecret: json["clientSecret"])
        }
        if let id = Bundle.main.object(forInfoDictionaryKey: "WrenGoogleClientID") as? String, !id.isEmpty {
            let secret = Bundle.main.object(forInfoDictionaryKey: "WrenGoogleClientSecret") as? String
            return GoogleOAuthConfig(clientID: id, clientSecret: secret?.isEmpty == false ? secret : nil)
        }
        return nil
    }
}

enum AccountError: LocalizedError {
    case notConfigured
    case timedOut
    case denied(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Google sign-in is not set up in this build yet."
        case .timedOut:
            return "Sign-in took too long. Try again."
        case .denied(let reason):
            return "Google did not allow the sign-in (\(reason))."
        case .server(let message):
            return message
        }
    }
}

@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var account: WrenAccount?
    @Published private(set) var isSigningIn = false
    @Published private(set) var errorMessage: String?
    /// True once the person signed in or chose to continue without an account.
    @Published private(set) var hasSeenLogin: Bool

    private struct Persisted: Codable {
        var account: WrenAccount?
        var hasSeenLogin: Bool
    }

    private let fileURL: URL
    private var signInTask: Task<Void, Never>?

    init(fileURL: URL? = nil) {
        let url = fileURL ?? HistoryStore.supportDirectory().appendingPathComponent("account.json")
        self.fileURL = url
        var loaded = Persisted(account: nil, hasSeenLogin: false)
        if let data = try? Data(contentsOf: url) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            loaded = (try? decoder.decode(Persisted.self, from: data)) ?? loaded
        }
        account = loaded.account
        hasSeenLogin = loaded.hasSeenLogin
    }

    var isConfigured: Bool { GoogleOAuthConfig.load() != nil }

    func continueWithoutAccount() {
        hasSeenLogin = true
        save()
    }

    func signOut() {
        account = nil
        save()
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        isSigningIn = false
    }

    func signIn() {
        guard !isSigningIn else { return }
        guard let config = GoogleOAuthConfig.load() else {
            errorMessage = AccountError.notConfigured.localizedDescription
            return
        }
        errorMessage = nil
        isSigningIn = true
        signInTask = Task { [weak self] in
            do {
                let profile = try await GoogleSignIn.run(config: config)
                guard let self, !Task.isCancelled else { return }
                self.account = profile
                self.hasSeenLogin = true
                self.isSigningIn = false
                self.save()
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.isSigningIn = false
            }
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(Persisted(account: account, hasSeenLogin: hasSeenLogin)) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

// MARK: - Google sign-in (OAuth code flow with PKCE and a loopback redirect)

enum GoogleSignIn {
    @MainActor
    static func run(config: GoogleOAuthConfig) async throws -> WrenAccount {
        let receiver = LoopbackReceiver()
        let port = try await receiver.start()
        defer { receiver.stop() }

        let verifier = randomURLSafe(byteCount: 32)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncoded
        let state = randomURLSafe(byteCount: 16)
        let redirect = "http://127.0.0.1:\(port)"

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "select_account")
        ]
        NSWorkspace.shared.open(components.url!)

        let callback = try await receiver.waitForCallback(timeoutSeconds: 180)
        if let error = callback["error"] { throw AccountError.denied(error) }
        guard callback["state"] == state, let code = callback["code"] else {
            throw AccountError.server("Google sent back an answer Wren did not expect.")
        }

        let accessToken = try await exchange(code: code, verifier: verifier, redirect: redirect, config: config)
        return try await fetchProfile(accessToken: accessToken)
    }

    private static func exchange(code: String, verifier: String, redirect: String, config: GoogleOAuthConfig) async throws -> String {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var fields = [
            "code": code,
            "client_id": config.clientID,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirect
        ]
        if let secret = config.clientSecret { fields["client_secret"] = secret }
        request.httpBody = fields
            .map { "\($0.key)=\($0.value.formURLEncoded)" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (response as? HTTPURLResponse)?.statusCode == 200, let token = json?["access_token"] as? String else {
            let detail = (json?["error_description"] as? String) ?? (json?["error"] as? String) ?? "token request failed"
            throw AccountError.server("Google sign-in failed: \(detail).")
        }
        return token
    }

    private static func fetchProfile(accessToken: String) async throws -> WrenAccount {
        var request = URLRequest(url: URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let email = json["email"] as? String else {
            throw AccountError.server("Could not read your Google profile.")
        }
        return WrenAccount(
            name: (json["name"] as? String) ?? email,
            email: email,
            pictureURL: json["picture"] as? String,
            signedInAt: Date()
        )
    }

    private static func randomURLSafe(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return Data(bytes).base64URLEncoded
    }
}

private extension Data {
    var base64URLEncoded: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private extension String {
    var formURLEncoded: String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
    }
}

/// A one-shot web server on 127.0.0.1 that catches Google's redirect.
final class LoopbackReceiver: @unchecked Sendable {
    private let queue = DispatchQueue(label: "wren.oauth.loopback")
    private var listener: NWListener?
    private var startContinuation: CheckedContinuation<UInt16, Error>?
    private var callbackContinuation: CheckedContinuation<[String: String], Error>?
    private var pendingCallback: [String: String]?

    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let parameters = NWParameters.tcp
                    parameters.requiredInterfaceType = .loopback
                    let listener = try NWListener(using: parameters, on: .any)
                    self.listener = listener
                    self.startContinuation = continuation
                    listener.stateUpdateHandler = { [weak self] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            if let port = listener.port?.rawValue {
                                self.startContinuation?.resume(returning: port)
                                self.startContinuation = nil
                            }
                        case .failed(let error):
                            self.startContinuation?.resume(throwing: error)
                            self.startContinuation = nil
                        default:
                            break
                        }
                    }
                    listener.newConnectionHandler = { [weak self] connection in
                        self?.handle(connection)
                    }
                    listener.start(queue: self.queue)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func waitForCallback(timeoutSeconds: Double) async throws -> [String: String] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                if let pending = self.pendingCallback {
                    self.pendingCallback = nil
                    continuation.resume(returning: pending)
                    return
                }
                self.callbackContinuation = continuation
                self.queue.asyncAfter(deadline: .now() + timeoutSeconds) { [weak self] in
                    guard let self, let waiting = self.callbackContinuation else { return }
                    self.callbackContinuation = nil
                    waiting.resume(throwing: AccountError.timedOut)
                }
            }
        }
    }

    func stop() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
            if let waiting = self.callbackContinuation {
                self.callbackContinuation = nil
                waiting.resume(throwing: CancellationError())
            }
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            // First line looks like: GET /?code=...&state=... HTTP/1.1
            let firstLine = request.split(separator: "\r\n").first.map(String.init) ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2, let url = URLComponents(string: "http://127.0.0.1" + parts[1]) else {
                connection.cancel()
                return
            }
            var query: [String: String] = [:]
            for item in url.queryItems ?? [] { query[item.name] = item.value ?? "" }

            if query["code"] != nil || query["error"] != nil {
                let ok = query["code"] != nil
                let body = Self.page(success: ok)
                let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in connection.cancel() })
                if let waiting = self.callbackContinuation {
                    self.callbackContinuation = nil
                    waiting.resume(returning: query)
                } else {
                    self.pendingCallback = query
                }
            } else {
                // Browsers also ask for /favicon.ico. Ignore anything that is not the redirect.
                let response = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    private static func page(success: Bool) -> String {
        let title = success ? "You're signed in to Wren" : "Sign-in was cancelled"
        let detail = success ? "You can close this tab and go back to Wren." : "Go back to Wren and try again."
        return """
        <!doctype html><meta charset="utf-8"><title>Wren</title>
        <body style="font-family:-apple-system,system-ui;background:#FBF8F3;color:#1E1A17;display:grid;place-items:center;height:100vh;margin:0">
        <div style="text-align:center"><h1 style="font-weight:600;font-size:26px;margin:0 0 8px">\(title)</h1>
        <p style="color:#625950;margin:0">\(detail)</p></div></body>
        """
    }
}
