import AppKit
import Foundation
import Observation
import SiteKit

/// The Music page's custom styles for one site: edited and previewed in the app, then pasted
/// into Squarespace's Custom CSS panel (the publishing route for plans without Code Injection).
@MainActor
@Observable
final class StylesModel {
    enum LiveStatus: Equatable {
        case unknown
        case checking
        case live
        case notLive
        case failed(String)
    }

    static let defaultCSS = """
    /* Styles for the Music page.
       Write CSS here. The preview on the right shows it on the live page.
       Nothing changes on your site until you paste it into Squarespace. */

    """

    let siteID: UUID
    let siteURL: URL
    let name = "Music page"
    private(set) var css: String
    private(set) var previewPath: String = "/music"
    var showDraft = true
    private(set) var liveStatus: LiveStatus = .unknown
    /// Earlier versions, newest last, for undoing changes made by the assistant or a starter style.
    private(set) var history: [String] = []
    private(set) var lastChecked: Date?
    var copiedAt: Date?

    private let file: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(siteID: UUID, siteURL: URL, folder: URL) {
        self.siteID = siteID
        self.siteURL = siteURL
        let fileURL = folder.appendingPathComponent("music-page.css")
        self.file = fileURL
        css = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? Self.defaultCSS
    }

    var previewURL: URL {
        let path = previewPath.hasPrefix("/") ? String(previewPath.dropFirst()) : previewPath
        return URL(string: path, relativeTo: siteURL)?.absoluteURL ?? siteURL
    }

    var editorURL: URL {
        URL(string: "config", relativeTo: siteURL)?.absoluteURL ?? siteURL
    }

    var hasContent: Bool { CustomCSSBlock.hasContent(css) }

    /// What goes into Squarespace's Custom CSS panel.
    var wrappedForSquarespace: String { CustomCSSBlock.wrap(css, name: name) }

    func setCSS(_ text: String) {
        guard text != css else { return }
        css = text
        liveStatus = .unknown
        saveSoon()
    }

    /// Replaces the whole draft, keeping the current version so it can be undone.
    func replaceCSS(_ text: String) {
        guard text != css else { return }
        history.append(css)
        if history.count > 30 { history.removeFirst(history.count - 30) }
        css = text
        liveStatus = .unknown
        saveNow()
    }

    var canUndo: Bool { !history.isEmpty }

    @discardableResult
    func undo() -> Bool {
        guard let previous = history.popLast() else { return false }
        css = previous
        liveStatus = .unknown
        saveNow()
        return true
    }

    /// A finished style for the Music page that ships with the app: a ruled list of works.
    static let starterCSS: String? = Bundle.main.url(forResource: "MusicPageStarter", withExtension: "css")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    func useStarter() {
        guard let starter = Self.starterCSS else { return }
        replaceCSS(starter)
        showDraft = true
    }

    func setPreviewPath(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        previewPath = trimmed.isEmpty ? "/" : (trimmed.hasPrefix("/") ? trimmed : "/" + trimmed)
    }

    func copyForSquarespace() {
        copy(wrappedForSquarespace)
    }

    /// Merges the styles into Custom CSS the person already has, replacing an earlier version.
    func copyMerged(into existing: String) {
        copy(CustomCSSBlock.merge(css, name: name, into: existing))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedAt = Date()
    }

    /// Looks for this exact version's marker in the live site's CSS.
    func checkLive() async {
        guard liveStatus != .checking else { return }
        liveStatus = .checking
        guard let url = URL(string: "site.css?minify=false", relativeTo: siteURL)?.absoluteURL else {
            liveStatus = .failed("The site's address isn't valid.")
            return
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                liveStatus = .failed("The site's CSS didn't load (HTTP status \(status)).")
                return
            }
            let siteCSS = String(decoding: data, as: UTF8.self)
            liveStatus = CustomCSSBlock.isLive(css: css, siteCSS: siteCSS) ? .live : .notLive
            lastChecked = Date()
        } catch {
            liveStatus = .failed(error.localizedDescription)
        }
    }

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try css.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            liveStatus = .failed("Couldn't save the styles: \(error.localizedDescription)")
        }
    }
}
