import Foundation

public enum ClaudeError: LocalizedError, Equatable {
    case missingKey
    case invalidKey
    case rateLimited
    case overloaded
    case badRequest(String)
    case http(Int, String)

    public var errorDescription: String? {
        switch self {
        case .missingKey:
            return "Add your Claude API key in Settings › Claude."
        case .invalidKey:
            return "Claude didn't accept the API key. Check it in Settings › Claude."
        case .rateLimited:
            return "Claude is limiting requests on your account right now. Try again in a minute."
        case .overloaded:
            return "Claude is busy right now. Try again in a minute."
        case .badRequest(let message):
            return "Claude couldn't handle that request: \(message)"
        case .http(let status, let message):
            return "Claude answered with HTTP status \(status). \(message)"
        }
    }
}

/// Sends requests to the Claude Messages API.
public struct ClaudeAPI: Sendable {
    public var apiKey: String
    public var model: String
    public var endpoint: URL
    public var timeout: TimeInterval

    public init(apiKey: String, model: String,
                endpoint: URL = URL(string: "https://api.anthropic.com/v1/messages")!,
                timeout: TimeInterval = 180) {
        self.apiKey = apiKey
        self.model = model
        self.endpoint = endpoint
        self.timeout = timeout
    }

    public func makeRequest(system: [ContentBlock], tools: [Tool], messages: [Message], maxTokens: Int) throws -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let body = MessageRequest(model: model, maxTokens: maxTokens, system: system, tools: tools, messages: messages)
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    /// Sends one request. Retries once after a pause when Claude is busy or rate limited.
    public func send(system: [ContentBlock], tools: [Tool], messages: [Message], maxTokens: Int = 8000) async throws -> MessageResponse {
        guard !apiKey.isEmpty else { throw ClaudeError.missingKey }
        let request = try makeRequest(system: system, tools: tools, messages: messages, maxTokens: maxTokens)
        var attempt = 0
        while true {
            attempt += 1
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 {
                return try JSONDecoder().decode(MessageResponse.self, from: data)
            }
            let error = Self.error(status: status, data: data)
            if attempt < 2, error == .overloaded || error == .rateLimited {
                try await Task.sleep(nanoseconds: 8_000_000_000)
                continue
            }
            throw error
        }
    }

    static func error(status: Int, data: Data) -> ClaudeError {
        let message = (try? JSONDecoder().decode(APIErrorEnvelope.self, from: data))?.error?.message ?? ""
        switch status {
        case 401, 403: return .invalidKey
        case 429: return .rateLimited
        case 529, 503: return .overloaded
        case 400, 413: return .badRequest(message.isEmpty ? "the request was too large or malformed" : message)
        default: return .http(status, message)
        }
    }
}
