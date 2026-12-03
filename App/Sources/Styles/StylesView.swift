import AppKit
import SiteKit
import SwiftUI

struct StylesView: View {
    @Environment(AppModel.self) private var app
    let siteID: UUID

    var body: some View {
        if let styles = app.styles(for: siteID) {
            StylesContentView(styles: styles, siteID: siteID)
        } else {
            ContentUnavailableView("Styles Unavailable", systemImage: "paintbrush",
                                   description: Text("This site has no address saved."))
        }
    }
}

struct StylesContentView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    let styles: StylesModel
    let siteID: UUID
    @State private var device: PreviewDevice = .desktop
    @State private var reloadToken = 0
    @State private var pathText = ""
    @State private var existingCSS = ""
    @State private var showsMerge = false

    var body: some View {
        @Bindable var styles = styles
        HSplitView {
            VStack(alignment: .leading, spacing: 10) {
                Text("How the Music page looks")
                    .font(.headline)
                Text("Ask Claude for a change, start from the ready-made style, or edit the CSS yourself. The preview updates right away. Your site doesn't change until you paste the styles into Squarespace's Custom CSS.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button {
                        app.showsAssistant = true
                    } label: {
                        Label("Ask Claude", systemImage: "sparkles")
                    }
                    if StylesModel.starterCSS != nil {
                        Button("Use the Clean List Style") { styles.useStarter() }
                            .help("A ruled list of works with round play buttons, made for your Music page. You can undo it.")
                    }
                    Spacer()
                    if styles.canUndo {
                        Button("Undo") { styles.undo() }
                            .help("Go back to the version before the last replacement")
                    }
                }

                TextEditor(text: Binding(get: { styles.css }, set: { styles.setCSS($0) }))
                    .font(.system(.callout, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))

                DisclosureGroup("Already have Custom CSS in Squarespace?", isExpanded: $showsMerge) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Paste everything from Squarespace's Custom CSS panel here. The app adds these styles, replacing an earlier version, and copies the whole result for you to paste back.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        TextEditor(text: $existingCSS)
                            .font(.system(.caption, design: .monospaced))
                            .frame(height: 90)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(nsColor: .separatorColor)))
                        Button("Copy Merged CSS") { styles.copyMerged(into: existingCSS) }
                            .disabled(!styles.hasContent)
                    }
                    .padding(.top, 4)
                }
                .font(.callout)

                HStack {
                    Button("Copy for Squarespace") { styles.copyForSquarespace() }
                        .disabled(!styles.hasContent)
                    Button("Open Squarespace…") {
                        app.cssSiteID = siteID
                        openWindow(id: "squarespace")
                    }
                    Spacer()
                }
                if let copied = styles.copiedAt {
                    Text("Copied at \(copied.formatted(date: .omitted, time: .shortened)). In Squarespace: Website › Website Tools › Custom CSS, then paste and save.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LiveStatusRow(styles: styles)
            }
            .padding(12)
            .frame(minWidth: 320, idealWidth: 390, maxWidth: 560)

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Picker("Version", selection: $styles.showDraft) {
                        Text("Before").tag(false)
                        Text("After").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 140)
                    .help("Compare the live page with and without these styles")

                    Picker("Device", selection: $device) {
                        ForEach(PreviewDevice.allCases) { device in
                            Image(systemName: device.symbol).tag(device)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 120)

                    TextField("Page", text: $pathText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                        .onSubmit { styles.setPreviewPath(pathText); pathText = styles.previewPath }

                    Button {
                        reloadToken += 1
                    } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    .labelStyle(.iconOnly)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                Divider()
                GeometryReader { geometry in
                    let width = min(device.width ?? geometry.size.width, geometry.size.width)
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        WebView(url: styles.previewURL, reloadToken: reloadToken,
                                css: styles.showDraft ? styles.css : nil)
                            .frame(width: width)
                        Spacer(minLength: 0)
                    }
                    .background(Color(nsColor: .windowBackgroundColor))
                }
            }
            .frame(minWidth: 480)
        }
        .onAppear { pathText = styles.previewPath }
        .onDisappear { styles.saveNow() }
    }
}

private struct LiveStatusRow: View {
    let styles: StylesModel

    var body: some View {
        HStack(spacing: 8) {
            switch styles.liveStatus {
            case .unknown:
                Label("Not checked yet", systemImage: "circle.dashed")
                    .foregroundStyle(.secondary)
            case .checking:
                ProgressView().controlSize(.small)
                Text("Checking the live site…").foregroundStyle(.secondary)
            case .live:
                Label("This version is live on the site", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            case .notLive:
                Label("Not live yet", systemImage: "clock")
                    .foregroundStyle(.orange)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            Spacer()
            Button("Check If Live") { Task { await styles.checkLive() } }
                .disabled(styles.liveStatus == .checking || !styles.hasContent)
        }
        .font(.callout)
    }
}

/// Squarespace's editor with the steps for pasting the styles into Custom CSS.
struct SquarespaceCSSWindowView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let id = app.cssSiteID, let styles = app.styles(for: id) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Paste the Music page styles into Squarespace")
                        .font(.headline)
                    Text(.init("1. Sign in below and go to **Website › Website Tools › Custom CSS**.\n2. If there's already a block between the **Website app: Music page** begin and end lines, select it and paste over it. Otherwise paste at the end.\n3. Click **Save**, then **Check If Live**."))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Copy Styles Again") { styles.copyForSquarespace() }
                        LiveStatusRow(styles: styles)
                    }
                }
                .padding(12)
                Divider()
                SquarespaceEditorView(url: styles.editorURL)
            }
            .frame(minWidth: 900, minHeight: 640)
        } else {
            ContentUnavailableView("Nothing to Paste Yet", systemImage: "paintbrush",
                                   description: Text("Open the Styles tab and click Open Squarespace."))
                .frame(minWidth: 500, minHeight: 300)
        }
    }
}
