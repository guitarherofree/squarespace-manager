import AppKit
import SwiftUI

/// The Ask Claude panel beside every screen.
struct AssistantPanel: View {
    @Environment(AppModel.self) private var app
    let siteID: UUID

    var body: some View {
        VStack(spacing: 0) {
            if !app.claude.hasKey {
                ClaudeKeySetupView()
            } else if let assistant = app.assistant(for: siteID) {
                AssistantChatView(assistant: assistant)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AssistantChatView: View {
    @Environment(AppModel.self) private var app
    let assistant: AssistantModel
    @FocusState private var inputFocused: Bool

    var body: some View {
        @Bindable var assistant = assistant
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Claude", systemImage: "sparkles")
                    .font(.headline)
                Text(app.claude.modelName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    assistant.clear()
                } label: {
                    Label("New Conversation", systemImage: "square.and.pencil")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Start a new conversation. Your draft styles and prepared files stay.")
                .disabled(assistant.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if assistant.isEmpty {
                            AssistantWelcome { assistant.send($0) }
                        }
                        ForEach(assistant.entries) { entry in
                            EntryView(entry: entry)
                                .id(entry.id)
                        }
                        if assistant.isWorking {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Working…")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            .id("working")
                        }
                    }
                    .padding(12)
                }
                .onChange(of: assistant.entries.count) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        if assistant.isWorking {
                            proxy.scrollTo("working", anchor: .bottom)
                        } else if let last = assistant.entries.last {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            Divider()
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask Claude to change something…", text: $assistant.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...6)
                    .focused($inputFocused)
                    .onSubmit { assistant.send(assistant.draft) }
                    .padding(8)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
                if assistant.isWorking {
                    Button {
                        assistant.stop()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.borderless)
                    .help("Stop")
                } else {
                    Button {
                        assistant.send(assistant.draft)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Send (Return)")
                }
            }
            .padding(10)
            if assistant.inputTokens > 0 {
                Text("This conversation: about \(Self.tokens(assistant.inputTokens)) tokens in, \(Self.tokens(assistant.outputTokens)) out")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 6)
            }
        }
        .onAppear { inputFocused = true }
    }

    static func tokens(_ count: Int) -> String {
        count >= 1000 ? "\((Double(count) / 1000).formatted(.number.precision(.fractionLength(0...1))))k" : "\(count)"
    }
}

private struct AssistantWelcome: View {
    let send: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tell Claude what you'd like to change on your site, in your own words.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text("Claude can read your pages, compare your recordings folder with the Music page, prepare new pieces to add, and design how the Music page looks. It can't change the live site on its own: style changes wait in a draft until you paste them into Squarespace, and you add content in Squarespace's editor with the app's checklist.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Try")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(AssistantModel.suggestions, id: \.self) { suggestion in
                Button {
                    send(suggestion)
                } label: {
                    Text(suggestion)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.bottom, 6)
    }
}

private struct EntryView: View {
    let entry: AssistantModel.Entry
    @State private var showsImage = false

    var body: some View {
        switch entry.kind {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(entry.text)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.accentColor.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        case .assistant:
            Text(Self.markdown(entry.text))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .activity:
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if entry.isRunning {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: entry.failed ? "exclamationmark.circle" : "checkmark.circle")
                            .foregroundStyle(entry.failed ? Color.orange : Color.secondary)
                    }
                    Text(entry.text)
                        .foregroundStyle(.secondary)
                    if entry.image != nil {
                        Button(showsImage ? "Hide" : "Show") { showsImage.toggle() }
                            .buttonStyle(.link)
                    }
                }
                .font(.caption)
                if showsImage, let data = entry.image, let image = NSImage(data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
                }
            }
        case .problem:
            Label(entry.text, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// Shown until a Claude API key is saved.
struct ClaudeKeySetupView: View {
    @Environment(AppModel.self) private var app
    @State private var key = ""
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label("Set Up Claude", systemImage: "sparkles")
                    .font(.headline)
                Text("Claude can make changes for you here: add new pieces, restyle the Music page, check what changed. It needs an API key from the Claude Console.")
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Open the Claude Console and sign in.")
                    Text("2. Add a payment method or credits under Billing.")
                    Text("3. Create an API key and paste it below.")
                }
                .font(.callout)
                Link(destination: ClaudeSettings.consoleURL) {
                    Label("Open the Claude Console", systemImage: "arrow.up.right.square")
                }
                SecureField("API key (starts with sk-ant-)", text: $key)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                HStack {
                    Button("Save Key", action: save)
                        .buttonStyle(.borderedProminent)
                        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if failed {
                        Text("That doesn't look like a Claude API key.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                Text("API use is billed by the Console, separately from a Claude subscription, and only when you ask Claude something here. The key is kept in your Mac's Keychain and only sent to Anthropic.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
    }

    private func save() {
        failed = !app.claude.saveKey(key)
        if !failed { key = "" }
    }
}

/// Settings › Claude.
struct ClaudeSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var key = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section("API key") {
                LabeledContent("Status") {
                    Text(app.claude.hasKey ? "Saved in the Keychain" : "Not set")
                        .foregroundStyle(app.claude.hasKey ? Color.primary : Color.orange)
                }
                SecureField(app.claude.hasKey ? "Replace with a new key" : "Paste your API key", text: $key)
                HStack {
                    Button("Save Key") {
                        if app.claude.saveKey(key) {
                            key = ""
                            message = "Saved."
                        } else {
                            message = "That doesn't look like a Claude API key."
                        }
                    }
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if app.claude.hasKey {
                        Button("Remove Key", role: .destructive) {
                            app.claude.removeKey()
                            message = "Removed."
                        }
                    }
                    Spacer()
                    Link("Claude Console", destination: ClaudeSettings.consoleURL)
                }
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Model") {
                Picker("Claude model", selection: Binding(get: { app.claude.model }, set: { app.claude.setModel($0) })) {
                    ForEach(ClaudeSettings.models) { choice in
                        Text(choice.name).tag(choice.id)
                    }
                }
                Text(ClaudeSettings.models.first { $0.id == app.claude.model }?.detail ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Text("Requests go straight from this Mac to Anthropic's API and are billed to your Console account. Claude only sees what it looks up while helping: your site's public pages, the draft styles, and your recordings' titles and file names. It never gets your Squarespace sign-in.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }
}
