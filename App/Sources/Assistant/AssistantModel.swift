import ClaudeClient
import Foundation
import Observation
import SiteKit

/// One conversation with Claude about one site. Claude works through the tools in
/// AssistantToolbox; this keeps the chat for the window and the message history for the API.
@MainActor
@Observable
final class AssistantModel {
    struct Entry: Identifiable, Equatable {
        enum Kind: Equatable {
            case user, assistant, activity, problem
        }

        let id = UUID()
        var kind: Kind
        var text: String
        var image: Data?
        var isRunning = false
        var failed = false
    }

    let siteID: UUID
    private(set) var entries: [Entry] = []
    private(set) var isWorking = false
    private(set) var inputTokens = 0
    private(set) var outputTokens = 0
    var draft = ""

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var messages: [Message] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Changes when the conversation starts over, so work from an earlier one is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let inspector: PageInspector

    private static let maxSteps = 24
    private static let keptImages = 2

    init(siteID: UUID, app: AppModel) {
        self.siteID = siteID
        self.app = app
        inspector = PageInspector()
    }

    static let suggestions = [
        "Add my new pieces to the Music page",
        "Make the Music page look cleaner and more professional",
        "Show me how the Music page looks on a phone",
        "Make the year headings stand out more",
        "What changed on the site since the last snapshot?"
    ]

    var isEmpty: Bool { entries.isEmpty }

    // MARK: - Conversation

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isWorking else { return }
        draft = ""
        entries.append(Entry(kind: .user, text: trimmed))
        repairHistory()
        if let last = messages.last, last.role == "user" {
            messages[messages.count - 1].content.append(.text(trimmed))
        } else {
            messages.append(.user(trimmed))
        }
        isWorking = true
        let current = generation
        task = Task { [weak self] in
            await self?.run(generation: current)
            self?.finishWork(generation: current)
        }
    }

    func stop() {
        task?.cancel()
    }

    /// Starts over. The draft styles and prepared files stay as they are.
    func clear() {
        task?.cancel()
        task = nil
        generation += 1
        entries = []
        messages = []
        inputTokens = 0
        outputTokens = 0
        isWorking = false
    }

    private func finishWork(generation current: Int) {
        guard current == generation else { return }
        for index in entries.indices where entries[index].isRunning {
            entries[index].isRunning = false
        }
        if task?.isCancelled == true {
            entries.append(Entry(kind: .problem, text: "Stopped."))
        }
        task = nil
        isWorking = false
    }

    private func isCurrent(_ current: Int) -> Bool {
        current == generation && !Task.isCancelled
    }

    private func run(generation current: Int) async {
        guard let app else { return }
        guard let key = app.claude.apiKey() else {
            entries.append(Entry(kind: .problem, text: "Add your Claude API key in Settings › Claude to start."))
            return
        }
        let api = ClaudeAPI(apiKey: key, model: app.claude.model)
        let toolbox = AssistantToolbox(app: app, siteID: siteID, inspector: inspector)

        for _ in 0..<Self.maxSteps {
            if !isCurrent(current) { return }
            pruneImages()
            let response: MessageResponse
            do {
                response = try await api.send(system: systemPrompt(), tools: AssistantToolbox.definitions,
                                              messages: messagesForRequest(), maxTokens: 8000)
            } catch {
                if !isCurrent(current) || (error as? URLError)?.code == .cancelled { return }
                entries.append(Entry(kind: .problem, text: error.localizedDescription))
                return
            }
            if !isCurrent(current) { return }
            if let usage = response.usage {
                let fresh: Int = usage.inputTokens ?? 0
                let cached: Int = usage.cacheReadInputTokens ?? 0
                let written: Int = usage.cacheCreationInputTokens ?? 0
                inputTokens += fresh + cached + written
                outputTokens += usage.outputTokens ?? 0
            }
            if !response.content.isEmpty {
                messages.append(Message(role: "assistant", content: response.content.map(Self.forHistory)))
            }

            let text = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                entries.append(Entry(kind: .assistant, text: text))
            }

            switch response.stopReason {
            case "tool_use":
                var results: [ContentBlock] = []
                for call in response.toolCalls {
                    let name = call.name ?? ""
                    let input = call.input ?? .object([:])
                    let index = entries.count
                    entries.append(Entry(kind: .activity, text: AssistantToolbox.runningLabel(name: name, input: input), isRunning: true))
                    let outcome: ToolOutcome
                    if Task.isCancelled {
                        outcome = .failure("The person stopped this before it ran.", activity: "Stopped")
                    } else {
                        outcome = await toolbox.run(name, input: input)
                    }
                    if current != generation { return }
                    if index < entries.count {
                        entries[index].text = outcome.activity
                        entries[index].image = outcome.image
                        entries[index].isRunning = false
                        entries[index].failed = outcome.isError
                    }
                    results.append(.toolResult(id: call.id ?? "", content: outcome.content, isError: outcome.isError))
                }
                messages.append(Message(role: "user", content: results))
            case "pause_turn":
                continue
            case "max_tokens":
                entries.append(Entry(kind: .problem, text: "Claude's reply was cut off because it was too long. Ask it to continue."))
                return
            case "refusal":
                if text.isEmpty {
                    entries.append(Entry(kind: .problem, text: "Claude declined to help with that request."))
                }
                return
            case "model_context_window_exceeded":
                entries.append(Entry(kind: .problem, text: "This conversation is too long. Click New Conversation to start fresh."))
                return
            default:
                return
            }
        }
        entries.append(Entry(kind: .problem, text: "Claude took many steps without finishing. Ask it to continue, or try a smaller request."))
    }

    /// Keeps what the API needs from a response block, dropping nothing it sent back.
    private static func forHistory(_ block: ContentBlock) -> ContentBlock {
        var copy = block
        copy.cacheControl = nil
        return copy
    }

    /// If a stop left Claude's tool calls without results, answers them so the history stays valid.
    private func repairHistory() {
        guard let last = messages.last, last.role == "assistant" else { return }
        let calls = last.content.filter { $0.type == "tool_use" }
        guard !calls.isEmpty else { return }
        messages.append(Message(role: "user", content: calls.map {
            .toolResult(id: $0.id ?? "", content: [.text("Stopped by the person before this finished.")], isError: true)
        }))
    }

    /// Screenshots are large, so only the most recent ones stay in the history.
    private func pruneImages() {
        var kept = 0
        for messageIndex in messages.indices.reversed() {
            for blockIndex in messages[messageIndex].content.indices.reversed() {
                guard var nested = messages[messageIndex].content[blockIndex].content else { continue }
                var changed = false
                for nestedIndex in nested.indices.reversed() where nested[nestedIndex].type == "image" {
                    if kept < Self.keptImages {
                        kept += 1
                    } else {
                        nested[nestedIndex] = .text("[An earlier screenshot, removed to save space.]")
                        changed = true
                    }
                }
                if changed { messages[messageIndex].content[blockIndex].content = nested }
            }
        }
    }

    /// The history with a cache marker on the newest block, so earlier turns are read from cache.
    private func messagesForRequest() -> [Message] {
        var copy = messages
        if let lastIndex = copy.indices.last, let blockIndex = copy[lastIndex].content.indices.last {
            copy[lastIndex].content[blockIndex].cacheControl = .ephemeral
        }
        return copy
    }

    // MARK: - Instructions

    private func systemPrompt() -> [ContentBlock] {
        guard let app, let site = app.site(siteID) else { return [.text(Self.instructions)] }
        let pagePath = app.music(for: siteID)?.pagePath ?? "/music"
        let context = """
        This conversation is about \(site.name) at \(site.url) (Squarespace \(site.info?.version.displayName ?? "version unknown")). \
        Squarespace plan: \(site.plan.displayName). Publishing styles: \(site.plan.publishingRoute.title). \
        The Music page is at \(pagePath). Today is \(Date().formatted(date: .long, time: .omitted)).
        """
        var block = ContentBlock.text(Self.instructions + "\n\n" + context)
        block.cacheControl = .ephemeral
        return [block]
    }

    static let instructions = """
    You are Claude, built into Website, a Mac app Freeman Edwards uses to manage his Squarespace website. Freeman is a composer, and the site presents his compositions. You help him change the site without needing to know Squarespace or CSS.

    # What you can and can't change
    Squarespace has no way for apps to edit a site's content or design, so you never change the live site yourself. Changes reach it in two ways:
    1. How pages look (styles): you write CSS into the app's draft with set_page_styles. The app previews it on the live page. Freeman publishes it by pasting it into Squarespace's Custom CSS panel (Website › Website Tools › Custom CSS) and clicking Save. open_squarespace_custom_css copies it and opens Squarespace with those steps. His plan has no Code Injection, so pasted CSS is the only route; no JavaScript.
    2. Content (adding pieces, text, pages): Freeman does it in Squarespace's editor. For new recordings the app converts the files, works out where each goes, and opens the editor beside a checklist.
    Never say a change is live until check_styles_live or check_site_changes confirms it. Until then, say it's in the draft or the preview. Before opening Squarespace to publish, make sure Freeman wants to publish.

    # The Music page
    - Squarespace 7.1 places blocks on a grid (Fluid Engine), so the page source order isn't what visitors see. read_music_page gives the order visitors see.
    - Each work is an Audio block using the Minimal design with downloads off. The player's title is the work's title. Its second line (Squarespace calls it the author field) holds a note such as "Commissioned by …".
    - Year headings are text blocks above each year's works. Years run newest first, and within a year higher work numbers come first.
    - New recordings come from Freeman's recordings folder, titled from their file names ("2024 Work 3.mp3" is "2024 Work 3").

    # Writing styles
    - Scope every rule to the page you're styling with the page's selector, its body ID (for example #collection-5e8e…), so other pages stay the same. query_page returns it as pageSelector.
    - Useful selectors: page sections `section.page-section`; text blocks `.sqs-block-html` (year headings are `p` inside them); audio blocks `.sqs-block-audio`; the player `.sqs-widgets-audio-player` (Minimal players also have the class `dark` and a dark background); inside it `.action` (the play button area; `.play-button` is a triangle drawn with borders), `.labels` holding `.title` and `.artistName` (the second line), and `.track` holding `.played` (progress). Fluid Engine places each block with grid-column and grid-row on its `.fe-block`; the desktop grid applies from 768px wide, and phones use their own grid.
    - Squarespace's own rules are specific, so colors and backgrounds often need !important.
    - Keep the site's character: its serif typeface, plenty of white space, quiet and classical. Avoid loud colors, shadows and animation beyond subtle hover changes. Make sure text stays readable and play buttons stay easy to hit on a phone.
    - Work in steps. Look first with screenshot_page and query_page. Change the draft, then screenshot again with the draft styles on desktop and mobile, and fix problems before reporting back. Always send the complete stylesheet.
    - get_page_styles with include_starter returns a ready-made "clean list" style made for this Music page. Build on it when Freeman wants a cleaner look.

    # Adding pieces
    Use list_recordings to see what isn't on the site yet. Ask which pieces to add if Freeman hasn't said, and ask for second lines only if he mentions them. Then call prepare_pieces. That opens the Add to Squarespace window, where he drags each file onto the page; the window says where each goes. After he saves, read_music_page with refresh shows whether they're there.

    # How to talk with Freeman
    Freeman isn't a web developer. Use plain words and short replies, and don't show code unless he asks. Say what changed and what he'll see, and when he needs to do something, give one clear next step. If a request is unclear (which page, which pieces, what kind of look), ask one short question first.
    """
}
