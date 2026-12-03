import Foundation

/// One block of message content: text, an image, a tool call from Claude, or a tool's result.
/// A flat struct whose unused fields stay nil and are left out of the JSON.
public struct ContentBlock: Codable, Equatable, Sendable {
    public struct ImageSource: Codable, Equatable, Sendable {
        public var type: String
        public var mediaType: String
        public var data: String

        enum CodingKeys: String, CodingKey {
            case type, data
            case mediaType = "media_type"
        }
    }

    public struct CacheControl: Codable, Equatable, Sendable {
        public var type: String
        public static let ephemeral = CacheControl(type: "ephemeral")
    }

    public var type: String
    public var text: String?
    public var id: String?
    public var name: String?
    public var input: JSONValue?
    public var toolUseID: String?
    public var content: [ContentBlock]?
    public var isError: Bool?
    public var source: ImageSource?
    public var cacheControl: CacheControl?

    enum CodingKeys: String, CodingKey {
        case type, text, id, name, input, content, source
        case toolUseID = "tool_use_id"
        case isError = "is_error"
        case cacheControl = "cache_control"
    }

    public init(type: String, text: String? = nil, id: String? = nil, name: String? = nil, input: JSONValue? = nil,
                toolUseID: String? = nil, content: [ContentBlock]? = nil, isError: Bool? = nil,
                source: ImageSource? = nil, cacheControl: CacheControl? = nil) {
        self.type = type
        self.text = text
        self.id = id
        self.name = name
        self.input = input
        self.toolUseID = toolUseID
        self.content = content
        self.isError = isError
        self.source = source
        self.cacheControl = cacheControl
    }

    public static func text(_ text: String) -> ContentBlock {
        ContentBlock(type: "text", text: text)
    }

    public static func image(jpeg data: Data) -> ContentBlock {
        ContentBlock(type: "image", source: ImageSource(type: "base64", mediaType: "image/jpeg", data: data.base64EncodedString()))
    }

    public static func toolResult(id: String, content: [ContentBlock], isError: Bool = false) -> ContentBlock {
        ContentBlock(type: "tool_result", toolUseID: id, content: content, isError: isError ? true : nil)
    }
}

public struct Message: Codable, Equatable, Sendable {
    public var role: String
    public var content: [ContentBlock]

    public init(role: String, content: [ContentBlock]) {
        self.role = role
        self.content = content
    }

    public static func user(_ text: String) -> Message {
        Message(role: "user", content: [.text(text)])
    }
}

public struct Tool: Codable, Equatable, Sendable {
    public var name: String
    public var description: String
    public var inputSchema: JSONValue
    public var cacheControl: ContentBlock.CacheControl?

    enum CodingKeys: String, CodingKey {
        case name, description
        case inputSchema = "input_schema"
        case cacheControl = "cache_control"
    }

    public init(name: String, description: String, inputSchema: JSONValue, cacheControl: ContentBlock.CacheControl? = nil) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
        self.cacheControl = cacheControl
    }
}

public struct MessageRequest: Encodable, Sendable {
    public var model: String
    public var maxTokens: Int
    public var system: [ContentBlock]
    public var tools: [Tool]
    public var messages: [Message]

    enum CodingKeys: String, CodingKey {
        case model, system, tools, messages
        case maxTokens = "max_tokens"
    }
}

public struct Usage: Decodable, Equatable, Sendable {
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var cacheReadInputTokens: Int?
    public var cacheCreationInputTokens: Int?

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
    }
}

public struct MessageResponse: Decodable, Equatable, Sendable {
    public var id: String
    public var content: [ContentBlock]
    public var stopReason: String?
    public var usage: Usage?

    enum CodingKeys: String, CodingKey {
        case id, content, usage
        case stopReason = "stop_reason"
    }

    public var text: String {
        content.filter { $0.type == "text" }.compactMap(\.text).joined(separator: "\n\n")
    }

    public var toolCalls: [ContentBlock] {
        content.filter { $0.type == "tool_use" }
    }
}

struct APIErrorEnvelope: Decodable {
    struct Detail: Decodable {
        var type: String?
        var message: String?
    }
    var error: Detail?
}
