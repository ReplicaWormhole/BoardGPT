import SwiftUI
import PhotosUI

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
    @State private var expanded: Set<String> = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        List(visibleChats, id: \.chat.id) { row in
            let chat = row.chat
            HStack {
                NavigationLink(chat.title) {
                    ConversationView(host: host, projectID: project.id, chatID: chat.id)
                }
                .accessibilityIdentifier("chat-" + chat.id)
                .contextMenu {
                    if row.hasChildren {
                        Button(expanded.contains(chat.id) ? "Hide discussions" : "Show discussions") {
                            toggleDiscussions(of: chat.id)
                        }
                    }
                }
                if row.hasChildren {
                    Button {
                        toggleDiscussions(of: chat.id)
                    } label: {
                        Image(systemName: expanded.contains(chat.id) ? "chevron.down" : "list.bullet.indent")
                            .frame(width: 40, height: 34)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(expanded.contains(chat.id) ? "Hide discussions" : "Show discussions")
                    .accessibilityIdentifier("discussion-tree-" + chat.id)
                }
            }
            .padding(.leading, CGFloat(min(row.depth, 5)) * 18)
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

    private struct ChatRow {
        let chat: BridgeChat
        let depth: Int
        let hasChildren: Bool
    }

    private var visibleChats: [ChatRow] {
        let children = Dictionary(grouping: chats, by: \.parentId)
        func rows(for parent: String?, depth: Int) -> [ChatRow] {
            (children[parent] ?? []).flatMap { chat in
                let row = ChatRow(chat: chat, depth: depth, hasChildren: children[chat.id] != nil)
                return expanded.contains(chat.id) ? [row] + rows(for: chat.id, depth: depth + 1) : [row]
            }
        }
        return rows(for: nil, depth: 0)
    }

    private func toggleDiscussions(of id: String) {
        if !expanded.insert(id).inserted { expanded.remove(id) }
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
    private struct ActiveInk: Identifiable {
        let id = UUID()
        let message: BridgeMessage
        let document: InkDocument
    }

    private enum Destination: Hashable, Identifiable {
        case discussion(String)
        case source(BridgeAnchor)

        var id: Self { self }
    }

    private struct RunFollow: Equatable {
        let id: String
        private let attempt = UUID()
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
    @FocusState private var composerFocused: Bool
    @State private var pending: BridgePrompt?
    @State private var attempt = 0
    @State private var sending = false
    @State private var run: BridgeRun?
    @State private var followRequest: RunFollow?
    @State private var followFailed = false
    @State private var inspectedRun: BridgeRun?
    @State private var canStream = false
    @State private var canInspectContext = false
    @State private var error: String?
    @State private var canDiscuss = false
    @State private var canAttach = false
    @State private var destination: Destination?
    @State private var passageToDiscuss: BridgeSelection?
    @State private var selectedPassage: BridgeSelection?
    @State private var clearSelectionRequest = UUID()
    @State private var focusSelection: BridgeAnchor?
    @State private var focusRequest = UUID()
    @State private var archivedMessage: BridgeMessage?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var screenshot: Screenshot?
    @State private var openedScreenshot: Screenshot?
    @State private var requestedImage: String?
    @State private var inkEnabled = false
    @State private var activeInk: ActiveInk?
    @State private var inkRevisions: Set<String> = []
    @AppStorage("chatInkTool") private var inkTool = ChatInkTool.pen
    @AppStorage("chatInkTip") private var inkTip = ChatInkTip.variable
    @AppStorage("chatInkSize") private var inkSize = ChatInkSize.medium
    @AppStorage("chatInkColor") private var inkColor = ChatInkStyle.automaticColor
    @State private var fingerInk = false
    @State private var undoInkRequest = UUID()
    @State private var canUndoInk = false

    private var inkNamespace: String {
        #if DEBUG
        if sample != nil, let testNamespace = ProcessInfo.processInfo.environment["BOARDGPT_INK_TEST_NAMESPACE"] {
            return testNamespace
        }
        #endif
        return host?.inkOrigin ?? "sample"
    }

    private var inkNotebook: InkNotebook {
        InkNotebook(namespace: host?.inkOrigin ?? "sample", conversationID: chatID)
    }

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
                        archivedMessage: archivedMessage,
                        activeMessageIDs: conversation.runs.filter { !$0.status.isFinished }.map(\.id),
                        inspectableMessageIDs: canInspectContext ? conversation.runs.filter { $0.status.isFinished }.map(\.id) : []
                    ),
                    inkStore: ConversationInkStore(
                        namespace: inkNamespace, projectID: projectID, conversationID: chatID
                    ),
                    inkEnabled: inkEnabled,
                    inkStyle: ChatInkStyle(tool: inkTool, tip: inkTip, size: inkSize, color: inkColor),
                    fingerInk: fingerInk,
                    undoInkRequest: undoInkRequest,
                    onInkUndoAvailability: { canUndoInk = $0 },
                    onInkError: { error = $0 },
                    onDiscussion: openDiscussion,
                    onSelection: { passageToDiscuss = inkEnabled ? nil : $0 },
                    clearSelectionRequest: clearSelectionRequest,
                    onSource: showSource,
                    onRefresh: load,
                    onImage: { requestedImage = $0 },
                    onRun: { id in inspectedRun = conversation.runs.first { $0.id == id } }
                )
                .overlay(alignment: .bottom) {
                    if let passageToDiscuss, !inkEnabled, selectedPassage == nil {
                        discussionActions(for: passageToDiscuss)
                            .padding(.bottom, 8)
                    }
                }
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
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !inkRevisions.isEmpty {
                    Menu("Previous markup", systemImage: "clock.arrow.circlepath") {
                        ForEach(legacyInkMessages, id: \.revisionId) { message in
                            Button(String(message.source.prefix(65))) { openLegacyInk(message) }
                        }
                    }
                }
                Toggle(isOn: $inkEnabled) {
                    Label("Draw", systemImage: "pencil.tip")
                }
                .toggleStyle(.button)
                .accessibilityIdentifier("chat-ink-mode")
                .disabled(conversation == nil)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if inkEnabled {
                ChatInkToolbar(
                    tool: $inkTool, tip: $inkTip, size: $inkSize, color: $inkColor, fingerInk: $fingerInk,
                    canUndo: canUndoInk, onUndo: { undoInkRequest = UUID() }
                )
            }
        }
        .safeAreaInset(edge: .bottom) {
            composer
        }
        .task { await load() }
        .task(id: attempt) {
            if let pending, let remote { await submit(pending, on: remote) }
        }
        .task(id: followRequest) {
            if let request = followRequest, let remote { await follow(request, on: remote) }
        }
        .task(id: selectedPassage) {
            if let selectedPassage { await startDiscussion(selectedPassage) }
        }
        .task(id: focusRequest) { await fetchArchivedSource() }
        .task(id: selectedPhoto) { await importScreenshot() }
        .task(id: requestedImage) { await openScreenshot() }
        .onChange(of: inkEnabled) { _, enabled in
            if enabled {
                composerFocused = false
                clearPassageSelection()
            }
        }
        .onChange(of: conversation?.messages, initial: true) { _, _ in updateInkRevisions() }
        .onChange(of: archivedMessage) { _, _ in updateInkRevisions() }
        .sheet(item: $activeInk) { ink in
            InkEditor(document: ink.document) { edited in
                try inkNotebook.save(edited, for: ink.message)
                inkRevisions.insert(ink.message.revisionId)
            }
        }
        .sheet(item: $openedScreenshot) { image in
            ScreenshotSheet(image: image.preview)
        }
        .sheet(item: $inspectedRun) { run in
            if let remote {
                RunInspector(
                    run: Binding(
                        get: { conversation?.runs.first { $0.id == run.id } ?? run },
                        set: { _ in }
                    ),
                    loadContext: {
                        try await remote.host.runContext(project: remote.projectID, chat: remote.chatID, run: run.id)
                    }
                )
            }
        }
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

    private var inkSourceMessages: [BridgeMessage] {
        (conversation?.messages ?? []) + (archivedMessage.map { [$0] } ?? [])
    }

    private var legacyInkMessages: [BridgeMessage] {
        inkSourceMessages.filter { inkRevisions.contains($0.revisionId) }
    }

    private func updateInkRevisions() {
        inkRevisions = Set(inkSourceMessages.filter(inkNotebook.contains).map(\.revisionId))
    }

    private func openLegacyInk(_ message: BridgeMessage) {
        do {
            activeInk = ActiveInk(message: message, document: try inkNotebook.load(message))
        } catch {
            self.error = "BoardGPT couldn’t open the saved drawing."
        }
    }

    private func importScreenshot() async {
        guard let selectedPhoto else { return }
        do {
            guard let data = try await selectedPhoto.loadTransferable(type: Data.self) else {
                throw Screenshot.ImportError.unsupported
            }
            try Task.checkCancellation()
            screenshot = try Screenshot.prepare(data)
            error = nil
            self.selectedPhoto = nil
        } catch {
            if !Task.isCancelled {
                self.error = error.localizedDescription
                self.selectedPhoto = nil
            }
        }
    }

    private func openScreenshot() async {
        guard let requestedImage, let remote else { return }
        do {
            let bytes = try await remote.host.image(project: remote.projectID, chat: chatID, message: requestedImage)
            try Task.checkCancellation()
            openedScreenshot = try Screenshot(preview: Screenshot.thumbnail(in: bytes), jpeg: bytes)
            self.requestedImage = nil
        } catch {
            if !Task.isCancelled {
                self.error = error.localizedDescription
                self.requestedImage = nil
            }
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
                Button("Retry sending") { beginAttempt() }
            }
            if followFailed, let run {
                Button("Reconnect to run") {
                    followFailed = false
                    error = nil
                    followRequest = RunFollow(id: run.id)
                }
            }
            if let run, !run.status.isFinished, canInspectContext {
                Button("Run activity", systemImage: "waveform.path") { inspectedRun = run }
                    .font(.caption)
            }
            if let screenshot {
                HStack {
                    Image(uiImage: screenshot.preview)
                        .resizable().scaledToFit().frame(width: 68, height: 52)
                        .accessibilityLabel("Screenshot preview")
                    Text("Screenshot")
                    Button("Remove", systemImage: "xmark.circle") { self.screenshot = nil }
                        .labelStyle(.iconOnly)
                        .disabled(pending != nil)
                }
            }
            HStack(alignment: .bottom) {
                if canAttach {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label("Add screenshot", systemImage: "plus.circle")
                            .labelStyle(.iconOnly)
                    }
                    .disabled(pending != nil)
                }
                TextField("Message", text: $draft, axis: .vertical)
                    .focused($composerFocused)
                    .lineLimit(1...5)
                    .padding(8)
                    .disabled(pending != nil)
                    .accessibilityIdentifier("chat-composer")
                Button("Send", action: send)
                    .buttonStyle(.borderedProminent)
                    .disabled(conversation == nil || pending != nil || run?.status.isFinished == false || (
                        screenshot == nil && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ))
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
                if let features = try? await remote.host.features() {
                    canDiscuss = features.contains("discussions")
                    canAttach = features.contains("images")
                    canStream = features.contains("runEvents")
                    canInspectContext = features.contains("runContext")
                }
                if let active = conversation?.runs.last(where: { !$0.status.isFinished }) {
                    run = active
                    if followRequest?.id != active.id || followFailed {
                        followFailed = false
                        followRequest = RunFollow(id: active.id)
                    }
                }
                #if DEBUG
                if canAttach, conversation?.source != nil,
                   ProcessInfo.processInfo.arguments.contains("--boardgpt-live-smoke-image") {
                    let fixture = URL.cachesDirectory.appendingPathComponent("boardgpt-live-smoke-image.jpg")
                    if FileManager.default.fileExists(atPath: fixture.path) {
                        let data = try Data(contentsOf: fixture)
                        try FileManager.default.removeItem(at: fixture)
                        screenshot = try Screenshot.prepare(data)
                    }
                }
                #endif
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
        let source = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Review the attached screenshot." : draft
        pending = BridgePrompt(source: source, imageJPEG: screenshot?.jpeg)
        draft = ""
        run = nil
        beginAttempt()
    }

    @ViewBuilder
    private func discussionActions(for selection: BridgeSelection) -> some View {
        let overlapping = (conversation?.discussions ?? []).filter { discussion in
            let source = discussion.source
            return source.messageId == selection.messageId && source.revisionId == selection.revisionId
                && source.startByte < selection.endByte && selection.startByte < source.endByte
        }
        let exact = overlapping.filter {
            $0.source.startByte == selection.startByte && $0.source.endByte == selection.endByte
        }
        let matches = exact.isEmpty ? overlapping : exact

        HStack {
            if exact.isEmpty {
                Button("Start discussion") {
                    clearPassageSelection()
                    selectedPassage = selection
                }
                .buttonStyle(.borderedProminent)
            }
            if let discussion = matches.first, matches.count == 1 {
                Button("Open discussion") { openDiscussion(discussion.id) }
                    .buttonStyle(.borderedProminent)
            } else if !matches.isEmpty {
                Menu("Open discussion") {
                    ForEach(matches) { discussion in
                        Button(discussion.title) { openDiscussion(discussion.id) }
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            Button("Clear selection", systemImage: "xmark") { clearPassageSelection() }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
        }
        .padding(6)
        .background(.regularMaterial, in: Capsule())
    }

    private func openDiscussion(_ id: String) {
        clearPassageSelection()
        destination = .discussion(id)
    }

    private func clearPassageSelection() {
        passageToDiscuss = nil
        clearSelectionRequest = UUID()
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

    private func submit(_ prompt: BridgePrompt, on remote: Remote) async {
        defer { sending = false }
        do {
            let accepted = try await remote.send(prompt)
            try Task.checkCancellation()
            guard accepted.requestId == prompt.requestId else { throw BridgeError.invalidResponse }
            run = accepted
            pending = nil
            screenshot = nil
            followFailed = false
            followRequest = RunFollow(id: accepted.id)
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

    private func refreshRun(_ id: String, on remote: Remote) async throws -> BridgeRun {
        let snapshot = try await remote.load()
        try Task.checkCancellation()
        guard let saved = snapshot.runs.first(where: { $0.id == id }) else { throw BridgeError.invalidResponse }
        conversation = snapshot
        run = saved
        return saved
    }

    private func follow(_ request: RunFollow, on remote: Remote) async {
        do {
            for retry in 0..<3 {
                if retry > 0 { try await Task.sleep(for: .seconds(retry)) }
                do {
                    if try await refreshRun(request.id, on: remote).status.isFinished { break }
                    if canStream {
                        await stream(request.id, on: remote)
                    }
                    if try await refreshRun(request.id, on: remote).status.isFinished { break }
                    if !canStream {
                        for _ in 0..<90 {
                            try await Task.sleep(for: .seconds(2))
                            if try await refreshRun(request.id, on: remote).status.isFinished { break }
                        }
                        if run?.status.isFinished == true { break }
                    }
                    throw BridgeError.disconnected
                } catch {
                    if Task.isCancelled || retry == 2 { throw error }
                }
            }
            try Task.checkCancellation()
            followFailed = false
            followRequest = nil
        } catch {
            if !Task.isCancelled {
                followFailed = true
                self.error = error.localizedDescription
            }
        }
    }

    private func stream(_ id: String, on remote: Remote) async {
        var answer = ""
        do {
            try await remote.host.streamRun(project: remote.projectID, chat: remote.chatID, run: id) { event in
                guard !Task.isCancelled, var snapshot = conversation else { return }
                answer = event.reset ? event.text : answer + event.text
                if let index = snapshot.runs.firstIndex(where: { $0.id == id }) {
                    snapshot.runs[index] = event.run
                }
                if !answer.isEmpty {
                    if let index = snapshot.messages.firstIndex(where: { $0.id == id }) {
                        if !event.text.isEmpty || event.reset {
                            let message = snapshot.messages[index]
                            snapshot.messages[index] = BridgeMessage(
                                id: message.id, revisionId: message.revisionId, role: .assistant, source: answer
                            )
                        }
                    } else {
                        let questionIndex = snapshot.messages.firstIndex { $0.id == event.questionId }
                        let nextQuestionIndex = questionIndex.flatMap { index in
                            snapshot.messages[(index + 1)...].firstIndex { $0.role == .user }
                        }
                        snapshot.messages.insert(
                            BridgeMessage(id: id, revisionId: id, role: .assistant, source: answer),
                            at: nextQuestionIndex ?? snapshot.messages.endIndex
                        )
                    }
                }
                conversation = snapshot
                run = event.run
            }
        } catch BridgeError.rejected(404, _) {
            canStream = false
        } catch {
            // Reconcile with the saved run before subscribing again.
        }
    }

}

private struct RunInspector: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var run: BridgeRun
    let loadContext: () async throws -> BridgeRunContext
    @State private var context: BridgeRunContext?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let activity = run.activity {
                    Section("Run activity") {
                        if let usage = activity.usage {
                            LabeledContent("Input tokens", value: usage.input.formatted())
                            LabeledContent("Output tokens", value: usage.output.formatted())
                            LabeledContent("Reasoning tokens", value: usage.reasoning.formatted())
                        }
                        if let steps = activity.steps {
                            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in Text(step) }
                        }
                        if let summary = activity.summary, !summary.isEmpty {
                            DisclosureGroup("Reasoning summary") {
                                Text(summary).textSelection(.enabled)
                            }
                        }
                    }
                } else if !run.status.isFinished {
                    Section("Run activity") {
                        ProgressView(run.status == .queued ? "Queued on Linux" : "Running on Linux")
                    }
                }
                if let context {
                    Section("Context used") {
                        if let model = context.model { LabeledContent("Model", value: model) }
                        LabeledContent("Text budget", value: "\(context.usedBytes.formatted()) / \(context.limitBytes.formatted()) bytes")
                        LabeledContent("Earlier history entries omitted", value: context.omittedCount.formatted())
                        if context.hasImage { Label("Image attached to this turn", systemImage: "photo") }
                        ForEach(Array(context.entries.enumerated()), id: \.offset) { index, entry in
                            DisclosureGroup(entry.quote == nil ? "History entry \(index + 1)" : "Source passage") {
                                if let quote = entry.quote { Text(quote).italic() }
                                if !entry.question.isEmpty { Text(entry.question) }
                                if let answer = entry.answer { Text(answer) }
                            }
                            .textSelection(.enabled)
                        }
                        DisclosureGroup("Prepared text input") {
                            Text(context.input)
                                .font(.footnote.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                } else if let error {
                    Text(error).foregroundStyle(.secondary)
                } else {
                    ProgressView("Loading context")
                }
            }
            .navigationTitle("Run details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .task(id: run.status.isFinished) {
            do {
                context = try await loadContext()
                error = nil
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}

private struct ScreenshotSheet: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding()
                .accessibilityLabel("Attached screenshot")
                .navigationTitle("Screenshot")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}
