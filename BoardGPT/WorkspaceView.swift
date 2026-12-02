import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

private struct ConversationRoute: Hashable {
    let id = UUID()
    let chatID: String
    let view: AnyView

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

private extension EnvironmentValues {
    @Entry var workspaceRenamedChat: BridgeChat? = nil
    @Entry var pushConversation: ((ConversationRoute) -> Void)? = nil
}

private struct ConversationNavigation<Root: View>: View {
    var deletedChats: Set<String> = []
    @ViewBuilder let root: (@escaping (ConversationRoute) -> Void) -> Root
    @State private var path: [ConversationRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            root({ path.append($0) }).navigationDestination(for: ConversationRoute.self) { route in
                route.view
            }
        }
        .environment(\.pushConversation, { path.append($0) })
        .onChange(of: deletedChats) {
            if let deleted = path.firstIndex(where: { deletedChats.contains($0.chatID) }) {
                path.removeSubrange(deleted...)
            }
        }
    }
}

struct WorkspaceView: View {
    @AppStorage("resOSOrigin") private var origin = ""
    @AppStorage("boardAppearance") private var appearance = BoardAppearance.system
    @State private var token = ""
    @State private var host: ResOSBridge?
    @State private var initialProjects: [BridgeProject]?
    @State private var restoring = true
    @State private var connecting = false
    @State private var connectionError: String?
    @State private var sample = SampleNotebook()

    var body: some View {
        Group {
            if let host {
                ProjectsView(host: host, initialProjects: initialProjects, disconnect: disconnect)
            } else if restoring {
                ProgressView("Opening BoardGPT")
            } else {
                ConversationNavigation { push in
                    Form {
                        Section("Connect to Linux") {
                            TextField("HTTPS origin", text: $origin)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            SecureField("ResOS device token", text: $token)
                                .textInputAutocapitalization(.never)
                            Button(connecting ? "Connecting…" : "Connect") {
                                Task { await connect() }
                            }
                            .disabled(connecting || origin.isEmpty || token.isEmpty)
                            if let connectionError {
                                Text(connectionError).foregroundStyle(.red)
                            }
                        }
                        .disabled(connecting)
                        Section {
                            Button("Open sample conversation") {
                                push(ConversationRoute(chatID: SampleNotebook.rootID,
                                                       view: AnyView(ConversationView(sample: sample, chatID: SampleNotebook.rootID))))
                            }
                        }
                    }
                    .navigationTitle("BoardGPT")
                    .toolbar { BoardAppearanceMenu() }
                }
            }
        }
        .preferredColorScheme(appearance.colorScheme)
        .task { await restorePairing() }
    }

    private func restorePairing() async {
        guard restoring else { return }
        defer { restoring = false }
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--boardgpt-ui-sample") { return }
        if arguments.contains("--boardgpt-live-smoke") || arguments.contains("--boardgpt-pair-live") {
            await connectLiveSmokeTest(savePairing: arguments.contains("--boardgpt-pair-live"))
            return
        }
        #endif
        do {
            guard let pairing = try ResOSPairing.load() else { return }
            origin = pairing.origin
            host = try ResOSBridge(origin: pairing.origin, token: pairing.token)
        } catch {
            connectionError = error.localizedDescription
        }
    }

    private func connect() async {
        guard !connecting else { return }
        connecting = true
        connectionError = nil
        defer { connecting = false }
        do {
            let pairing = ResOSPairing(
                origin: origin.trimmingCharacters(in: .whitespacesAndNewlines),
                token: token.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            let bridge = try ResOSBridge(origin: pairing.origin, token: pairing.token)
            let projects = try await bridge.projects()
            try pairing.save()
            origin = pairing.origin
            initialProjects = projects
            host = bridge
            token = ""
        } catch {
            connectionError = error.localizedDescription
        }
    }

    private func disconnect() throws {
        #if DEBUG
        let smokeTest = ProcessInfo.processInfo.arguments.contains("--boardgpt-live-smoke")
        #else
        let smokeTest = false
        #endif
        if !smokeTest {
            if let host { try SavedChatImages(pairing: host.inkOrigin).removeAll() }
            try ResOSPairing.remove()
        }
        initialProjects = nil
        connectionError = nil
        host = nil
    }

    #if DEBUG
    private func connectLiveSmokeTest(savePairing: Bool) async {
        let file = URL.cachesDirectory.appendingPathComponent("boardgpt-live-smoke.json")
        do {
            let data = try Data(contentsOf: file)
            try FileManager.default.removeItem(at: file)
            let pairing = try JSONDecoder().decode(ResOSPairing.self, from: data)
            if savePairing {
                origin = pairing.origin
                token = pairing.token
                await connect()
            } else {
                host = try ResOSBridge(origin: pairing.origin, token: pairing.token)
            }
        } catch {
            connectionError = "The live test connection could not be loaded."
        }
    }
    #endif
}

private struct ProjectsView: View {
    private struct OpenFile {
        let file: RepositoryFile
        let page: Int?
        let line: Int?
    }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let host: ResOSBridge
    let disconnect: () throws -> Void

    @State private var projects: [BridgeProject]?
    @State private var loading = false
    @State private var error: Error?
    @State private var disconnectError: String?
    @State private var capabilities: Set<String> = []
    @State private var addingProject = false
    @State private var showingRecentAnswers = false
    @State private var showingSavedImages = false
    @State private var recentAnswer: BridgeRecentAnswer?
    @State private var answerFocus: ChatTimeline.AnswerFocus?
    @State private var selectedProjectID: String?
    @State private var selectedChatID: String?
    @State private var renamedChat: BridgeChat?
    @State private var sidebarVisible = true
    @State private var filesByProject: [String: Bool] = [:]
    @State private var activityRefresh = UUID()
    @State private var openedFile: OpenFile?
    @State private var showingProjects = false
    @State private var projectToRemove: BridgeProject?
    @State private var removingProject = false
    @State private var projectActionError: String?
    @State private var deletedChats: Set<String> = []

    init(host: ResOSBridge, initialProjects: [BridgeProject]?, disconnect: @escaping () throws -> Void) {
        self.host = host
        self.disconnect = disconnect
        _projects = State(initialValue: initialProjects)
    }

    private var selectedProject: BridgeProject? {
        projects?.first { $0.id == selectedProjectID }
    }

    var body: some View {
        HStack(spacing: 0) {
            if horizontalSizeClass == .regular {
                sidebar
                    .frame(width: sidebarVisible ? 280 : 0)
                    .clipped()
                    .allowsHitTesting(sidebarVisible)
                    .accessibilityHidden(!sidebarVisible)
                if sidebarVisible { Divider() }
            }
            VStack(spacing: 0) {
                if !sidebarVisible {
                    HStack { sidebarToggle; Spacer() }
                        .padding(.horizontal, 8)
                        .background(BoardPalette.sidebar)
                }
                ConversationNavigation(deletedChats: deletedChats) { _ in
                    Group {
                        if let selectedProject, let selectedChatID {
                            ConversationView(host: host, projectID: selectedProject.id, chatID: selectedChatID,
                                             answerFocus: recentAnswer?.projectId == selectedProject.id
                                                && recentAnswer?.conversationId == selectedChatID ? answerFocus : nil,
                                             onRename: { renamedChat = $0 },
                                             onActivity: { activityRefresh = UUID() }, deletedChats: deletedChats)
                                .id([selectedProject.id, selectedChatID])
                        } else {
                            ContentUnavailableView("Select a chat", systemImage: "bubble.left")
                        }
                    }
                }
                .id(selectedChatID)
                .accessibilityHidden(openedFile != nil)
                .overlay {
                    if let selectedProject, let openedFile {
                        Group {
                            if openedFile.file.fileExtension == "pdf" {
                                ProjectPDFPreview(host: host, projectID: selectedProject.id, path: openedFile.file.id,
                                                  name: openedFile.file.name, initialPage: openedFile.page,
                                                  close: { self.openedFile = nil })
                            } else {
                                RepositoryFilePreview(host: host, projectID: selectedProject.id, file: openedFile.file,
                                                      initialLine: openedFile.line, close: { self.openedFile = nil })
                            }
                        }
                        .id(openedFile.file.id)
                        .environment(\.showWorkspaceFile, nil)
                        .environment(\.pushConversation, nil)
                        .background(.background)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if horizontalSizeClass != .regular {
                    sidebar.opacity(sidebarVisible ? 1 : 0)
                        .allowsHitTesting(sidebarVisible)
                        .accessibilityHidden(!sidebarVisible)
                }
            }
        }
        .environment(\.showWorkspaceFile, { file, page, line in
            guard selectedProject != nil else { return false }
            openedFile = OpenFile(file: file, page: page, line: line)
            if horizontalSizeClass != .regular { sidebarVisible = false }
            return true
        })
        .onChange(of: selectedProjectID) {
            deletedChats = []
            openedFile = nil
            if recentAnswer?.projectId != selectedProjectID {
                selectedChatID = nil
                recentAnswer = nil
                answerFocus = nil
            }
        }
        .sheet(isPresented: $showingRecentAnswers) {
            RecentAnswersView(host: host) { answer in
                if let projects, !projects.contains(where: { $0.id == answer.projectId }) {
                    self.projects = projects + [BridgeProject(id: answer.projectId, name: answer.projectName)]
                }
                recentAnswer = answer
                answerFocus = .init(messageID: answer.messageId)
                openedFile = nil
                selectedProjectID = answer.projectId
                selectedChatID = answer.conversationId
                if horizontalSizeClass != .regular { sidebarVisible = false }
                showingRecentAnswers = false
            }
        }
        .environment(\.workspaceRenamedChat, renamedChat)
        .sheet(isPresented: $showingSavedImages) {
            SavedChatImagesView(images: SavedChatImages(pairing: host.inkOrigin))
        }
    }

    private var sidebarToggle: some View {
        Button {
            withAnimation { sidebarVisible.toggle() }
        } label: {
            Image(systemName: "sidebar.left")
                .frame(width: 44, height: 44)
        }
        .tint(BoardPalette.control)
        .accessibilityLabel(sidebarVisible ? "Hide sidebar" : "Show sidebar")
        .accessibilityIdentifier("workspace-sidebar-toggle")
    }

    private var sidebar: some View {
        NavigationStack {
            Group {
                if let selectedProject {
                    ChatsView(host: host, project: selectedProject, capabilities: capabilities, selection: $selectedChatID,
                              browsingFiles: Binding(
                                get: { filesByProject[selectedProject.id] ?? false },
                                set: { filesByProject[selectedProject.id] = $0 }
                              ), renamedChat: renamedChat, activityRefresh: activityRefresh, onRename: { renamedChat = $0 }, onDelete: { removed in
                        deletedChats.formUnion(removed)
                        if let answer = recentAnswer, removed.contains(answer.conversationId) {
                            recentAnswer = nil
                            answerFocus = nil
                        }
                    }) {
                        openedFile = nil
                        if horizontalSizeClass != .regular { sidebarVisible = false }
                    }
                    .id(selectedProject.id)
                } else {
                    projectList
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(BoardPalette.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if sidebarVisible { sidebarToggle }
                }
                ToolbarItem(placement: .principal) {
                    Button { showingProjects = true } label: {
                        Label(selectedProject?.name ?? "Projects", systemImage: "chevron.down")
                            .lineLimit(1)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Workspace actions", systemImage: "ellipsis.circle") {
                        Button("Recent answers", systemImage: "clock") { showingRecentAnswers = true }
                            .disabled(projects?.isEmpty != false)
                        Button("Saved images", systemImage: "photo.on.rectangle") { showingSavedImages = true }
                        BoardAppearanceMenu()
                        if capabilities.contains("addProject") {
                            Button("Add project", systemImage: "plus") { addingProject = true }
                                .disabled(loading)
                        }
                        Button("Forget pairing") { forgetPairing() }
                    }
                    .accessibilityLabel("Workspace actions")
                    .accessibilityIdentifier("workspace-actions")
                }
            }
        }
        .background(BoardPalette.sidebar)
        .tint(BoardPalette.control)
        .sheet(isPresented: $showingProjects) {
            NavigationStack {
                projectList
                    .navigationTitle("Projects")
                    .toolbar { Button("Done") { showingProjects = false } }
            }
        }
        .sheet(isPresented: $addingProject) {
            if capabilities.contains("folderPicker") {
                NavigationStack {
                    RepositoryFilesView(host: host, projectID: nil,
                                        canCreateSharedFolder: capabilities.contains("sharedFolderCreate"),
                                        onChooseFolder: selectAddedProject)
                        .navigationTitle("Choose project folder")
                }
            } else {
                AddProjectView(host: host, onAdd: selectAddedProject)
            }
        }
        .overlay {
            if let error, projects?.isEmpty != false {
                ContentUnavailableView {
                    Label("Can’t load projects", systemImage: "exclamationmark.circle")
                } description: {
                    Text(error.localizedDescription)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .disabled(loading)
                }
            } else if projects == nil {
                ProgressView("Connecting to ResOS")
            } else if projects?.isEmpty == true {
                ContentUnavailableView("No projects", systemImage: "folder")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let error, projects?.isEmpty == false {
                Text(error.localizedDescription)
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(.regularMaterial)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            async let features = host.features()
            if projects == nil || error != nil { await load(retrying: true) }
            if let available = try? await features { capabilities = available }
        }
        .refreshable {
            await load()
            if let available = try? await host.features() { capabilities = available }
        }
        .alert("Can’t forget pairing", isPresented: Binding(
            get: { disconnectError != nil },
            set: { if !$0 { disconnectError = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(disconnectError ?? "")
        }
    }

    private var projectList: some View {
        List(projects ?? []) { project in
            Button {
                selectedProjectID = project.id
                showingProjects = false
            } label: {
                Label(project.name, systemImage: project.id == selectedProjectID ? "checkmark" : "folder")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("project-" + project.id)
            .contextMenu {
                if capabilities.contains("removeProject") {
                    Button("Delete project", systemImage: "trash", role: .destructive) { projectToRemove = project }
                        .disabled(removingProject)
                }
            }
        }
        .confirmationDialog("Delete project?", isPresented: Binding(
            get: { projectToRemove != nil }, set: { if !$0 { projectToRemove = nil } }
        ), titleVisibility: .visible, presenting: projectToRemove) { project in
            Button("Delete project", role: .destructive) { Task { await removeProject(project) } }
        } message: { project in
            Text("Remove \(project.name) and its chats from the workspace? Relink the same folder to recover the chats. Linux files stay in place.")
        }
        .alert("Can’t delete project", isPresented: Binding(
            get: { projectActionError != nil }, set: { if !$0 { projectActionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(projectActionError ?? "")
        }
    }

    private func removeProject(_ project: BridgeProject) async {
        guard !removingProject else { return }
        removingProject = true
        defer { removingProject = false }
        do {
            try await host.removeProject(project.id)
            projects?.removeAll { $0.id == project.id }
            if selectedProjectID == project.id { selectedProjectID = nil }
            if recentAnswer?.projectId == project.id {
                recentAnswer = nil
                answerFocus = nil
            }
        } catch {
            projectActionError = error.localizedDescription
        }
    }

    private func selectAddedProject(_ project: BridgeProject) {
        var updated = projects ?? []
        if !updated.contains(where: { $0.id == project.id }) { updated.append(project) }
        projects = updated
        error = nil
        selectedProjectID = project.id
        sidebarVisible = true
    }

    private func forgetPairing() {
        do {
            try disconnect()
        } catch {
            disconnectError = error.localizedDescription
        }
    }

    private func load(retrying: Bool = false) async {
        guard !loading, !addingProject, !removingProject else { return }
        loading = true
        defer { loading = false }
        for attempt in 0...(retrying ? 2 : 0) {
            do {
                if attempt > 0 { try await Task.sleep(for: .seconds(attempt)) }
                let updatedProjects = try await host.projects()
                try Task.checkCancellation()
                projects = updatedProjects
                error = nil
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error
                guard BridgeError.isTemporaryConnectionFailure(error) else { return }
            }
        }
    }
}

private struct RecentAnswersView: View {
    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let open: (BridgeRecentAnswer) -> Void

    @State private var answers: [BridgeRecentAnswer]?
    @State private var error: String?
    @State private var bridgeNeedsUpdate = false
    @State private var loading = false

    var body: some View {
        NavigationStack {
            List(answers ?? []) { answer in
                Button {
                    open(answer)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(answer.projectName).lineLimit(1)
                            Spacer()
                            Text(answer.finishedAt, style: .relative)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(answer.conversationTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(answer.preview)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .foregroundStyle(.primary)
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recent-answer-" + answer.messageId)
            }
            .overlay {
                if let error {
                    ContentUnavailableView {
                        Label("Can’t load recent answers", systemImage: "clock")
                    } description: {
                        Text(error)
                    } actions: {
                        if !bridgeNeedsUpdate {
                            Button("Retry") { Task { await load() } }
                        }
                    }
                } else if answers == nil {
                    ProgressView("Loading recent answers")
                } else if answers?.isEmpty == true {
                    ContentUnavailableView("No recent answers", systemImage: "clock")
                }
            }
            .navigationTitle("Recent answers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        bridgeNeedsUpdate = false
        do {
            let updated = try await host.recentAnswers()
            try Task.checkCancellation()
            answers = updated
        } catch BridgeError.rejected(404, _) {
            bridgeNeedsUpdate = true
            error = "Update the ResOS bridge to load recent answers."
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private struct AddProjectView: View {
    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let onAdd: (BridgeProject) -> Void

    @State private var path = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Repository path on Linux", text: $path)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("repository-path")
                    .disabled(saving)
                Text("Enter a repository folder already cloned on the ResOS host.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Add project")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Linking…" : "Link repository") { Task { await add() } }
                        .disabled(saving || path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func add() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            let project = try await host.addProject(path: path)
            dismiss()
            onAdd(project)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ChatsView: View {
    @Environment(\.scenePhase) private var scenePhase
    let host: ResOSBridge
    let project: BridgeProject
    let capabilities: Set<String>
    @Binding var selection: String?
    @Binding var browsingFiles: Bool
    let renamedChat: BridgeChat?
    let activityRefresh: UUID
    let onRename: (BridgeChat) -> Void
    let onDelete: (Set<String>) -> Void
    let showChat: () -> Void

    @State private var chats: [BridgeChat] = []
    @State private var expanded: Set<String> = []
    @State private var loaded = false
    @State private var loading = false
    @State private var creating = false
    @State private var chatToRename: BridgeChat?
    @State private var chatToDelete: BridgeChat?
    @State private var deleting = false
    @State private var deletionError: String?
    @State private var newChatID = UUID().uuidString.lowercased()
    @State private var browsingPDFs = false
    @State private var error: String?
    @State private var chatQuery = ""
    @FocusState private var searchFocused: Bool

    private var searchTerm: String {
        chatQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            if browsingFiles {
                RepositoryFilesView(host: host, projectID: project.id)
            } else {
                chatList
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if capabilities.contains("projectFiles") {
                Picker("Workspace tab", selection: $browsingFiles) {
                    Text("Chats").tag(false)
                    Text("Files").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(8)
            }
        }
        .onChange(of: renamedChat) { _, renamed in
            guard let renamed, let index = chats.firstIndex(where: { $0.id == renamed.id }) else { return }
            let existing = chats[index]
            chats[index] = BridgeChat(id: renamed.id, title: renamed.title, parentId: existing.parentId,
                                      lastActivity: existing.lastActivity)
        }
        .toolbar {
            Button("PDF Library", systemImage: "doc.richtext") { browsingPDFs = true }
                .labelStyle(.iconOnly)
            if capabilities.contains("createChat"), !browsingFiles {
                Button("New chat", systemImage: "square.and.pencil") { Task { await createChat() } }
                    .disabled(loading || creating)
            }
        }
        .task(id: activityRefresh) { await load() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                await load()
            }
        }
        .fullScreenCover(isPresented: $browsingPDFs, onDismiss: { Task { await load() } }) {
            WorkspacePDFsView(host: host, projectID: project.id,
                              library: PDFMarkupLibrary(namespace: host.inkOrigin, projectID: project.id))
        }
    }

    private var chatList: some View {
        let rows = visibleChats
        return List(rows, id: \.chat.id) { row in
            let chat = row.chat
            HStack {
                Button { selection = chat.id; showChat() } label: {
                    HStack(spacing: 8) {
                        if chat.parentId != nil {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Discussion")
                        }
                        Text(chat.title)
                            .font(.subheadline.weight(selection == chat.id ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chat-" + chat.id)
                .accessibilityAddTraits(selection == chat.id ? .isSelected : [])
                .contextMenu {
                    if capabilities.contains("renameChat") {
                        Button("Rename chat", systemImage: "pencil") {
                            chatToRename = chat
                        }
                        .disabled(deleting)
                    }
                    if capabilities.contains("deleteChat") {
                        Button(chat.parentId == nil ? "Delete chat" : "Delete discussion",
                               systemImage: "trash", role: .destructive) { chatToDelete = chat }
                            .disabled(deleting)
                    }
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
            .padding(.leading, CGFloat(min(row.depth, 3)) * 12)
            .listRowSeparator(.hidden)
            .listRowBackground(RoundedRectangle(cornerRadius: 10).fill(selection == chat.id ? BoardPalette.selected : .clear))
        }
        .scrollContentBackground(.hidden)
        .background(BoardPalette.sidebar)
        .foregroundStyle(BoardPalette.text)
        .overlay {
            if let error {
                ContentUnavailableView("Can’t load conversations", systemImage: "exclamationmark.circle", description: Text(error))
            } else if !loaded {
                ProgressView()
            } else if chats.isEmpty {
                ContentUnavailableView("No conversations", systemImage: "bubble.left")
            } else if rows.isEmpty {
                Text("No matching chats")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if loaded && (!chats.isEmpty || !chatQuery.isEmpty) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Search chat titles", text: $chatQuery)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .onSubmit { searchFocused = false }
                        .accessibilityIdentifier("chat-title-search")
                    if !chatQuery.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { chatQuery = "" }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, chatQuery.isEmpty ? 12 : 0)
                .frame(minHeight: 44)
                .background(BoardPalette.panel, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(BoardPalette.sidebar)
            }
        }
        .confirmationDialog("Delete conversation?", isPresented: Binding(
            get: { chatToDelete != nil }, set: { if !$0 { chatToDelete = nil } }
        ), titleVisibility: .visible, presenting: chatToDelete) { chat in
            Button(chat.parentId == nil ? "Delete chat" : "Delete discussion", role: .destructive) {
                Task { await delete(chat) }
            }
        } message: { chat in
            Text("Delete \(chat.title), its replies, and all discussions beneath it?")
        }
        .sheet(item: $chatToRename) { chat in
            ChatRenameSheet(title: chat.title) { newTitle in
                onRename(try await host.renameChat(chat.id, in: project.id, title: newTitle))
            }
        }
        .alert("Can’t delete conversation", isPresented: Binding(
            get: { deletionError != nil }, set: { if !$0 { deletionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deletionError ?? "")
        }
        .onChange(of: selection) { searchFocused = false }
        .refreshable { await load() }
    }

    private struct ChatRow {
        let chat: BridgeChat
        let depth: Int
        let hasChildren: Bool
    }

    private var visibleChats: [ChatRow] {
        let term = searchTerm
        let ordered = BridgeChat.orderedByActivity(chats)
        if !term.isEmpty {
            return ordered.filter { $0.title.localizedStandardContains(term) }
                .map { ChatRow(chat: $0, depth: 0, hasChildren: false) }
        }
        let children = Dictionary(grouping: ordered, by: \.parentId)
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
        guard !loading, !creating, !deleting else { return }
        loading = true
        defer { loading = false }
        do {
            let updated = try await host.chats(project: project.id)
            guard !deleting else { return }
            chats = updated
            loaded = true
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func delete(_ chat: BridgeChat) async {
        guard !deleting else { return }
        deleting = true
        defer { deleting = false }
        do {
            let removed = try await host.deleteChat(chat.id, in: project.id)
            chats.removeAll { removed.contains($0.id) }
            expanded.subtract(removed)
            if let selection, removed.contains(selection) {
                self.selection = chat.parentId
            }
            onDelete(removed)
        } catch {
            deletionError = error.localizedDescription
        }
    }

    private func createChat() async {
        guard !loading, !creating else { return }
        creating = true
        defer { creating = false }
        do {
            let chat = try await host.createChat(id: newChatID, project: project.id)
            if !chats.contains(where: { $0.id == chat.id }) { chats.append(chat) }
            loaded = true
            error = nil
            selection = chat.id
            showChat()
            newChatID = UUID().uuidString.lowercased()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ChatRenameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let save: (String) async throws -> Void
    @State private var draft: String
    @State private var saving = false
    @State private var error: String?

    init(title: String, save: @escaping (String) async throws -> Void) {
        self.title = title
        self.save = save
        _draft = State(initialValue: title)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Chat title", text: $draft)
                    .disabled(saving)
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .navigationTitle("Rename chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await submit() } }
                        .disabled(saving || BridgeChat.validTitle(draft) == nil || BridgeChat.validTitle(draft) == title)
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func submit() async {
        guard !saving, let updated = BridgeChat.validTitle(draft), updated != title else { return }
        saving = true
        defer { saving = false }
        do {
            try await save(updated)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ConversationView: View {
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

    private enum Mode: String, CaseIterable {
        case agent, chat

        var title: String { self == .agent ? "Agent" : "Chat" }
        var symbol: String { self == .agent ? "pencil" : "bubble.left" }
    }

    private struct Remote {
        let host: ResOSBridge
        let projectID: String
        let chatID: String

        func load(liveControls: Bool = false) async throws -> BridgeConversation {
            try await host.conversation(project: projectID, chat: chatID, liveControls: liveControls)
        }

        func send(_ prompt: BridgePrompt) async throws -> BridgeRun {
            try await host.send(prompt, project: projectID, chat: chatID)
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.pushConversation) private var pushConversation
    @Environment(\.showWorkspaceFile) private var showWorkspaceFile
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.workspaceRenamedChat) private var workspaceRenamedChat
    @State private var composerHeight: CGFloat = 0
    @State private var notebookEditing = false
    @State private var dictation = ComposerDictation()
    private let host: ResOSBridge?
    private let projectID: String?
    private let chatID: String
    private let sample: SampleNotebook?
    private let answerFocus: ChatTimeline.AnswerFocus?
    private let revealInParent: ((BridgeAnchor) -> Void)?
    private let onRename: ((BridgeChat) -> Void)?
    private let onActivity: (() -> Void)?
    private var remote: Remote? {
        guard let host, let projectID else { return nil }
        return Remote(host: host, projectID: projectID, chatID: chatID)
    }
    @State private var conversation: BridgeConversation?
    @State private var draft = ""
    @FocusState private var composerFocused: Bool
    @State private var pending: BridgePrompt?
    @State private var submittedDraft = ""
    @State private var attempt = 0
    @State private var sending = false
    @State private var run: BridgeRun?
    @State private var followRequest: RunFollow?
    @State private var followFailed = false
    @State private var canStream = false
    @State private var loadedCapabilities = false
    @State private var canWrite = false
    @AppStorage("composerMode.sample") private var preferredMode = Mode.agent
    @AppStorage("legacyReplySpacing.sample") private var legacyReplySpacing: Data?
    @AppStorage("chatTypography.sample") private var savedTypography: String?
    @State private var stopping = false
    @State private var error: String?
    @State private var canDiscuss = false
    @State private var canAttach = false
    @State private var canSelectModel = false
    @State private var showingRunSettings = false
    @State private var models: [BridgeModel]?
    @State private var modelError: String?
    @State private var loadingModels = false
    @State private var selectedModel: String?
    @State private var selectedEffort: String?
    @State private var destination: Destination?
    @State private var quotedPassage: String?
    @State private var reviewingQuote = false
    @State private var selectedPassage: BridgeSelection?
    @State private var clearSelectionRequest = UUID()
    @State private var focusSelection: BridgeAnchor?
    @State private var focusRequest = UUID()
    @State private var archivedMessage: BridgeMessage?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var pickingPhoto = false
    @State private var pickingFile = false
    @State private var selectedFile: URL?
    @State private var document: ComposerDocument?
    @State private var reviewingDocument = false
    @State private var screenshot: Screenshot?
    @State private var openedScreenshot: Screenshot?
    @State private var requestedImage: String?
    @State private var canOpenProjectFiles = false
    @State private var openedProjectFile: ProjectFileLink?
    @State private var linkedPDF: PDFMarkup?
    @State private var openedLinkedPDF: PDFMarkup?
    @State private var inkEnabled = false
    @State private var textTool = false
    @State private var activeInk: ActiveInk?
    @State private var inkRevisions: Set<String> = []
    @AppStorage("chatInkTool") private var inkTool = ChatInkTool.pen
    @AppStorage("chatInkSelectionMode") private var selectionMode = ChatSelectionMode.boxed
    @AppStorage("chatLastDrawingTool") private var lastDrawingTool = ChatInkTool.pen
    @AppStorage("chatInkTip") private var inkTip = ChatInkTip.variable
    @AppStorage("chatInkSize") private var inkSize = ChatInkSize.medium
    @AppStorage("chatInkOpacity") private var inkOpacity = 1.0
    @AppStorage("chatEraserMode") private var eraserMode = ChatEraserMode.whole
    @AppStorage("chatEraserSize") private var eraserSize = ChatEraserSize.medium
    @AppStorage("chatPaperPattern") private var paperPattern = ChatPaperPattern.plain
    @AppStorage("chatPaperSpacing") private var paperSpacing = 32.0
    @AppStorage("chatInkColor") private var inkColor = ChatInkStyle.automaticColor
    @State private var fingerInk = false
    @State private var undoInkRequest = UUID()
    @State private var canUndoInk = false
    @State private var addPaperRequest: UUID?
    @State private var pages = ChatPages()
    @State private var showingPages = false
    @State private var exportingChat = false
    @State private var exportedChat: ProjectFileTransfer?
    @State private var canShareInk = false
    @State private var inkRefresh = UUID()
    @State private var publishedInkRefresh: UUID?
    @State private var publishingInk = false
    @State private var draftInkPage: BridgeInkPage?
    @State private var inkScreenshotID: UUID?
    @State private var canRename = false
    @State private var showingRename = false
    @State private var canQueue = false
    @State private var hasLiveControls = false
    @State private var showingRunControls = false
    @State private var steering = false
    @State private var pendingSteering: BridgeSteerPrompt?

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

    private var conversationInkStore: ConversationInkStore {
        ConversationInkStore(namespace: inkNamespace, projectID: projectID, conversationID: chatID)
    }

    private var pdfLibrary: PDFMarkupLibrary? {
        guard let host, let projectID else { return nil }
        return PDFMarkupLibrary(namespace: host.inkOrigin, projectID: projectID)
    }

    private var paperStyle: ChatPaperStyle {
        ChatPaperStyle(pattern: paperPattern, spacing: paperSpacing)
    }

    private var paperSettings: Binding<ChatPaperStyle> {
        Binding(get: { paperStyle }, set: {
            if paperPattern != $0.pattern { paperPattern = $0.pattern }
            if paperSpacing != $0.spacing { paperSpacing = $0.spacing }
        })
    }

    private var deletedChats: Set<String> = []

    init(sample: SampleNotebook, chatID: String, focus: BridgeAnchor? = nil, revealInParent: ((BridgeAnchor) -> Void)? = nil) {
        self.sample = sample
        self.chatID = chatID
        self.revealInParent = revealInParent
        onRename = nil
        onActivity = nil
        answerFocus = nil
        host = nil
        projectID = nil
        _focusSelection = State(initialValue: focus)
        _savedTypography = AppStorage("chatTypography.sample." + chatID)
    }

    init(host: ResOSBridge, projectID: String, chatID: String, focus: BridgeAnchor? = nil,
         revealInParent: ((BridgeAnchor) -> Void)? = nil, initialScreenshot: Screenshot? = nil,
         initialDocument: ComposerDocument? = nil, answerFocus: ChatTimeline.AnswerFocus? = nil,
         onRename: ((BridgeChat) -> Void)? = nil, onActivity: (() -> Void)? = nil,
         deletedChats: Set<String> = []) {
        self.host = host
        self.projectID = projectID
        self.chatID = chatID
        self.revealInParent = revealInParent
        self.answerFocus = answerFocus
        self.onRename = onRename
        self.deletedChats = deletedChats
        self.onActivity = onActivity
        sample = nil
        _focusSelection = State(initialValue: focus)
        _screenshot = State(initialValue: initialScreenshot)
        _document = State(initialValue: initialDocument)
        let scope = [host.inkOrigin, projectID, chatID].map { Data($0.utf8).base64EncodedString() }
        _preferredMode = AppStorage(wrappedValue: .agent, "composerMode." + scope.joined(separator: "."))
        _legacyReplySpacing = AppStorage("legacyReplySpacing." + scope.joined(separator: "."))
        _savedTypography = AppStorage("chatTypography." + scope.joined(separator: "."))
    }

    var body: some View {
        conversationWithSheets
        .navigationDestination(item: $destination) { route in
            switch route {
            case .discussion(let id):
                chat(id, revealInParent: focus)
            case .source(let anchor):
                chat(anchor.conversationId, focus: anchor)
            }
        }
        .fullScreenCover(item: $openedLinkedPDF) { item in
            if let pdfLibrary, let remote {
                NavigationStack {
                    AnyView(PDFMarkupView(
                        host: remote.host, projectID: remote.projectID, library: pdfLibrary, item: item,
                        close: { openedLinkedPDF = nil },
                        attachToOpenChat: canAttach && pending == nil && screenshot == nil ? { page in
                            screenshot = page
                            openedLinkedPDF = nil
                        } : nil,
                        attachSelectionToOpenChat: pending == nil && document == nil ? { excerpt in
                            document = excerpt
                            openedLinkedPDF = nil
                        } : nil,
                        insideLinkedChat: true
                    ))
                }
            }
        }
        .fullScreenCover(item: $openedProjectFile) { link in
            if let host, let projectID {
                if (link.name as NSString).pathExtension.lowercased() == "pdf" {
                    ProjectPDFPreview(host: host, projectID: projectID, path: link.path, name: link.name,
                                      initialPage: link.page)
                } else {
                    RepositoryFilePreview(host: host, projectID: projectID,
                                          file: RepositoryFile(name: link.name, id: link.path, compiledPDF: nil),
                                          initialLine: link.line)
                }
            }
        }
    }

    private var conversationWithSheets: some View {
        interactiveTimeline
        .sheet(item: $activeInk) { ink in
            InkEditor(document: ink.document) { edited in
                try inkNotebook.save(edited, for: ink.message)
                inkRevisions.insert(ink.message.revisionId)
            }
        }
        .sheet(item: $openedScreenshot) { image in
            ScreenshotSheet(image: image.preview)
        }
        .sheet(item: $exportedChat) { file in
            ProjectActivitySheet(file: file.url)
        }
        .sheet(isPresented: $showingRunControls) {
            if let conversation, let remote {
                RunControlsView(conversation: conversation, onAnswer: { id, answers in
                    try await remote.host.respond(to: id, project: remote.projectID, chat: chatID, answers: answers)
                    conversationRefreshAfterDecision(id)
                }, onDecline: { id in
                    try await remote.host.decline(id, project: remote.projectID, chat: chatID)
                    conversationRefreshAfterDecision(id)
                })
            }
        }
        .sheet(isPresented: $showingRename) {
            if let conversation { ChatRenameSheet(title: conversation.title, save: renameChat) }
        }
    }

    private var styledTimeline: some View {
        timelineContent
        .navigationTitle(conversation?.title ?? "Conversation")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { conversationToolbar }
        .toolbarBackground(BoardPalette.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .background(BoardPalette.canvas)
        .tint(BoardPalette.control)
        .overlay(alignment: .bottom) {
            if !notebookEditing {
                composer
                    .tint(BoardPalette.accent)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
            }
        }
    }

    private var interactiveTimeline: some View {
        styledTimeline
        .onChange(of: workspaceRenamedChat) { _, renamed in
            guard let renamed else { return }
            if renamed.id == chatID { conversation?.title = renamed.title }
            if let index = conversation?.discussions?.firstIndex(where: { $0.id == renamed.id }),
               let existing = conversation?.discussions?[index] {
                conversation?.discussions?[index] = BridgeDiscussion(id: existing.id, title: renamed.title, source: existing.source)
            }
        }
        .task { await load() }
        .task(id: inkRefresh) { await refreshInkPDF() }
        .onChange(of: conversation?.messages) {
            if nextActiveRun == nil { inkRefresh = UUID() }
        }
        .onChange(of: run?.status) {
            if nextActiveRun == nil { inkRefresh = UUID() }
        }
        .onChange(of: canShareInk) { if canShareInk { inkRefresh = UUID() } }
        .onChange(of: deletedChats) {
            conversation?.discussions?.removeAll { deletedChats.contains($0.id) }
            if case .discussion(let id) = destination, deletedChats.contains(id) { destination = nil }
        }
        .onDisappear { dictation.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { dictation.stop() }
            if phase == .active, canShareInk { inkRefresh = UUID() }
        }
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
        .task(id: selectedFile) { await importFile() }
        .photosPicker(isPresented: $pickingPhoto, selection: $selectedPhoto, matching: .images)
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image, .pdf, .plainText, .sourceCode, .json]) { result in
            switch result {
            case .success(let url): selectedFile = url
            case .failure(let error): self.error = error.localizedDescription
            }
        }
        .task(id: requestedImage) { await openScreenshot() }
        .onChange(of: inkEnabled) { _, enabled in
            if enabled {
                composerFocused = false
                clearPassageSelection()
            }
        }
        .onChange(of: inkTool) { previous, tool in
            if tool == .eraser, previous != .eraser, lastDrawingTool != previous {
                lastDrawingTool = previous
            }
        }
        .onChange(of: conversation?.messages, initial: true) { _, _ in updateInkRevisions() }
        .onChange(of: archivedMessage) { _, _ in updateInkRevisions() }
    }

    private var timelineContent: some View {
        VStack(spacing: 0) {
            if let conversation {
                ChatTimeline(
                    snapshot: .init(
                        messages: conversation.messages,
                        discussions: conversation.discussions ?? [],
                        canDiscuss: canDiscuss,
                        canAddQuote: pending == nil,
                        canOpenFiles: canOpenProjectFiles,
                        source: conversation.source,
                        focus: focusSelection,
                        focusRequest: focusRequest,
                        answerFocus: answerFocus,
                        archivedMessage: archivedMessage,
                        activeMessageIDs: conversation.runs.filter { !$0.status.isFinished }.map(\.id),
                        legacyReplySpacingIDs: legacyReplySpacing.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [],
                        latexTypography: savedTypography == "latex"
                    ),
                    inkStore: conversationInkStore,
                    paper: paperStyle,
                    inkEnabled: inkEnabled,
                    textTool: textTool,
                    inkStyle: ChatInkStyle(tool: inkTool, tip: inkTip, size: inkSize, color: inkColor,
                                           opacity: inkOpacity, eraserMode: eraserMode, eraserSize: eraserSize,
                                           selectionMode: selectionMode),
                    fingerInk: fingerInk,
                    undoInkRequest: undoInkRequest,
                    addPaperRequest: addPaperRequest,
                    onInkUndoAvailability: { canUndoInk = $0 },
                    onInkError: { error = $0 },
                    onInkSaved: { inkRefresh = UUID() },
                    onAskAboutInk: canShareInk ? { bounds in Task { await attachInkPage(selection: bounds) } } : nil,
                    onPencilTap: { inkTool = inkTool == .eraser ? lastDrawingTool : .eraser },
                    onDiscussion: openDiscussion,
                    onStartDiscussion: { selection in
                        if !inkEnabled, selectedPassage == nil { selectedPassage = selection }
                    },
                    onQuote: addQuote,
                    onAskAboutNote: addNoteToDraft,
                    onNotebookEditing: { notebookEditing = $0 },
                    clearSelectionRequest: clearSelectionRequest,
                    onSource: showSource,
                    onRefresh: load,
                    onImage: { requestedImage = $0 },
                    onFile: openFile,
                    pages: pages, composerClearance: composerHeight
                )
                .overlay {
                    if inkEnabled {
                        ChatInkToolbar(
                            tool: $inkTool, tip: $inkTip, size: $inkSize, color: $inkColor, opacity: $inkOpacity,
                            fingerInk: $fingerInk, eraserMode: $eraserMode, eraserSize: $eraserSize,
                            selectionMode: $selectionMode,
                            canUndo: canUndoInk, onUndo: { undoInkRequest = UUID() }, paper: paperSettings,
                            textTool: $textTool
                        )
                    }
                }
                .overlay(alignment: .trailing) {
                    if showingPages { ChatPageSidebar(pages: pages) }
                }
            } else if error == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let error {
                Text(error).foregroundStyle(.red).padding()
                if conversation == nil || !loadedCapabilities && remote != nil {
                    Button("Retry") { Task { await load() } }
                }
            }
        }
    }

    @ToolbarContentBuilder private var conversationToolbar: some ToolbarContent {
        if canRename, conversation != nil {
            ToolbarTitleMenu {
                Button("Rename chat") { showingRename = true }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            BoardAppearanceMenu()
            Button("Page overview", systemImage: "rectangle.split.2x1") { showingPages.toggle() }
                .disabled(pages.count == 0)
                .accessibilityAddTraits(showingPages ? .isSelected : [])
            Button("Export PDF", systemImage: "square.and.arrow.up") {
                Task { await exportChatPDF() }
            }
            .disabled(pages.count == 0 || exportingChat)
            if canShareInk {
                Button("Ask about this page", systemImage: "text.bubble") { Task { await attachInkPage() } }
                    .disabled(pages.count == 0 || publishingInk || screenshot != nil || pending != nil)
            }
            Button("Add paper", systemImage: "plus.rectangle") { addPaperRequest = UUID() }
                .disabled(conversation == nil)
            if let files = conversation?.files, !files.isEmpty {
                Menu("Linked files", systemImage: "link") {
                    ForEach(files) { file in
                        if let link = file.link {
                            Button(fileTitle(link), systemImage: "doc") { openFile(link) }
                        }
                    }
                }
            }
            if let linkedPDF {
                Button("Open linked PDF", systemImage: "doc.richtext") { openedLinkedPDF = linkedPDF }
                    .accessibilityHint(linkedPDF.name)
            }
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

    private func attachInkPage(selection: CGRect? = nil) async {
        guard let remote, let conversation, let page = pages.page, !publishingInk,
              screenshot == nil, pending == nil else { return }
        let reference = selection.flatMap { page.inkReference(for: $0) }
        let pageNumber = reference?.page ?? pages.current + 1
        let refresh = inkRefresh
        publishingInk = true
        defer { publishingInk = false }
        do {
            let data = try await page.renderPDF(title: conversation.title)
            let snapshot = try MarkupPDF(data: data).page(pageNumber)
                .screenshot(with: .init(), context: "Page \(pageNumber) of the annotated chat", region: reference?.region)
            let revision = try await remote.host.publishInkPDF(data, in: remote.projectID, chat: chatID)
            self.conversation?.inkPDFRevision = revision
            publishedInkRefresh = refresh
            guard screenshot == nil, pending == nil else { return }
            draftInkPage = BridgeInkPage(revision: revision, page: pageNumber)
            inkScreenshotID = snapshot.id
            screenshot = snapshot
            composerFocused = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func refreshInkPDF() async {
        do {
            try await Task.sleep(for: .milliseconds(1800))
            guard let remote, let conversation, let page = pages.page, canShareInk, !publishingInk,
                  conversationInkStore.hasSavedDrawing, publishedInkRefresh != inkRefresh,
                  nextActiveRun == nil else { return }
            let refresh = inkRefresh
            publishingInk = true
            defer {
                publishingInk = false
                if !Task.isCancelled && refresh != inkRefresh { inkRefresh = UUID() }
            }
            let data = try await page.renderPDF(title: conversation.title)
            try Task.checkCancellation()
            guard refresh == inkRefresh else { return }
            let revision = try await remote.host.publishInkPDF(data, in: remote.projectID, chat: chatID)
            self.conversation?.inkPDFRevision = revision
            publishedInkRefresh = refresh
        } catch {
            // The next saved edit or completed reply retries the update.
        }
    }

    private func fileTitle(_ link: ProjectFileLink) -> String {
        if let page = link.page { return "\(link.name), page \(page)" }
        if let line = link.line { return "\(link.name), line \(line)" }
        return link.name
    }

    private func openFile(_ link: ProjectFileLink) {
        let file = RepositoryFile(name: link.name, id: link.path, compiledPDF: nil)
        if showWorkspaceFile?(file, link.page, link.line) != true { openedProjectFile = link }
    }

    private func exportChatPDF() async {
        guard let page = pages.page, let conversation, !exportingChat else { return }
        exportingChat = true
        defer { exportingChat = false }
        do {
            exportedChat = ProjectFileTransfer(url: try await page.exportPDF(title: conversation.title))
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func renameChat(_ title: String) async throws {
        if let remote {
            let renamed = try await remote.host.renameChat(chatID, in: remote.projectID, title: title)
            conversation?.title = renamed.title
            onRename?(renamed)
        } else if let sample {
            try sample.rename(chatID, title: title)
            conversation?.title = title
        }
    }

    @ViewBuilder
    private func chat(_ id: String, focus: BridgeAnchor? = nil, revealInParent: ((BridgeAnchor) -> Void)? = nil) -> some View {
        if let host, let projectID {
            ConversationView(host: host, projectID: projectID, chatID: id, focus: focus, revealInParent: revealInParent,
                             onRename: { renamed in
                conversation?.discussions = conversation?.discussions?.map { discussion in
                    discussion.id == renamed.id
                        ? BridgeDiscussion(id: discussion.id, title: renamed.title, source: discussion.source) : discussion
                }
                onRename?(renamed)
            }, onActivity: onActivity, deletedChats: deletedChats)
        } else if let sample {
            ConversationView(sample: sample, chatID: id, focus: focus, revealInParent: revealInParent)
        }
    }

    private func focus(_ anchor: BridgeAnchor) {
        focusSelection = anchor
        focusRequest = UUID()
    }

    private func open(_ route: Destination) {
        guard let pushConversation else {
            destination = route
            return
        }
        switch route {
        case .discussion(let id):
            pushConversation(ConversationRoute(chatID: id, view: AnyView(chat(id, revealInParent: focus))))
        case .source(let anchor):
            pushConversation(ConversationRoute(chatID: anchor.conversationId,
                                               view: AnyView(chat(anchor.conversationId, focus: anchor))))
        }
    }

    private func showSource(_ anchor: BridgeAnchor) {
        if let revealInParent {
            revealInParent(anchor)
            dismiss()
        } else {
            open(.source(anchor))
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

    private func importFile() async {
        guard let selectedFile else { return }
        do {
            let file = try await Task.detached(priority: .userInitiated) {
                try ComposerDocument.read(selectedFile)
            }.value
            try Task.checkCancellation()
            switch file {
            case .image(let data, let name):
                guard canAttach else { throw Screenshot.ImportError.unsupported }
                screenshot = try Screenshot.prepare(data, context: name)
            case .document(let document):
                self.document = document
            }
            error = nil
            self.selectedFile = nil
        } catch {
            if !Task.isCancelled {
                self.error = error.localizedDescription
                self.selectedFile = nil
            }
        }
    }

    private func openScreenshot() async {
        guard let requestedImage, let remote else { return }
        do {
            let images = SavedChatImages(pairing: remote.host.inkOrigin)
            let cached = images.image(project: remote.projectID, chat: chatID, message: requestedImage)
            let bytes: Data
            if let cached { bytes = cached }
            else { bytes = try await remote.host.image(project: remote.projectID, chat: chatID, message: requestedImage) }
            try Task.checkCancellation()
            openedScreenshot = try Screenshot(preview: Screenshot.thumbnail(in: bytes), jpeg: bytes, context: nil)
            self.requestedImage = nil
            if cached == nil { try images.save(bytes, project: remote.projectID, chat: chatID, message: requestedImage) }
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
                RunActivityView(run: run, reconnecting: followFailed).id(run.id)
            } else if sending {
                ProgressView("Sending to ResOS").font(.caption)
            }
            if pending != nil && !sending {
                Button("Retry sending") { beginAttempt() }
            }
            if liveControlsSummary != nil {
                Button { showingRunControls = true } label: {
                    Label(liveControlsSummary ?? "Codex run controls", systemImage: "bolt.horizontal.circle")
                }
                .font(.callout)
                .accessibilityIdentifier("codex-run-controls")
            }
            if followFailed, let run {
                Button("Reconnect to run") {
                    followFailed = false
                    error = nil
                    followRequest = RunFollow(id: run.id)
                }
            }
            if let run, !run.status.isFinished, run.projectWrite == true {
                Button("Stop run", systemImage: "stop.circle") { Task { await stop(run) } }
                    .disabled(stopping)
                    .font(.caption)
            }
            VStack(alignment: .leading, spacing: 10) {
                if screenshot != nil || document != nil || quotedPassage != nil {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            if let screenshot {
                                attachmentChip(screenshot.context ?? "Screenshot", remove: { self.screenshot = nil }) {
                                    Image(uiImage: screenshot.preview)
                                        .resizable().scaledToFit().frame(width: 36, height: 30)
                                        .accessibilityLabel("Screenshot preview")
                                }
                            }
                            if quotedPassage != nil {
                                attachmentChip("Quoted passage", preview: { reviewingQuote = true },
                                               remove: { quotedPassage = nil }) {
                                    Image(systemName: "quote.opening")
                                }
                            }
                            if let document {
                                attachmentChip(document.name, detail: document.isExcerpt ? "Text excerpt" : "Text",
                                               preview: { reviewingDocument = true }, remove: { self.document = nil }) {
                                    Image(systemName: "doc.text")
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                TextField("Message", text: $draft, axis: .vertical)
                    .font(.body)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                    .focused($composerFocused)
                    .lineLimit(1...5)
                    .disabled(pending != nil || steering || dictation.active)
                    .accessibilityIdentifier("chat-composer")
                if selectedFile != nil || selectedPhoto != nil {
                    ProgressView("Preparing attachment").font(.caption)
                }
                if preparedSource.utf16.count > ComposerDocument.promptLimit {
                    Text("Shorten the message or remove the file excerpt.").font(.caption).foregroundStyle(.red)
                }
                HStack(spacing: 8) {
                    Button(dictation.active ? "Stop dictation" : "Dictate",
                           systemImage: dictation.active ? "stop.circle" : "mic") {
                        if dictation.active {
                            dictation.stop()
                        } else {
                            composerFocused = false
                            let prefix = draft.isEmpty || draft.last?.isWhitespace == true ? draft : draft + " "
                            Task {
                                await dictation.start(onText: { draft = prefix + $0 },
                                                      onError: { error = $0 })
                            }
                        }
                    }
                    .labelStyle(.iconOnly)
                    .disabled(pending != nil || steering)
                    if remote != nil {
                        Menu {
                            if canAttach {
                                Button("Photos", systemImage: "photo") { pickingPhoto = true }
                            }
                            Button("Files", systemImage: "folder") { pickingFile = true }
                        } label: {
                            Label("Attach", systemImage: "paperclip")
                                .labelStyle(.iconOnly)
                                .frame(width: 44, height: 44)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("composer-attach")
                        .disabled(pending != nil || steering || selectedFile != nil || selectedPhoto != nil)
                    }
                    if canWrite {
                        let mode = pending.map { $0.projectWrite ? Mode.agent : .chat } ?? preferredMode
                        Menu {
                            Picker("Mode", selection: $preferredMode) {
                                ForEach(Mode.allCases, id: \.self) { mode in
                                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                                }
                            }
                        } label: {
                            Label(mode.title, systemImage: mode.symbol)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("run-permissions")
                        .accessibilityHint("Agent can change files in this project. Chat is read-only.")
                        .disabled(pending != nil || steering || (run?.status.isFinished == false && !canQueue))
                    } else if loadedCapabilities && remote != nil {
                        Label(Mode.chat.title, systemImage: Mode.chat.symbol)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if canSelectModel {
                        Button {
                            showingRunSettings = true
                        } label: {
                            Label(activeModel?.label ?? "Model", systemImage: "slider.horizontal.3")
                                .font(.subheadline)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .frame(minHeight: 44)
                                .background(.quaternary, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("composer-run-settings")
                        .disabled(pending != nil)
                        .popover(isPresented: $showingRunSettings) {
                            runSettingsPicker.presentationCompactAdaptation(.popover)
                        }
                    }
                    if run?.status.isFinished == false && (canQueue || run?.canSteer == true) {
                        Menu {
                            if run?.canSteer == true {
                                Button("Steer active turn", systemImage: "bolt") { Task { await steer() } }
                                    .disabled(screenshot != nil || document != nil || quotedPassage != nil || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            if canQueue {
                                Button("Queue follow-up", systemImage: "text.badge.plus") { send(queueNext: true) }
                                    .disabled(canSelectModel && activeModel == nil)
                            }
                        } label: {
                            Label("Send options", systemImage: "arrow.up.circle.fill")
                                .labelStyle(.iconOnly)
                                .font(.title2)
                                .frame(width: 44, height: 44)
                        }
                        .disabled(!canSubmitDraft)
                    } else {
                        Button("Send", systemImage: "arrow.up") { send() }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.circle)
                            .disabled(!canSubmitDraft || run?.status.isFinished == false || (canSelectModel && activeModel == nil))
                    }
                }
            }
            .padding(12)
            .foregroundStyle(BoardPalette.text)
            .boardPanel(in: RoundedRectangle(cornerRadius: 24))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $reviewingDocument) {
            if let document { attachmentPreview(title: document.name, text: document.text) }
        }
        .sheet(isPresented: $reviewingQuote) {
            if let quotedPassage { attachmentPreview(title: "Quoted passage", text: quotedPassage) }
        }
    }

    private func attachmentPreview(title: String, text: String) -> some View {
        NavigationStack {
            ScrollView {
                Text(verbatim: text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { reviewingDocument = false; reviewingQuote = false } }
        }
    }

    private func attachmentChip<Icon: View>(_ title: String, detail: String? = nil,
                                            preview: (() -> Void)? = nil, remove: @escaping () -> Void,
                                            @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 7) {
            icon()
            if let preview {
                Button(action: preview) { attachmentLabel(title, detail: detail) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Previews the attached text")
            } else {
                attachmentLabel(title, detail: detail)
            }
            Button("Remove \(title)", systemImage: "xmark.circle.fill", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .disabled(pending != nil)
        }
        .font(.caption)
        .padding(7)
        .frame(maxWidth: 240)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func attachmentLabel(_ title: String, detail: String?) -> some View {
        VStack(alignment: .leading) {
            Text(title).lineLimit(1)
            if let detail { Text(detail).font(.caption2).foregroundStyle(.secondary) }
        }
    }

    private var activeModel: BridgeModel? { models?.first { $0.id == selectedModel } }

    private var runSettingsPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Run settings").font(.headline)
                Spacer()
                Button("Done") { showingRunSettings = false }
            }
            if let models {
                if models.isEmpty {
                    Text("No models available").font(.caption)
                    Button("Retry") { Task { await loadModels() } }
                } else {
                    Picker("Model", selection: Binding(get: { selectedModel }, set: { model in
                        if selectedModel != model {
                            selectedModel = model
                            selectedEffort = nil
                        }
                    })) {
                        ForEach(models) { model in Text(model.label).tag(Optional(model.id)) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("composer-model")
                }
                if let activeModel, !activeModel.efforts.isEmpty {
                    Picker("Thinking", selection: $selectedEffort) {
                        Text(activeModel.defaultEffort?.capitalized ?? "Default").tag(nil as String?)
                        ForEach(activeModel.efforts, id: \.self) { effort in
                            Text(effort.capitalized).tag(Optional(effort))
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("composer-thinking")
                }
            } else if let modelError {
                Text(modelError).font(.caption)
                Button("Retry") { Task { await loadModels() } }
            } else {
                ProgressView("Loading models")
            }
        }
        .padding(16)
        .frame(width: 270)
        .task { if models == nil { await loadModels() } }
    }

    private func loadModels() async {
        guard let remote, !loadingModels else { return }
        loadingModels = true
        defer { loadingModels = false }
        modelError = nil
        do {
            let catalog = try await remote.host.models(project: remote.projectID)
            try Task.checkCancellation()
            if !catalog.contains(where: { $0.id == selectedModel }) {
                selectedModel = (catalog.first { $0.isDefault } ?? catalog.first)?.id
                selectedEffort = nil
            }
            models = catalog
        } catch {
            if !Task.isCancelled { modelError = error.localizedDescription }
        }
    }

    private var preparedSource: String {
        let message = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : draft
        let quote = quotedPassage.map { source in
            source.components(separatedBy: .newlines).map { "> " + $0 }.joined(separator: "\n")
        }
        let context = [quote, screenshot?.context, document?.context].compactMap { $0 }
        var question = message
        if question.isEmpty && (screenshot != nil || document != nil || quotedPassage != nil) {
            question = "Review the attached material."
        }
        return ([question] + context).joined(separator: "\n\n")
    }

    private var canSubmitDraft: Bool {
        conversation != nil && pending == nil && !steering && !dictation.active && (remote == nil || loadedCapabilities)
            && (screenshot == nil || canAttach || remote == nil) && selectedFile == nil && selectedPhoto == nil
            && !preparedSource.isEmpty && preparedSource.utf16.count <= ComposerDocument.promptLimit
    }

    private var liveControlsSummary: String? {
        guard hasLiveControls, let conversation else { return nil }
        let pending = (conversation.pendingRequests?.questions.count ?? 0) + (conversation.pendingRequests?.approvals.count ?? 0)
        let queued = conversation.runs.count { $0.queueNext == true && $0.status == .queued }
        let sent = conversation.runs.reduce(0) { $0 + ($1.steering?.count ?? 0) }
        let parts = [pending > 0 ? "\(pending) pending" : nil, queued > 0 ? "\(queued) queued" : nil, sent > 0 ? "\(sent) steered" : nil]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func conversationRefreshAfterDecision(_ id: String) {
        conversation?.pendingRequests = conversation?.pendingRequests.map { requests in
            BridgePendingRequests(questions: requests.questions.filter { $0.id != id },
                                  approvals: requests.approvals.filter { $0.id != id })
        }
    }

    private func load() async {
        if savedTypography == nil {
            // Persist the typography before rendering so new ink uses the same layout when reopened.
            savedTypography = conversationInkStore.hasSavedDrawing ? "legacy" : "latex"
        }
        do {
            if let remote {
                let initial = try await remote.load(liveControls: hasLiveControls)
                let features: Set<String>
                do {
                    features = try await remote.host.features()
                } catch {
                    conversation = initial
                    throw error
                }
                let live = !features.isDisjoint(with: ["runSteering", "queuedFollowUps", "pendingRunRequests"])
                let snapshot = live && !hasLiveControls ? try await remote.load(liveControls: true) : initial
                hasLiveControls = live
                canQueue = features.contains("queuedFollowUps")
                if legacyReplySpacing == nil {
                    // Keep the old footer coordinates when upgrading a conversation with saved ink.
                    let ids = features.contains("runContext") && conversationInkStore.hasSavedDrawing
                        ? snapshot.runs.filter { $0.status.isFinished }.map(\.id) : []
                    legacyReplySpacing = try JSONEncoder().encode(ids)
                }
                conversation = snapshot
                if let id = UUID(uuidString: chatID),
                   let item = try? pdfLibrary?.record(id), item.hasChat {
                    linkedPDF = item
                }
                canDiscuss = features.contains("discussions")
                canOpenProjectFiles = features.contains("projectFiles")
                canRename = features.contains("renameChat")
                canAttach = features.contains("images")
                canShareInk = canAttach && features.contains("chatInkPDF")
                canSelectModel = features.contains("runModelSettings")
                canStream = features.contains("runEvents")
                if features.contains("projectWriteRuns") {
                    do {
                        canWrite = try await remote.host.allowsProjectWriting(remote.projectID)
                    } catch BridgeError.rejected(let status, _) where status == 403 || status == 404 {
                        canWrite = false
                    }
                } else {
                    canWrite = false
                }
                loadedCapabilities = true
                if let active = nextActiveRun {
                    run = active
                    if followRequest?.id != active.id || followFailed {
                        followFailed = false
                        followRequest = RunFollow(id: active.id)
                    }
                } else {
                    run = conversation?.runs.last
                    followRequest = nil
                }
                if canSelectModel && models == nil { await loadModels() }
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
                canRename = true
            }
            error = nil
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private var nextActiveRun: BridgeRun? {
        guard let runs = conversation?.runs else { return nil }
        if !hasLiveControls { return runs.last { !$0.status.isFinished } }
        return runs.first(where: { $0.status == .running }) ?? runs.first(where: { $0.status == .queued })
    }

    private func send(queueNext: Bool = false) {
        let source = preparedSource
        guard canSubmitDraft, !canSelectModel || activeModel != nil, !queueNext || canQueue,
              queueNext || run?.status.isFinished != false else { return }
        composerFocused = false
        if let sample {
            do {
                conversation = try sample.reply(to: source, in: chatID)
                draft = ""
                quotedPassage = nil
            } catch {
                self.error = error.localizedDescription
            }
            return
        }
        submittedDraft = draft
        let model = canSelectModel ? activeModel : nil
        let effort = selectedEffort.flatMap { model?.efforts.contains($0) == true ? $0 : nil }
        pending = BridgePrompt(source: source, imageJPEG: screenshot?.jpeg, projectWrite: canWrite && preferredMode == .agent,
                               model: model?.id, effort: effort, queueNext: queueNext ? true : nil,
                               inkPage: screenshot?.id == inkScreenshotID ? draftInkPage : nil)
        draft = ""
        if !queueNext { run = nil }
        beginAttempt()
    }

    private func steer() async {
        guard let remote, let run, run.canSteer == true, let turn = run.turnId,
              screenshot == nil, document == nil, quotedPassage == nil, canSubmitDraft else { return }
        let savedDraft = draft
        let prompt = pendingSteering.flatMap { $0.expectedTurnId == turn && $0.source == savedDraft ? $0 : nil }
            ?? BridgeSteerPrompt(expectedTurnId: turn, source: savedDraft)
        steering = true
        pendingSteering = prompt
        defer { steering = false }
        do {
            try await remote.host.steer(prompt, run: run.id, project: remote.projectID, chat: chatID)
            pendingSteering = nil
            if draft == savedDraft { draft = "" }
            error = nil
            if let snapshot = try? await remote.load(liveControls: true) { conversation = snapshot }
        } catch BridgeError.rejected(409, nil) {
            pendingSteering = nil
            error = "The turn ended before accepting your message. Your draft is still here."
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func addQuote(_ source: String) {
        guard !inkEnabled, pending == nil else { return }
        quotedPassage = [quotedPassage, source].compactMap { $0 }.joined(separator: "\n\n")
    }

    private func addNoteToDraft(_ source: String) {
        guard pending == nil else { return }
        inkEnabled = false
        textTool = false
        addQuote("Notebook note\n" + source)
        composerFocused = true
    }

    private func openDiscussion(_ id: String) {
        clearPassageSelection()
        open(.discussion(id))
    }

    private func clearPassageSelection() {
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
            open(.discussion(child.id))
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func beginAttempt() {
        sending = true
        error = nil
        attempt += 1
    }

    private func stop(_ run: BridgeRun) async {
        guard let remote, !stopping else { return }
        stopping = true
        defer { stopping = false }
        do {
            try await remote.host.stopWriteRun(run.id, project: remote.projectID, chat: remote.chatID)
            if followFailed { followRequest = RunFollow(id: run.id) }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func submit(_ prompt: BridgePrompt, on remote: Remote) async {
        defer { sending = false }
        do {
            let accepted = try await remote.send(prompt)
            try Task.checkCancellation()
            onActivity?()
            guard accepted.requestId == prompt.requestId,
                  (accepted.projectWrite == true) == prompt.projectWrite else { throw BridgeError.invalidResponse }
            pending = nil
            screenshot = nil
            document = nil
            quotedPassage = nil
            submittedDraft = ""
            if prompt.queueNext == true {
                if let snapshot = try? await remote.load(liveControls: hasLiveControls) { conversation = snapshot }
                if followRequest == nil || followFailed {
                    let active = nextActiveRun ?? accepted
                    run = active
                    followFailed = false
                    followRequest = RunFollow(id: active.id)
                }
            } else {
                run = accepted
                followFailed = false
                followRequest = RunFollow(id: accepted.id)
            }
        } catch BridgeError.rejected(let code, let detail) where code == 400 || code == 409 ||
            (prompt.projectWrite && (code == 403 || code == 404)) {
            if !Task.isCancelled {
                draft = submittedDraft
                submittedDraft = ""
                pending = nil
                error = BridgeError.rejected(code, detail).localizedDescription
            }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func refreshRun(_ id: String, on remote: Remote) async throws -> BridgeRun {
        let snapshot = try await remote.load(liveControls: hasLiveControls)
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
            onActivity?()
            if let next = nextActiveRun, next.id != request.id {
                run = next
                followRequest = RunFollow(id: next.id)
            } else {
                followRequest = nil
            }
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
            try await remote.host.streamRun(project: remote.projectID, chat: remote.chatID, run: id,
                                            liveControls: hasLiveControls) { event in
                guard !Task.isCancelled, var snapshot = conversation else { return }
                answer = event.reset ? event.text : answer + event.text
                if let index = snapshot.runs.firstIndex(where: { $0.id == id }) {
                    var updated = event.run
                    updated.questionId = event.questionId
                    snapshot.runs[index] = updated
                }
                if hasLiveControls { snapshot.pendingRequests = event.pendingRequests }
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

private struct RunActivityView: View {
    let run: BridgeRun
    let reconnecting: Bool
    @State private var expanded = false
    @State private var detailsHeight: CGFloat = 140

    private var status: String {
        if reconnecting { return "Run connection interrupted" }
        switch run.status {
        case .queued: return "Queued on Linux"
        case .running: return "Running on Linux"
        case .complete: return "Run complete"
        case .interrupted: return "Run interrupted on Linux"
        case .failed: return "Run failed on Linux"
        }
    }

    var body: some View {
        let steps = run.activity?.steps ?? []
        let summary = run.activity?.summary ?? ""
        let usage = run.activity?.usage
        let hasDetails = !steps.isEmpty || !summary.isEmpty || usage != nil

        if run.status != .complete || hasDetails {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if !run.status.isFinished && !reconnecting {
                        ProgressView().controlSize(.small).accessibilityHidden(true)
                    } else {
                        Image(systemName: run.status == .complete ? "checkmark.circle" : "exclamationmark.circle")
                            .accessibilityHidden(true)
                    }
                    Text(status).fontWeight(.medium)
                    if !expanded, let latest = steps.last ?? (summary.isEmpty ? nil : summary) {
                        Text(latest).lineLimit(1).truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                    if hasDetails {
                        Button {
                            expanded.toggle()
                        } label: {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .frame(minWidth: 36, minHeight: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(expanded ? "Hide run activity" : "Show run activity")
                    }
                }
                .accessibilityIdentifier("live-run-activity")
                if expanded && hasDetails {
                    ScrollView {
                        details(steps: steps, summary: summary, usage: usage)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { detailsHeight = $0 }
                    }
                    .scrollDisabled(detailsHeight <= 140)
                    .frame(height: min(detailsHeight, 140))
                }
                if let error = run.error, run.status == .failed || run.status == .interrupted {
                    Text(error)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
        }
    }

    private func details(steps: [String], summary: String, usage: BridgeRunActivity.Usage?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !summary.isEmpty {
                Text(summary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                Label(step, systemImage: "terminal").fixedSize(horizontal: false, vertical: true)
            }
            if let usage {
                Text("Tokens · \(usage.input.formatted()) in · \(usage.output.formatted()) out · \(usage.reasoning.formatted()) reasoning")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
