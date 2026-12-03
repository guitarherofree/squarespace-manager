import Foundation
import GitHubReleaseUpdater
import Observation

/// The Claude API key (in the Keychain) and which Claude model the assistant uses.
@MainActor
@Observable
final class ClaudeSettings {
    struct ModelChoice: Identifiable, Hashable {
        let id: String
        let name: String
        let detail: String
    }

    static let models = [
        ModelChoice(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5",
                    detail: "Fast and capable. Recommended for everyday changes."),
        ModelChoice(id: "claude-opus-5-5", name: "Claude Opus 5.5",
                    detail: "The most capable model, for harder design work. Costs about twice as much.")
    ]

    static let consoleURL = URL(string: "https://platform.claude.com/")!

    private static let modelDefaultsKey = "ClaudeModel"

    private(set) var hasKey: Bool
    private(set) var model: String

    @ObservationIgnored private let store = TokenStore(service: "Website Claude API key", account: "anthropic")
    @ObservationIgnored private var cachedKey: String?

    init() {
        hasKey = store.exists()
        let saved = UserDefaults.standard.string(forKey: Self.modelDefaultsKey)
        model = Self.models.contains { $0.id == saved } ? saved! : Self.models[0].id
    }

    var modelName: String {
        Self.models.first { $0.id == model }?.name ?? model
    }

    func setModel(_ id: String) {
        guard Self.models.contains(where: { $0.id == id }) else { return }
        model = id
        UserDefaults.standard.set(id, forKey: Self.modelDefaultsKey)
    }

    /// The key, read from the Keychain once per launch. Never logged or shown.
    func apiKey() -> String? {
        if let cachedKey { return cachedKey }
        let key = store.read()
        cachedKey = key
        hasKey = key != nil
        return key
    }

    /// Saves a key. Returns false if it doesn't look like a Claude API key or couldn't be saved.
    @discardableResult
    func saveKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.looksLikeKey(trimmed), store.save(trimmed) else { return false }
        cachedKey = trimmed
        hasKey = true
        return true
    }

    func removeKey() {
        store.delete()
        cachedKey = nil
        hasKey = false
    }

    static func looksLikeKey(_ key: String) -> Bool {
        key.hasPrefix("sk-ant-") && key.count > 20 && !key.contains(where: \.isWhitespace)
    }
}
