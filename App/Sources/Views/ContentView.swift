import SiteKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 300)
        } detail: {
            Group {
                if let id = model.selectedSiteID, model.site(id) != nil {
                    SectionView(siteID: id, section: model.selectedSection)
                        .id(id)
                        .inspector(isPresented: $model.showsAssistant) {
                            AssistantPanel(siteID: id)
                                .id(id)
                                .inspectorColumnWidth(min: 320, ideal: 390, max: 560)
                        }
                } else {
                    ContentUnavailableView {
                        Label("No Site Yet", systemImage: "globe")
                    } description: {
                        Text("Add your Squarespace site to preview it, add pieces and change how it looks.")
                    } actions: {
                        Button("Add Site…") { model.isAddingSite = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.showsAssistant.toggle()
                    } label: {
                        Label("Ask Claude", systemImage: "sparkles")
                    }
                    .keyboardShortcut("k", modifiers: .command)
                    .help("Ask Claude to make a change (⌘K)")
                    .disabled(model.selectedSiteID == nil)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            UpdateBanner()
        }
        .sheet(isPresented: $model.isAddingSite) {
            AddSiteSheet()
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onChange(of: model.pendingWindow) { _, window in
            guard let window else { return }
            openWindow(id: window)
            model.pendingWindow = nil
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(selection: Binding<AppSection?>(
            get: { model.selectedSection },
            set: { if let section = $0 { model.selectedSection = section } }
        )) {
            Section {
                ForEach(AppSection.allCases) { section in
                    Label(section.title, systemImage: section.symbol)
                        .tag(section)
                }
            } header: {
                Text(model.site(model.selectedSiteID)?.name ?? "Website")
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SiteMenu()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
        }
    }
}

/// Switches between sites, adds one or removes one.
private struct SiteMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            ForEach(model.sites) { site in
                Button {
                    model.selectedSiteID = site.id
                } label: {
                    if site.id == model.selectedSiteID {
                        Label(site.name, systemImage: "checkmark")
                    } else {
                        Text(site.name)
                    }
                }
            }
            if !model.sites.isEmpty { Divider() }
            Button("Add Site…") { model.isAddingSite = true }
            if let id = model.selectedSiteID {
                Button("Remove This Site from the List", role: .destructive) {
                    model.removeSite(id)
                }
            }
        } label: {
            Label(model.site(model.selectedSiteID).flatMap { URL(string: $0.url)?.host } ?? "Add a site",
                  systemImage: "globe")
                .font(.callout)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .help("Switch, add or remove sites")
    }
}

struct SectionView: View {
    let siteID: UUID
    let section: AppSection

    var body: some View {
        Group {
            switch section {
            case .home: HomeView(siteID: siteID)
            case .music: MusicView(siteID: siteID)
            case .look: StylesView(siteID: siteID)
            case .preview: SitePreviewView(siteID: siteID)
            case .changes: SnapshotsView(siteID: siteID)
            case .settings: SiteOverviewView(siteID: siteID)
            }
        }
        .navigationTitle(section.title)
    }
}
