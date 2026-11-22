import SwiftUI

struct WorkspaceView: View {
    @AppStorage("resOSOrigin") private var origin = ""
    @State private var token = ""
    @State private var host: ResOSBridge?
    @State private var connectionError: String?
    @State private var sample = SampleNotebook()

    var body: some View {
        NavigationStack {
            if let host {
                ProjectsView(host: host) {
                    self.host = nil
                }
            } else {
                Form {
                    Section("Connect to Linux") {
                        TextField("HTTPS origin", text: $origin)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("ResOS device token", text: $token)
                            .textInputAutocapitalization(.never)
                        Button("Connect", action: connect)
                            .disabled(origin.isEmpty || token.isEmpty)
                        if let connectionError {
                            Text(connectionError).foregroundStyle(.red)
                        }
                    }
                    Section {
                        NavigationLink("Open sample conversation") {
                            ConversationView(sample: sample, chatID: SampleNotebook.rootID)
                        }
                    }
                }
                .navigationTitle("BoardGPT")
            }
        }
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.arguments.contains("--boardgpt-live-smoke") {
                connectLiveSmokeTest()
            }
        }
        #endif
    }

    private func connect() {
        do {
            host = try ResOSBridge(origin: origin, token: token)
            token = ""
            connectionError = nil
        } catch {
            connectionError = error.localizedDescription
        }
    }

    #if DEBUG
    private func connectLiveSmokeTest() {
        struct Connection: Decodable {
            let origin: String
            let token: String
        }
        let file = URL.cachesDirectory.appendingPathComponent("boardgpt-live-smoke.json")
        do {
            let data = try Data(contentsOf: file)
            try FileManager.default.removeItem(at: file)
            let connection = try JSONDecoder().decode(Connection.self, from: data)
            host = try ResOSBridge(origin: connection.origin, token: connection.token)
        } catch {
            connectionError = "The live test connection could not be loaded."
        }
    }
    #endif
}

private struct ProjectsView: View {
    let host: ResOSBridge
    let disconnect: () -> Void

    @State private var projects: [BridgeProject] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        List(projects) { project in
            NavigationLink(project.name) {
                ChatsView(host: host, project: project)
            }
            .accessibilityIdentifier("project-" + project.id)
        }
        .navigationTitle("ResOS projects")
        .toolbar {
            Button("Disconnect", action: disconnect)
        }
        .overlay {
            if let error {
                ContentUnavailableView("Can’t load projects", systemImage: "exclamationmark.circle", description: Text(error))
            } else if !loaded {
                ProgressView()
            } else if projects.isEmpty {
                ContentUnavailableView("No projects", systemImage: "folder")
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            projects = try await host.projects()
            loaded = true
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private struct ChatsView: View {
    let host: ResOSBridge
    let project: BridgeProject

    @State private var chats: [BridgeChat] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        List(chats) { chat in
            NavigationLink(chat.title) {
                ConversationView(host: host, projectID: project.id, chatID: chat.id)
            }
            .accessibilityIdentifier("chat-" + chat.id)
        }
        .navigationTitle(project.name)
        .overlay {
            if let error {
                ContentUnavailableView("Can’t load conversations", systemImage: "exclamationmark.circle", description: Text(error))
            } else if !loaded {
                ProgressView()
            } else if chats.isEmpty {
                ContentUnavailableView("No conversations", systemImage: "bubble.left")
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            chats = try await host.chats(project: project.id)
            loaded = true
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private struct ConversationView: View {
    private enum Destination: Hashable, Identifiable {
        case discussion(String)
        case source(BridgeAnchor)

        var id: Self { self }
    }

    private struct Remote {
        let host: ResOSBridge
        let projectID: String
        let chatID: String

        func load() async throws -> BridgeConversation {
            try await host.conversation(project: projectID, chat: chatID)
        }

        func send(_ prompt: BridgePrompt) async throws -> BridgeRun {
            try await host.send(prompt, project: projectID, chat: chatID)
        }
    }

    @Environment(\.dismiss) private var dismiss
    private let host: ResOSBridge?
    private let projectID: String?
    private let chatID: String
    private let sample: SampleNotebook?
    private let revealInParent: ((BridgeAnchor) -> Void)?
    private var remote: Remote? {
        guard let host, let projectID else { return nil }
        return Remote(host: host, projectID: projectID, chatID: chatID)
    }
    @State private var conversation: BridgeConversation?
    @State private var draft = ""
    @State private var pending: BridgePrompt?
    @State private var attempt = 0
    @State private var sending = false
    @State private var run: BridgeRun?
    @State private var error: String?
    @State private var canDiscuss = false
    @State private var destination: Destination?
    @State private var selectedPassage: BridgeSelection?
    @State private var focusSelection: BridgeAnchor?
    @State private var focusRequest = UUID()
    @State private var archivedMessage: BridgeMessage?

    init(sample: SampleNotebook, chatID: String, focus: BridgeAnchor? = nil, revealInParent: ((BridgeAnchor) -> Void)? = nil) {
        self.sample = sample
        self.chatID = chatID
        self.revealInParent = revealInParent
        host = nil
        projectID = nil
        _focusSelection = State(initialValue: focus)
    }

    init(host: ResOSBridge, projectID: String, chatID: String, focus: BridgeAnchor? = nil, revealInParent: ((BridgeAnchor) -> Void)? = nil) {
        self.host = host
        self.projectID = projectID
        self.chatID = chatID
        self.revealInParent = revealInParent
        sample = nil
        _focusSelection = State(initialValue: focus)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let conversation {
                ChatTimeline(
                    snapshot: .init(
                        messages: conversation.messages,
                        discussions: conversation.discussions ?? [],
                        canDiscuss: canDiscuss,
                        source: conversation.source,
                        focus: focusSelection,
                        focusRequest: focusRequest,
                        archivedMessage: archivedMessage
                    ),
                    onDiscussion: { destination = .discussion($0) },
                    onSelection: { if selectedPassage == nil { selectedPassage = $0 } },
                    onSource: showSource,
                    onRefresh: load
                )
            } else if error == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let error {
                Text(error).foregroundStyle(.red).padding()
                if conversation == nil { Button("Retry") { Task { await load() } } }
            }
        }
        .navigationTitle(conversation?.title ?? "Conversation")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            composer
        }
        .task { await load() }
        .task(id: attempt) {
            if let pending, let remote { await waitForReply(to: pending, on: remote) }
        }
        .task(id: selectedPassage) {
            if let selectedPassage { await startDiscussion(selectedPassage) }
        }
        .task(id: focusRequest) { await fetchArchivedSource() }
        .navigationDestination(item: $destination) { route in
            switch route {
            case .discussion(let id):
                chat(id, revealInParent: focus)
            case .source(let anchor):
                chat(anchor.conversationId, focus: anchor)
            }
        }
    }

    @ViewBuilder
    private func chat(_ id: String, focus: BridgeAnchor? = nil, revealInParent: ((BridgeAnchor) -> Void)? = nil) -> some View {
        if let host, let projectID {
            ConversationView(host: host, projectID: projectID, chatID: id, focus: focus, revealInParent: revealInParent)
        } else if let sample {
            ConversationView(sample: sample, chatID: id, focus: focus, revealInParent: revealInParent)
        }
    }

    private func focus(_ anchor: BridgeAnchor) {
        focusSelection = anchor
        focusRequest = UUID()
    }

    private func showSource(_ anchor: BridgeAnchor) {
        if let revealInParent {
            revealInParent(anchor)
            dismiss()
        } else {
            destination = .source(anchor)
        }
    }

    private func fetchArchivedSource() async {
        archivedMessage = nil
        guard let focusSelection, let host, let projectID else { return }
        if conversation?.messages.contains(where: { $0.revisionId == focusSelection.revisionId }) == true { return }
        do {
            let revision = try await host.revision(for: focusSelection, project: projectID)
            try Task.checkCancellation()
            archivedMessage = revision
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if selectedPassage != nil {
                ProgressView("Opening discussion")
            }
            if remote == nil {
                Text("Sample conversation · Prewritten replies")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let run {
                switch run.status {
                case .queued: Text("Queued on Linux")
                case .running: Text("Running on Linux")
                case .complete: EmptyView()
                case .interrupted: Text(run.error ?? "Run interrupted on Linux")
                case .failed: Text(run.error ?? "Run failed on Linux")
                }
            }
            if pending != nil && !sending {
                Button("Resume checking") { beginAttempt() }
            }
            HStack(alignment: .bottom) {
                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(8)
                    .disabled(pending != nil)
                    .accessibilityIdentifier("chat-composer")
                Button("Send", action: send)
                    .buttonStyle(.borderedProminent)
                    .disabled(conversation == nil || pending != nil || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding()
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func load() async {
        do {
            if let remote {
                conversation = try await remote.load()
                if let supported = try? await remote.host.supportsDiscussions() { canDiscuss = supported }
            } else if let sample {
                conversation = try sample.load(chatID)
                canDiscuss = true
            }
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func send() {
        if let sample {
            do {
                conversation = try sample.reply(to: draft, in: chatID)
                draft = ""
            } catch {
                self.error = error.localizedDescription
            }
            return
        }
        pending = BridgePrompt(source: draft)
        draft = ""
        run = nil
        beginAttempt()
    }

    private func startDiscussion(_ selection: BridgeSelection) async {
        defer { selectedPassage = nil }
        do {
            let child: BridgeConversation
            if let remote {
                child = try await remote.host.startDiscussion(selection, project: remote.projectID, chat: chatID)
            } else if let sample {
                child = try sample.startDiscussion(selection, in: chatID)
            } else {
                return
            }
            try Task.checkCancellation()
            guard let source = child.source, source.conversationId == chatID else { throw BridgeError.invalidResponse }
            var children = conversation?.discussions ?? []
            if !children.contains(where: { $0.id == child.id }) {
                children.append(BridgeDiscussion(id: child.id, title: child.title, source: source))
                conversation?.discussions = children
            }
            error = nil
            destination = .discussion(child.id)
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func beginAttempt() {
        sending = true
        error = nil
        attempt += 1
    }

    private func waitForReply(to prompt: BridgePrompt, on remote: Remote) async {
        defer { sending = false }
        do {
            let accepted = try await remote.send(prompt)
            guard accepted.requestId == prompt.requestId else { throw BridgeError.invalidResponse }
            run = accepted
            for index in 0..<90 {
                if index > 0 { try await Task.sleep(for: .seconds(2)) }
                let snapshot = try await remote.load()
                try Task.checkCancellation()
                conversation = snapshot
                if let updated = snapshot.runs.first(where: { $0.id == accepted.id }) {
                    run = updated
                    if updated.status.isFinished {
                        pending = nil
                        return
                    }
                }
            }
            throw BridgeError.disconnected
        } catch BridgeError.rejected(let code, let detail) where code == 400 || code == 409 {
            if !Task.isCancelled {
                draft = prompt.source
                pending = nil
                error = BridgeError.rejected(code, detail).localizedDescription
            }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
