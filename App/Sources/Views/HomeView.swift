import SiteKit
import SwiftUI

/// The starting screen: ask Claude, or pick a task.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    let siteID: UUID
    @State private var request = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                askBox
                tasks
                howItWorks
            }
            .padding(28)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task {
            guard let music = app.music(for: siteID) else { return }
            if music.catalog == nil { await music.readSite() }
            if music.library.isEmpty, music.folder != nil { await music.scanFolder() }
        }
    }

    private var site: SiteRecord? { app.site(siteID) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(site?.name ?? "Your site")
                .font(.largeTitle.weight(.semibold))
            if let url = site?.homeURL {
                Link(url.host ?? url.absoluteString, destination: url)
                    .font(.callout)
            }
        }
    }

    private var askBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                TextField("What would you like to change? For example: add my 2024 pieces", text: $request)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .onSubmit(askFromBox)
                Button("Ask Claude", action: askFromBox)
                    .buttonStyle(.borderedProminent)
                    .disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(12)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor)))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AssistantModel.suggestions.prefix(4), id: \.self) { suggestion in
                        Button(suggestion) { ask(suggestion) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }
        }
    }

    private var tasks: some View {
        let music = app.music(for: siteID)
        let styles = app.styles(for: siteID)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Or do it yourself")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                TaskCard(title: "Add new pieces", symbol: "music.note.list", detail: musicStatus(music)) {
                    app.selectedSection = .music
                }
                TaskCard(title: "Change how the Music page looks", symbol: "paintbrush", detail: stylesStatus(styles)) {
                    app.selectedSection = .look
                }
                TaskCard(title: "See what changed", symbol: "clock.arrow.circlepath", detail: snapshotStatus) {
                    app.selectedSection = .changes
                }
                TaskCard(title: "Preview the site", symbol: "macwindow", detail: "See it as visitors do, on a computer, tablet or phone.") {
                    app.selectedSection = .preview
                }
            }
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("How changes reach your site")
                .font(.headline)
            Label("Looks: changes wait in a draft you can preview. You publish by pasting them into Squarespace's Custom CSS; the app copies them and shows you where.", systemImage: "paintbrush")
            Label("New pieces: the app prepares the files and opens Squarespace beside a checklist, and you drag each one onto the page.", systemImage: "music.note")
            Label("Nothing goes live without you saving it in Squarespace.", systemImage: "hand.raised")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func musicStatus(_ music: MusicModel?) -> String {
        guard let music else { return "Compare your recordings folder with the Music page." }
        guard music.folder != nil else { return "Choose your recordings folder to see which pieces aren't on the site." }
        if music.isScanning || music.isReadingSite { return "Checking your recordings…" }
        guard music.catalog != nil else { return "Compare your recordings folder with the Music page." }
        let count = music.comparison.notOnSite.count
        return count == 0 ? "Everything in your folder is on the site." : "\(count) recording\(count == 1 ? " isn't" : "s aren't") on the site yet."
    }

    private func stylesStatus(_ styles: StylesModel?) -> String {
        guard let styles, styles.hasContent else { return "Start from a ready-made style, or ask Claude." }
        switch styles.liveStatus {
        case .live: return "Your styles are live."
        case .notLive: return "Your draft isn't published yet."
        default: return "You have a draft. Preview it, then publish when you're happy."
        }
    }

    private var snapshotStatus: String {
        if let latest = app.manifests[siteID]?.first {
            return "Last snapshot \(latest.createdAt.formatted(.relative(presentation: .named)))."
        }
        return "Take a snapshot to keep a record of the site and compare later."
    }

    private func askFromBox() {
        ask(request)
    }

    private func ask(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        app.showsAssistant = true
        if app.claude.hasKey, let assistant = app.assistant(for: siteID) {
            assistant.send(trimmed)
            request = ""
        } else {
            app.assistant(for: siteID)?.draft = trimmed
        }
    }
}

private struct TaskCard: View {
    let title: String
    let symbol: String
    let detail: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
            .background(Color(nsColor: hovering ? .selectedContentBackgroundColor : .controlBackgroundColor).opacity(hovering ? 0.12 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
