import SwiftUI
import WebKit

enum PreviewDevice: String, CaseIterable, Identifiable {
    case desktop, tablet, mobile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .desktop: return "Desktop"
        case .tablet: return "Tablet"
        case .mobile: return "Mobile"
        }
    }

    var symbol: String {
        switch self {
        case .desktop: return "desktopcomputer"
        case .tablet: return "ipad"
        case .mobile: return "iphone"
        }
    }

    /// Viewport width in points; nil fills the window.
    var width: CGFloat? {
        switch self {
        case .desktop: return nil
        case .tablet: return 820
        case .mobile: return 390
        }
    }
}

struct SitePreviewView: View {
    @Environment(AppModel.self) private var model
    let siteID: UUID
    @State private var device: PreviewDevice = .desktop
    @State private var reloadToken = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Device", selection: $device) {
                    ForEach(PreviewDevice.allCases) { device in
                        Label(device.title, systemImage: device.symbol).tag(device)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 300)

                Button {
                    reloadToken += 1
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .help("Reload the live site")

                Spacer()

                Text("Live site, read-only. Width preview only; touch behavior isn't simulated.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let url = model.site(siteID)?.homeURL {
                    Link(destination: url) {
                        Label("Open in Browser", systemImage: "safari")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if let url = model.site(siteID)?.homeURL {
                GeometryReader { geometry in
                    let width = min(device.width ?? geometry.size.width, geometry.size.width)
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        WebView(url: url, reloadToken: reloadToken)
                            .frame(width: width)
                            .overlay(alignment: .leading) {
                                if device.width != nil { Divider() }
                            }
                            .overlay(alignment: .trailing) {
                                if device.width != nil { Divider() }
                            }
                        Spacer(minLength: 0)
                    }
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            }
        }
    }
}

/// A WKWebView that shows the site as a logged-out visitor sees it, optionally with draft CSS
/// added on top (kept across reloads and links), the way Custom CSS would apply it.
struct WebView: NSViewRepresentable {
    let url: URL
    let reloadToken: Int
    var css: String? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        context.coordinator.apply(css: css, to: view)
        context.coordinator.load(url, token: reloadToken, in: view)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.load(url, token: reloadToken, in: view)
        context.coordinator.apply(css: css, to: view)
    }

    final class Coordinator {
        private var loadedURL: URL?
        private var loadedToken: Int?
        private var appliedCSS: String?
        private var hasApplied = false

        func apply(css: String?, to view: WKWebView) {
            if hasApplied && appliedCSS == css { return }
            hasApplied = true
            appliedCSS = css
            let source = Self.script(for: css)
            let controller = view.configuration.userContentController
            controller.removeAllUserScripts()
            if css != nil {
                controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            }
            view.evaluateJavaScript(source, completionHandler: nil)
        }

        /// Adds, updates or removes a <style id="website-app-draft"> at the end of the page's head.
        static func script(for css: String?) -> String {
            let encoded = (try? JSONEncoder().encode([css ?? ""])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
            return """
            (function (css) {
              var style = document.getElementById('website-app-draft');
              if (!css) { if (style) { style.remove(); } return; }
              if (!style) {
                style = document.createElement('style');
                style.id = 'website-app-draft';
                (document.head || document.documentElement).appendChild(style);
              }
              style.textContent = css;
            })(\(encoded)[0]);
            """
        }

        func load(_ url: URL, token: Int, in view: WKWebView) {
            if loadedURL == url && loadedToken == token { return }
            if loadedURL == url {
                view.reload()
            } else {
                view.load(URLRequest(url: url))
            }
            loadedURL = url
            loadedToken = token
        }
    }
}
