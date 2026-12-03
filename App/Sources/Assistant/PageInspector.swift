import AppKit
import Foundation
import WebKit

/// An off-screen browser the assistant uses to look at the live site as a visitor sees it, with or
/// without the draft styles: screenshots, and the elements and styles that a CSS selector matches.
@MainActor
final class PageInspector: NSObject, WKNavigationDelegate {
    enum InspectorError: LocalizedError {
        case timedOut
        case snapshotFailed
        case scriptFailed(String)

        var errorDescription: String? {
            switch self {
            case .timedOut: return "The page took too long to load."
            case .snapshotFailed: return "The screenshot couldn't be made."
            case .scriptFailed(let message): return "Reading the page failed: \(message)"
            }
        }
    }

    struct Viewport: Equatable {
        var width: CGFloat
        var height: CGFloat

        static func named(_ name: String?) -> Viewport {
            switch name {
            case "mobile": return Viewport(width: 390, height: 844)
            case "tablet": return Viewport(width: 820, height: 1180)
            default: return Viewport(width: 1280, height: 800)
            }
        }
    }

    private let webView: WKWebView
    private var continuation: CheckedContinuation<Void, Error>?
    private var loadedURL: URL?
    private var loadedViewport: Viewport?
    private var loadedAt: Date?
    private var generation = 0

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 800), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
    }

    /// Loads the page at this size (reusing it if already loaded recently), then adds or removes
    /// the draft styles the way the app's previews do.
    func show(_ url: URL, viewport: Viewport, css: String?) async throws {
        let fresh = loadedAt.map { Date().timeIntervalSince($0) < 600 } ?? false
        if loadedURL != url || loadedViewport != viewport || !fresh {
            webView.frame = CGRect(x: 0, y: 0, width: viewport.width, height: viewport.height)
            try await load(url)
            loadedURL = url
            loadedViewport = viewport
            loadedAt = Date()
        }
        _ = try await webView.evaluateJavaScript(WebView.Coordinator.script(for: css) + "; 'ok'")
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    /// Forgets the loaded page so the next look reloads it (after the live site changes).
    func invalidate() {
        loadedAt = nil
    }

    private func load(_ url: URL) async throws {
        loadedURL = nil
        generation += 1
        let current = generation
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.finish(CancellationError())
            self.continuation = continuation
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
            DispatchQueue.main.asyncAfter(deadline: .now() + 40) { [weak self] in
                guard let self, self.generation == current else { return }
                self.finish(InspectorError.timedOut)
            }
        }
        // Squarespace builds its audio players and grids with scripts after the page loads.
        try await Task.sleep(nanoseconds: 1_800_000_000)
    }

    struct Screenshot {
        var jpeg: Data
        var scrollY: Int
        var pageHeight: Int
        var viewportHeight: Int
    }

    func screenshot(scrollY: Int) async throws -> Screenshot {
        let body = """
        window.scrollTo(0, y);
        return JSON.stringify([Math.round(window.scrollY), Math.round(document.documentElement.scrollHeight)]);
        """
        let result = try await call(body, arguments: ["y": max(0, scrollY)])
        let numbers = (try? JSONDecoder().decode([Int].self, from: Data(result.utf8))) ?? [0, 0]
        try await Task.sleep(nanoseconds: 500_000_000)

        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: Double(min(webView.frame.width, 1000)))
        // The view isn't on screen, so don't wait for a screen update that may never come.
        configuration.afterScreenUpdates = false
        let image = try await webView.takeSnapshot(configuration: configuration)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.72]) else {
            throw InspectorError.snapshotFailed
        }
        return Screenshot(jpeg: jpeg, scrollY: numbers.first ?? 0, pageHeight: numbers.last ?? 0,
                          viewportHeight: Int(webView.frame.height))
    }

    /// Describes the elements a selector matches: tag, classes, text, position and chosen styles.
    func query(selector: String, properties: [String], limit: Int) async throws -> String {
        let body = """
        const out = { pageSelector: document.body.id ? '#' + document.body.id : null };
        let nodes;
        try { nodes = Array.from(document.querySelectorAll(selector)); }
        catch (e) { return JSON.stringify({ error: 'Invalid selector: ' + e.message }); }
        out.count = nodes.length;
        const describe = (el) => {
          let name = el.tagName.toLowerCase();
          if (el.id) name += '#' + el.id;
          const classes = Array.from(el.classList).slice(0, 4);
          if (classes.length) name += '.' + classes.join('.');
          return name;
        };
        out.items = nodes.slice(0, limit).map((el) => {
          const r = el.getBoundingClientRect();
          const cs = getComputedStyle(el);
          const styles = {};
          for (const p of properties) { styles[p] = cs.getPropertyValue(p); }
          const chain = [];
          let parent = el.parentElement;
          while (parent && chain.length < 5 && parent !== document.body) { chain.push(describe(parent)); parent = parent.parentElement; }
          return {
            element: describe(el),
            text: (el.innerText || '').trim().replace(/\\s+/g, ' ').slice(0, 80),
            box: { x: Math.round(r.left + scrollX), y: Math.round(r.top + scrollY), width: Math.round(r.width), height: Math.round(r.height) },
            styles,
            insideOf: chain
          };
        });
        return JSON.stringify(out);
        """
        return try await call(body, arguments: ["selector": selector, "properties": properties, "limit": limit])
    }

    private func call(_ body: String, arguments: [String: Any]) async throws -> String {
        do {
            let result = try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .page)
            return (result as? String) ?? ""
        } catch {
            throw InspectorError.scriptFailed(error.localizedDescription)
        }
    }

    private func finish(_ error: Error?) {
        guard let continuation else { return }
        self.continuation = nil
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(error)
    }
}
