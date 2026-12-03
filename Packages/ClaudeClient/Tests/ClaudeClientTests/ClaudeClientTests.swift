import Foundation
import XCTest
@testable import ClaudeClient

final class ClaudeClientTests: XCTestCase {
    func testRequestUsesAPIFieldNames() throws {
        let api = ClaudeAPI(apiKey: "test-key", model: "claude-sonnet-5-5")
        let tool = Tool(
            name: "read_music_page",
            description: "Reads the page",
            inputSchema: .schema(properties: ["refresh": .property("boolean", "Read again")], required: []),
            cacheControl: .ephemeral
        )
        let messages = [
            Message.user("Hello"),
            Message(role: "assistant", content: [ContentBlock(type: "tool_use", id: "toolu_1", name: "read_music_page", input: .object([:]))]),
            Message(role: "user", content: [.toolResult(id: "toolu_1", content: [.text("63 pieces"), .image(jpeg: Data([1, 2, 3]))])])
        ]
        let request = try api.makeRequest(system: [.text("You help.")], tools: [tool], messages: messages, maxTokens: 1000)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "claude-sonnet-5-5")
        XCTAssertEqual(json["max_tokens"] as? Int, 1000)
        let tools = try XCTUnwrap(json["tools"] as? [[String: Any]])
        XCTAssertNotNil(tools[0]["input_schema"])
        XCTAssertEqual((tools[0]["cache_control"] as? [String: Any])?["type"] as? String, "ephemeral")
        let sent = try XCTUnwrap(json["messages"] as? [[String: Any]])
        let result = try XCTUnwrap((sent[2]["content"] as? [[String: Any]])?.first)
        XCTAssertEqual(result["type"] as? String, "tool_result")
        XCTAssertEqual(result["tool_use_id"] as? String, "toolu_1")
        XCTAssertNil(result["is_error"])
        XCTAssertNil(result["text"])
        let image = try XCTUnwrap((result["content"] as? [[String: Any]])?.last)
        let source = try XCTUnwrap(image["source"] as? [String: Any])
        XCTAssertEqual(source["media_type"] as? String, "image/jpeg")
        XCTAssertEqual(source["data"] as? String, Data([1, 2, 3]).base64EncodedString())
    }

    func testDecodesToolUseResponse() throws {
        let json = """
        {"id": "msg_1", "type": "message", "role": "assistant", "model": "claude-sonnet-5-5",
         "content": [
           {"type": "text", "text": "Let me look at the page."},
           {"type": "tool_use", "id": "toolu_2", "name": "screenshot_page",
            "input": {"path": "/music", "device": "desktop", "with_draft_styles": true, "scroll_y": 1200}}
         ],
         "stop_reason": "tool_use",
         "usage": {"input_tokens": 1200, "output_tokens": 80, "cache_read_input_tokens": 900}}
        """
        let response = try JSONDecoder().decode(MessageResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.stopReason, "tool_use")
        XCTAssertEqual(response.text, "Let me look at the page.")
        let call = try XCTUnwrap(response.toolCalls.first)
        XCTAssertEqual(call.name, "screenshot_page")
        XCTAssertEqual(call.input?["path"]?.stringValue, "/music")
        XCTAssertEqual(call.input?["with_draft_styles"]?.boolValue, true)
        XCTAssertEqual(call.input?["scroll_y"]?.intValue, 1200)
        XCTAssertEqual(response.usage?.cacheReadInputTokens, 900)
    }

    func testJSONValueRoundTrip() throws {
        let value: JSONValue = .object(["a": .array([.string("x"), .number(2), .bool(true), .null])])
        let data = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: data), value)
    }

    func testErrorMapping() {
        let body = Data(#"{"type":"error","error":{"type":"invalid_request_error","message":"prompt is too long"}}"#.utf8)
        XCTAssertEqual(ClaudeAPI.error(status: 400, data: body), .badRequest("prompt is too long"))
        XCTAssertEqual(ClaudeAPI.error(status: 401, data: Data()), .invalidKey)
        XCTAssertEqual(ClaudeAPI.error(status: 529, data: Data()), .overloaded)
        XCTAssertEqual(ClaudeAPI.error(status: 429, data: Data()), .rateLimited)
    }
}
