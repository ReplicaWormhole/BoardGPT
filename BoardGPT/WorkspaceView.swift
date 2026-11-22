import SwiftUI

struct WorkspaceView: View {
    @AppStorage("resOSOrigin") private var origin = ""
    @State private var token = ""
    @State private var host: ResOSBridge?
    @State private var connectionError: String?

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
                            ConversationView()
                        }
                    }
                }
                .navigationTitle("BoardGPT")
            }
        }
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

    private let remote: Remote?
    @State private var conversation: BridgeConversation?
    @State private var draft = ""
    @State private var pending: BridgePrompt?
    @State private var attempt = 0
    @State private var sending = false
    @State private var run: BridgeRun?
    @State private var error: String?

    init() {
        remote = nil
    }

    init(host: ResOSBridge, projectID: String, chatID: String) {
        remote = Remote(host: host, projectID: projectID, chatID: chatID)
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if let conversation {
                        ForEach(conversation.messages) { message in
                            messageView(message).id(message.id)
                        }
                        if conversation.messages.isEmpty {
                            ContentUnavailableView("Start a conversation", systemImage: "bubble.left")
                        }
                    } else if error == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    if let error {
                        Text(error).foregroundStyle(.red)
                    }
                }
                .padding(24)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: conversation?.messages.last?.id) { _, messageID in
                if let messageID { scroll.scrollTo(messageID, anchor: .bottom) }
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
        .refreshable { await load() }
    }

    private func messageView(_ message: BridgeMessage) -> some View {
        let isUser = message.role == .user
        return VStack(alignment: .leading, spacing: 6) {
            Text(isUser ? "You" : "Assistant")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(message.source)
                .textSelection(.enabled)
        }
        .padding(12)
        .background(isUser ? Color.accentColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 14))
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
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
            } else if conversation == nil {
                conversation = try BridgeConversation.sample()
            }
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func send() {
        if remote == nil {
            conversation?.messages.append(.sample(role: .user, source: draft))
            conversation?.messages.append(.sample(
                role: .assistant,
                source: "Both terms in the differential are scalars and transposes of each other, so they are equal. That gives d(rᵀr) = 2rᵀdr."
            ))
            draft = ""
            return
        }
        pending = BridgePrompt(source: draft)
        draft = ""
        run = nil
        beginAttempt()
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
