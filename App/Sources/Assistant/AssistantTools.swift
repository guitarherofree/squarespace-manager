import AppKit
import ClaudeClient
import Foundation
import SiteKit

/// What a tool returns to Claude, plus a line for the chat's activity list.
struct ToolOutcome {
    var content: [ContentBlock]
    var isError = false
    var activity: String
    var image: Data?

    static func text(_ text: String, activity: String) -> ToolOutcome {
        ToolOutcome(content: [.text(text)], activity: activity)
    }

    static func failure(_ message: String, activity: String) -> ToolOutcome {
        ToolOutcome(content: [.text(message)], isError: true, activity: activity)
    }
}

/// The things Claude can do in the app. None of them change the live site: styles go into the
/// draft, uploads are prepared for the person to add, and publishing stays a paste in Squarespace.
@MainActor
struct AssistantToolbox {
    let app: AppModel
    let siteID: UUID
    let inspector: PageInspector

    // MARK: - Definitions

    static let definitions: [Tool] = {
        let device = JSONValue.property("string", "Screen size to use. Default desktop.", enumValues: ["desktop", "tablet", "mobile"])
        let path = JSONValue.property("string", "Path of a page on this site, such as /music or /. Default: the Music page.")
        let withDraft = JSONValue.property("boolean", "Apply the draft styles, as they'd look once published. Default true.")
        var tools = [
            Tool(name: "get_site_overview",
                 description: "Facts about the site and the app: address, Squarespace plan and how styles get published, the Music page's path, the recordings folder, how many pieces are on the site and how many aren't yet, the draft styles, and the latest snapshot. Call this first when you need context.",
                 inputSchema: .schema(properties: [:])),
            Tool(name: "read_music_page",
                 description: "Lists the works on the live Music page in the order visitors see them, under their year headings, with each player's title, second line and length. Uses the copy read earlier in this session unless refresh is true.",
                 inputSchema: .schema(properties: ["refresh": .property("boolean", "Read the live page again, for example after the person saved changes in Squarespace.")])),
            Tool(name: "list_recordings",
                 description: "Compares the person's recordings folder with the Music page. not_on_site lists recordings that aren't on the page yet (title from the file name, year, length, file, and any second line saved for it); on_site lists works that are on both; missing_from_folder lists works on the page with no recording in the folder.",
                 inputSchema: .schema(properties: [
                    "filter": .property("string", "Which list. Default not_on_site.", enumValues: ["not_on_site", "on_site", "missing_from_folder", "all"])
                 ])),
            Tool(name: "set_second_line",
                 description: "Saves the second line for a recording that isn't on the site yet: the text under the title in its player, such as \"Commissioned by …\" or the instrumentation. Empty text removes it. It's used when the person adds the piece.",
                 inputSchema: .schema(properties: [
                    "title": .property("string", "The recording's title exactly as list_recordings shows it."),
                    "text": .property("string", "The second line.")
                 ], required: ["title", "text"])),
            Tool(name: "prepare_pieces",
                 description: "Gets recordings ready to add to the Music page: converts them if needed (MP3 or M4A, 160 MB at most), works out where each goes, and opens the Add to Squarespace window, where the person signs in and drags each file onto the page. Use titles from list_recordings (not_on_site). This doesn't add anything to the live site; the person does the adding.",
                 inputSchema: .schema(properties: [
                    "titles": .stringArray("Titles of the recordings to add.")
                 ], required: ["titles"])),
            Tool(name: "get_page_styles",
                 description: "Returns the draft CSS for the Music page and whether this exact version is live. With include_starter, also returns the app's ready-made \"clean list\" style for the Music page, which you can build on.",
                 inputSchema: .schema(properties: ["include_starter": .property("boolean", "Also return the ready-made style.")])),
            Tool(name: "set_page_styles",
                 description: "Replaces the whole draft CSS. The app's preview updates right away, and the person can undo it. This never changes the live site: the person publishes by pasting into Squarespace's Custom CSS. Always send the complete stylesheet, not only the change.",
                 inputSchema: .schema(properties: [
                    "css": .property("string", "The complete stylesheet."),
                    "summary": .property("string", "A few words on what changed, shown to the person.")
                 ], required: ["css"])),
            Tool(name: "undo_page_styles",
                 description: "Puts the draft styles back to the version before the last replacement.",
                 inputSchema: .schema(properties: [:])),
            Tool(name: "screenshot_page",
                 description: "Takes a screenshot of a page on the live site as a logged-out visitor sees it, optionally with the draft styles. Returns one screen of the page and the page's full height; use scroll_y to look further down. Look before changing styles, and check desktop and mobile after.",
                 inputSchema: .schema(properties: [
                    "path": path,
                    "device": device,
                    "with_draft_styles": withDraft,
                    "scroll_y": .property("integer", "How far down the page to start, in pixels. Default 0.")
                 ])),
            Tool(name: "query_page",
                 description: "Finds elements on a page of the live site with a CSS selector. For each match (up to limit) it returns the tag and classes, text, position and size, the computed values of the CSS properties you list, and the elements it sits inside. It also returns pageSelector, the body ID that scopes styles to that page.",
                 inputSchema: .schema(properties: [
                    "selector": .property("string", "A CSS selector, such as .sqs-widgets-audio-player .title"),
                    "properties": .stringArray("CSS properties to read, such as font-size or color. Default: a set of common ones."),
                    "limit": .property("integer", "How many matches to describe. Default 6, at most 40."),
                    "path": path,
                    "device": device,
                    "with_draft_styles": withDraft
                 ], required: ["selector"])),
            Tool(name: "check_styles_live",
                 description: "Checks the live site's CSS to see whether this exact version of the draft styles has been published.",
                 inputSchema: .schema(properties: [:])),
            Tool(name: "open_squarespace_custom_css",
                 description: "Copies the draft styles to the clipboard (with a version marker) and opens Squarespace's editor in a window with steps for pasting them into Custom CSS. Use only when the person has said they want to publish.",
                 inputSchema: .schema(properties: [:])),
            Tool(name: "check_site_changes",
                 description: "Takes a snapshot of the live site (each page's public data and the site's CSS) and compares it with the previous snapshot. Takes a minute or two. Use it to confirm what changed after the person saves in Squarespace.",
                 inputSchema: .schema(properties: [:])),
            Tool(name: "show_screen",
                 description: "Switches the app's main window to a screen: home; music (recordings and adding pieces); look (the Music page's styles with a live preview); preview (the whole site at different sizes); changes (snapshots); settings (site settings).",
                 inputSchema: .schema(properties: [
                    "screen": .property("string", "The screen.", enumValues: AppSection.allCases.map(\.rawValue))
                 ], required: ["screen"]))
        ]
        tools[tools.count - 1].cacheControl = .ephemeral
        return tools
    }()

    static let defaultProperties = [
        "display", "font-family", "font-size", "font-weight", "font-style", "line-height", "letter-spacing",
        "color", "background-color", "border-bottom", "margin", "padding", "grid-column", "grid-row"
    ]

    /// Shown in the chat while a tool runs.
    static func runningLabel(name: String, input: JSONValue) -> String {
        switch name {
        case "get_site_overview": return "Looking at the site"
        case "read_music_page": return "Reading the Music page"
        case "list_recordings": return "Checking your recordings"
        case "set_second_line": return "Saving a second line"
        case "prepare_pieces": return "Preparing files to add"
        case "get_page_styles": return "Reading the draft styles"
        case "set_page_styles": return "Updating the draft styles"
        case "undo_page_styles": return "Undoing the last style change"
        case "screenshot_page":
            return "Looking at \(input["path"]?.stringValue ?? "the Music page") (\(input["device"]?.stringValue ?? "desktop"))"
        case "query_page": return "Inspecting \(input["selector"]?.stringValue ?? "the page")"
        case "check_styles_live": return "Checking whether the styles are live"
        case "open_squarespace_custom_css": return "Opening Squarespace"
        case "check_site_changes": return "Taking a snapshot of the site (a minute or two)"
        case "show_screen": return "Opening a screen"
        default: return name
        }
    }

    // MARK: - Running

    func run(_ name: String, input: JSONValue) async -> ToolOutcome {
        do {
            switch name {
            case "get_site_overview": return overview()
            case "read_music_page": return try await readMusicPage(refresh: input["refresh"]?.boolValue ?? false)
            case "list_recordings": return try await listRecordings(filter: input["filter"]?.stringValue ?? "not_on_site")
            case "set_second_line": return try await setSecondLine(title: input["title"]?.stringValue ?? "", text: input["text"]?.stringValue ?? "")
            case "prepare_pieces": return try await preparePieces(titles: input["titles"]?.arrayValue?.compactMap(\.stringValue) ?? [])
            case "get_page_styles": return try pageStyles(includeStarter: input["include_starter"]?.boolValue ?? false)
            case "set_page_styles": return try setPageStyles(css: input["css"]?.stringValue, summary: input["summary"]?.stringValue)
            case "undo_page_styles": return try undoPageStyles()
            case "screenshot_page": return try await screenshot(input)
            case "query_page": return try await query(input)
            case "check_styles_live": return try await checkLive()
            case "open_squarespace_custom_css": return try openCustomCSS()
            case "check_site_changes": return await checkSiteChanges()
            case "show_screen": return showScreen(input["screen"]?.stringValue ?? "")
            default: return .failure("There's no tool named \(name).", activity: "Unknown tool \(name)")
            }
        } catch {
            return .failure(error.localizedDescription, activity: "\(Self.runningLabel(name: name, input: input)) — failed")
        }
    }

    struct ToolError: LocalizedError {
        var errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private func musicModel() throws -> MusicModel {
        guard let music = app.music(for: siteID) else { throw ToolError("This site has no address saved.") }
        return music
    }

    private func stylesModel() throws -> StylesModel {
        guard let styles = app.styles(for: siteID) else { throw ToolError("This site has no address saved.") }
        return styles
    }

    private func liveStatusText(_ status: StylesModel.LiveStatus) -> String {
        switch status {
        case .unknown: return "not checked yet"
        case .checking: return "being checked"
        case .live: return "this exact version is live"
        case .notLive: return "not live (the live site doesn't have this version)"
        case .failed(let message): return "couldn't check: \(message)"
        }
    }

    // MARK: Site

    private func overview() -> ToolOutcome {
        guard let site = app.site(siteID) else { return .failure("The site isn't in the app anymore.", activity: "Looked at the site") }
        var lines = [
            "Site: \(site.name), \(site.url)",
            "Squarespace version: \(site.info?.version.displayName ?? "Unknown")",
            "Plan: \(site.plan.displayName). Publishing styles: \(site.plan.publishingRoute.title). \(site.plan.publishingRoute.summary)"
        ]
        if let music = app.music(for: siteID) {
            lines.append("Music page: \(music.pagePath)")
            if let folder = music.folder {
                lines.append("Recordings folder: \"\(folder.lastPathComponent)\" with \(music.library.count) recordings found")
            } else {
                lines.append("Recordings folder: not chosen yet. The person chooses it on the Music screen.")
            }
            if let catalog = music.catalog {
                lines.append("Works on the Music page: \(catalog.entries.count)")
                if music.folder != nil {
                    let comparison = music.comparison
                    lines.append("Recordings not on the site yet: \(comparison.notOnSite.count). Works on the page without a recording in the folder: \(comparison.siteOnly.count).")
                }
            } else {
                lines.append("The Music page hasn't been read yet in this session (read_music_page reads it).")
            }
            if let batch = music.preparedBatch {
                let added = batch.items.filter(\.isOnSite).count
                lines.append("Prepared to add: \(batch.items.count) pieces, \(added) of them now on the site.")
            }
        }
        if let styles = app.styles(for: siteID) {
            lines.append(styles.hasContent
                         ? "Draft styles: \(styles.css.count) characters; \(liveStatusText(styles.liveStatus))."
                         : "Draft styles: empty.")
        }
        if let latest = app.manifests[siteID]?.first {
            lines.append("Latest snapshot: \(latest.createdAt.formatted(date: .abbreviated, time: .shortened)), \(latest.pages.count) pages.")
        } else {
            lines.append("No snapshots yet.")
        }
        return .text(lines.joined(separator: "\n"), activity: "Looked at the site")
    }

    // MARK: Music

    private func readMusicPage(refresh: Bool) async throws -> ToolOutcome {
        let music = try musicModel()
        if music.catalog == nil || refresh {
            music.errorMessage = nil
            await music.readSite()
        }
        guard let catalog = music.catalog else {
            throw ToolError(music.errorMessage ?? "The Music page couldn't be read.")
        }
        var text = "Music page \(music.pagePath): \(catalog.entries.count) works, in the order visitors see them.\n"
        if let note = music.catalogNote { text += note + "\n" }
        var lastYear: Int?
        var first = true
        for entry in catalog.entries {
            if first || entry.year != lastYear {
                text += "\n" + (entry.year.map(String.init) ?? "(no year heading)") + "\n"
                lastYear = entry.year
                first = false
            }
            var line = "- \(entry.title)"
            if let subtitle = entry.subtitle, !subtitle.isEmpty { line += " — second line: \(subtitle)" }
            if let seconds = entry.durationSeconds { line += " (\(DurationText.format(seconds)))" }
            text += line + "\n"
        }
        return .text(text, activity: "Read the Music page: \(catalog.entries.count) works")
    }

    private func loadedMusic() async throws -> MusicModel {
        let music = try musicModel()
        guard music.folder != nil else {
            throw ToolError("No recordings folder is chosen yet. Ask the person to choose it on the Music screen (show_screen music).")
        }
        if music.library.isEmpty { await music.scanFolder() }
        if music.catalog == nil { await music.readSite() }
        return music
    }

    private func listRecordings(filter: String) async throws -> ToolOutcome {
        let music = try await loadedMusic()
        let comparison = music.comparison
        var sections: [String] = []

        if filter == "not_on_site" || filter == "all" {
            var text = "Not on the site yet (\(comparison.notOnSite.count)):\n"
            for piece in comparison.notOnSite.prefix(300) {
                var line = "- \(piece.title)"
                line += piece.year.map { " (\($0))" } ?? " (year unknown)"
                if let seconds = music.durations[piece.id] { line += ", \(DurationText.format(seconds))" }
                line += ", file \(piece.url.lastPathComponent)"
                let subtitle = music.subtitle(for: piece)
                if !subtitle.isEmpty { line += ", second line: \(subtitle)" }
                text += line + "\n"
            }
            sections.append(text)
        }
        if filter == "on_site" || filter == "all" {
            var text = "On the site and in the folder (\(comparison.onSite.count)):\n"
            for match in comparison.onSite.prefix(300) {
                text += "- \(match.entry.title)" + (match.local.map { ", file \($0.url.lastPathComponent)" } ?? "") + "\n"
            }
            sections.append(text)
        }
        if filter == "missing_from_folder" || filter == "all" {
            var text = "On the site but not in the folder (\(comparison.siteOnly.count)):\n"
            for entry in comparison.siteOnly.prefix(300) {
                text += "- \(entry.title)" + (entry.year.map { " (\($0))" } ?? "") + "\n"
            }
            sections.append(text)
        }
        if sections.isEmpty { throw ToolError("Unknown filter \(filter).") }
        return .text(sections.joined(separator: "\n"),
                     activity: "Checked your recordings: \(comparison.notOnSite.count) not on the site yet")
    }

    private func setSecondLine(title: String, text: String) async throws -> ToolOutcome {
        let music = try await loadedMusic()
        let wanted = PieceTitle.normalize(title)
        guard let piece = music.library.first(where: { $0.normalizedTitle == wanted }) else {
            throw ToolError("No recording titled \"\(title)\" is in the folder. Use a title from list_recordings.")
        }
        music.setSubtitle(text, for: piece)
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return .text(trimmed.isEmpty ? "Removed the second line for \(piece.title)." : "Saved the second line for \(piece.title).",
                     activity: trimmed.isEmpty ? "Removed the second line for \(piece.title)" : "Second line for \(piece.title): \(trimmed)")
    }

    private func preparePieces(titles: [String]) async throws -> ToolOutcome {
        let music = try await loadedMusic()
        let candidates = music.comparison.notOnSite
        var ids: Set<String> = []
        var unknown: [String] = []
        for title in titles {
            let wanted = PieceTitle.normalize(title)
            if let piece = candidates.first(where: { $0.normalizedTitle == wanted }) {
                ids.insert(piece.id)
            } else {
                unknown.append(title)
            }
        }
        guard !ids.isEmpty else {
            throw ToolError("None of those titles are recordings that aren't on the site yet. Use titles from list_recordings (not_on_site).")
        }
        music.selection = ids
        music.errorMessage = nil
        guard await music.prepareSelected(), let batch = music.preparedBatch else {
            throw ToolError(music.errorMessage ?? "The files couldn't be prepared.")
        }
        app.editorSiteID = siteID
        app.pendingWindow = "editor"

        var text = "Prepared \(batch.items.count) files and opened the Add to Squarespace window. The person signs in there, clicks Edit on the Music page, and drags each file onto the page. Where each goes:\n"
        for item in batch.items {
            text += "- \(item.title): \(item.placement)" + (item.subtitle.map { " (second line: \($0))" } ?? "") + "\n"
        }
        if !unknown.isEmpty {
            text += "\nNot prepared, because they aren't recordings missing from the site: \(unknown.joined(separator: ", "))."
        }
        text += "\nNothing is on the live site until the person saves in Squarespace. Afterwards, read_music_page with refresh confirms it."
        return .text(text, activity: "Prepared \(batch.items.count) piece\(batch.items.count == 1 ? "" : "s") and opened Add to Squarespace")
    }

    // MARK: Styles

    private func pageStyles(includeStarter: Bool) throws -> ToolOutcome {
        let styles = try stylesModel()
        var text = styles.hasContent
            ? "Draft styles (\(liveStatusText(styles.liveStatus))):\n\n\(styles.css)"
            : "The draft styles are empty."
        if includeStarter {
            if let starter = StylesModel.starterCSS {
                text += "\n\nThe app's ready-made \"clean list\" style for the Music page:\n\n\(starter)"
            } else {
                text += "\n\nThe ready-made style isn't available in this build."
            }
        } else if StylesModel.starterCSS != nil {
            text += "\n\n(A ready-made \"clean list\" style is available: call again with include_starter.)"
        }
        return .text(text, activity: "Read the draft styles")
    }

    private func setPageStyles(css: String?, summary: String?) throws -> ToolOutcome {
        let styles = try stylesModel()
        guard let css, !css.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError("The css was empty. Send the complete stylesheet.")
        }
        styles.replaceCSS(css)
        styles.showDraft = true
        if app.selectedSection != .look { app.selectedSection = .look }
        let note = summary.map { "Updated the draft styles: \($0)" } ?? "Updated the draft styles"
        return .text("Saved to the draft and shown in the app's preview (Page Look). The live site hasn't changed. The person can undo this.",
                     activity: note)
    }

    private func undoPageStyles() throws -> ToolOutcome {
        let styles = try stylesModel()
        guard styles.undo() else { throw ToolError("There's no earlier version to go back to.") }
        return .text("Restored the previous draft.", activity: "Undid the last style change")
    }

    private func pageURL(_ path: String?) throws -> URL {
        guard let home = app.site(siteID)?.homeURL else { throw ToolError("This site has no address saved.") }
        var raw = path?.trimmingCharacters(in: .whitespaces) ?? ""
        if raw.isEmpty { raw = try musicModel().pagePath }
        let url: URL?
        if raw.lowercased().hasPrefix("http") {
            url = URL(string: raw)
        } else {
            let relative = raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
            url = URL(string: relative, relativeTo: home)?.absoluteURL
        }
        guard let url, SiteAddress.sameSite(url, home) else { throw ToolError("Only pages on \(home.host ?? "this site") can be inspected.") }
        return url
    }

    private func prepareInspector(_ input: JSONValue) async throws -> (URL, String, Bool) {
        let url = try pageURL(input["path"]?.stringValue)
        let device = input["device"]?.stringValue ?? "desktop"
        let styles = try stylesModel()
        let withDraft = (input["with_draft_styles"]?.boolValue ?? true) && styles.hasContent
        try await inspector.show(url, viewport: .named(device), css: withDraft ? styles.css : nil)
        return (url, device, withDraft)
    }

    private func screenshot(_ input: JSONValue) async throws -> ToolOutcome {
        let (url, device, withDraft) = try await prepareInspector(input)
        let shot = try await inspector.screenshot(scrollY: input["scroll_y"]?.intValue ?? 0)
        let path = url.path.isEmpty ? "/" : url.path
        let description = "Screenshot of \(path) on \(device), \(withDraft ? "with" : "without") the draft styles. It shows \(shot.scrollY)–\(shot.scrollY + shot.viewportHeight) px of a page \(shot.pageHeight) px tall."
        return ToolOutcome(content: [.text(description), .image(jpeg: shot.jpeg)],
                           activity: "Looked at \(path) on \(device)\(withDraft ? " with the draft styles" : "")",
                           image: shot.jpeg)
    }

    private func query(_ input: JSONValue) async throws -> ToolOutcome {
        guard let selector = input["selector"]?.stringValue, !selector.isEmpty else { throw ToolError("Give a selector.") }
        let properties = input["properties"]?.arrayValue?.compactMap(\.stringValue) ?? Self.defaultProperties
        let limit = min(max(input["limit"]?.intValue ?? 6, 1), 40)
        _ = try await prepareInspector(input)
        var result = try await inspector.query(selector: selector, properties: properties, limit: limit)
        if result.count > 14_000 { result = String(result.prefix(14_000)) + "… (cut off; ask for fewer matches or properties)" }
        return .text(result, activity: "Inspected \(selector)")
    }

    private func checkLive() async throws -> ToolOutcome {
        let styles = try stylesModel()
        guard styles.hasContent else { throw ToolError("The draft styles are empty, so there's nothing to check.") }
        await styles.checkLive()
        inspector.invalidate()
        return .text("Live check: \(liveStatusText(styles.liveStatus)).", activity: "Checked the live site: \(liveStatusText(styles.liveStatus))")
    }

    private func openCustomCSS() throws -> ToolOutcome {
        let styles = try stylesModel()
        guard styles.hasContent else { throw ToolError("The draft styles are empty, so there's nothing to publish.") }
        styles.copyForSquarespace()
        app.cssSiteID = siteID
        app.pendingWindow = "squarespace"
        return .text("Copied the styles and opened the Squarespace window. The person signs in, goes to Website › Website Tools › Custom CSS, pastes, and clicks Save. Then check_styles_live confirms it.",
                     activity: "Copied the styles and opened Squarespace")
    }

    private func checkSiteChanges() async -> ToolOutcome {
        guard let manifest = await app.snapshotAndWait(for: siteID) else {
            return .failure("The snapshot didn't finish.", activity: "Snapshot didn't finish")
        }
        inspector.invalidate()
        guard let diff = app.diff(for: manifest.id, site: siteID) else {
            return .text("Saved a snapshot of \(manifest.pages.count) pages.", activity: "Took a snapshot")
        }
        if diff.isBaseline {
            return .text("This is the first snapshot (\(manifest.pages.count) pages), so there's nothing to compare yet.",
                         activity: "Took the first snapshot")
        }
        var text = "Compared with the previous snapshot:\n"
        let changed = diff.changedEntries
        if changed.isEmpty && !diff.cssChanged { text += "Nothing changed.\n" }
        for entry in changed.prefix(60) {
            text += "- \(entry.title ?? entry.url) (\(entry.url)): \(entry.kind.label)\n"
        }
        if diff.cssChanged { text += "- The site's CSS changed (this includes Custom CSS).\n" }
        return .text(text, activity: "Took a snapshot: \(changed.count) page\(changed.count == 1 ? "" : "s") changed")
    }

    private func showScreen(_ name: String) -> ToolOutcome {
        guard let section = AppSection(rawValue: name) else {
            return .failure("Unknown screen \(name).", activity: "Unknown screen")
        }
        app.selectedSection = section
        return .text("Showing \(section.title).", activity: "Opened \(section.title)")
    }
}
