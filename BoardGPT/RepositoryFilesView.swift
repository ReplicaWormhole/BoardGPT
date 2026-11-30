import SwiftUI
import UniformTypeIdentifiers

extension EnvironmentValues {
    @Entry var workspaceFileMoved: ((String) -> Void)? = nil
    @Entry var showWorkspaceFile: ((RepositoryFile, Int?, Int?) -> Bool)? = nil
}

struct RepositoryFilesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.showWorkspaceFile) private var showWorkspaceFile
    @Environment(\.workspaceFileMoved) private var workspaceFileMoved
    let host: ResOSBridge
    let projectID: String?
    var canCreateSharedFolder = false
    var onChooseFolder: ((BridgeProject) -> Void)?

    @State private var folders: [String] = []
    @State private var entries: [BridgeFileEntry]?
    @State private var error: String?
    @State private var preview: RepositoryFile?
    @State private var newEntry: BridgeFileEntry.Kind?
    @State private var canCreate = false
    @State private var canMove = false
    @State private var fileMove: FileMoveSheet.Source?
    @State private var moveNotice: String?
    @State private var choosing = false

    private var path: String { folders.joined(separator: "/") }

    var body: some View {
        List {
            if !folders.isEmpty {
                Button {
                    folders.removeLast()
                } label: {
                    Label(folders.joined(separator: "/"), systemImage: "chevron.up")
                }
            }
            ForEach(entries ?? []) { entry in
                Button {
                    if entry.kind == .directory {
                        folders.append(entry.name)
                    } else {
                        guard projectID != nil else { return }
                        let sourceName = entry.name as NSString
                        let compiled = sourceName.pathExtension.lowercased() == "tex" ? entries?.first {
                            let candidate = $0.name as NSString
                            return $0.kind == .file && candidate.pathExtension.lowercased() == "pdf"
                                && candidate.deletingPathExtension == sourceName.deletingPathExtension
                        } : nil
                        let file = RepositoryFile(name: entry.name, id: (folders + [entry.name]).joined(separator: "/"),
                                                  compiledPDF: compiled.map { (folders + [$0.name]).joined(separator: "/") })
                        if showWorkspaceFile?(file, nil, nil) != true { preview = file }
                    }
                } label: {
                    Label(entry.name, systemImage: entry.kind == .directory ? "folder" : "doc.text")
                        .lineLimit(1)
                }
                .contextMenu {
                    if canMove, entry.kind == .file {
                        let source = (folders + [entry.name]).joined(separator: "/")
                        Button("Rename", systemImage: "pencil") {
                            fileMove = .init(path: source, folders: folders, rename: true)
                        }
                        Button("Move", systemImage: "folder") {
                            fileMove = .init(path: source, folders: folders, rename: false)
                        }
                    }
                }
            }
            if let error {
                Text(error).foregroundStyle(.secondary)
                Button("Retry") { Task { await load() } }
            } else if entries == nil {
                ProgressView()
            } else if entries?.isEmpty == true {
                Text("No files").foregroundStyle(.secondary)
            }
        }
        .disabled(choosing)
        .task(id: folders) { await load() }
        .task {
            if let projectID {
                if let features = try? await host.projectFeatures(projectID) {
                    canCreate = features.contains("workspaceCreate")
                    canMove = features.contains("workspaceMove")
                }
            } else {
                canCreate = canCreateSharedFolder
            }
        }
        .refreshable { await load() }
        .toolbar {
            if canCreate {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("New folder", systemImage: "folder.badge.plus") { newEntry = .directory }
                        if projectID != nil {
                            Button("New file", systemImage: "doc.badge.plus") { newEntry = .file }
                        }
                    } label: {
                        Label("Create entry", systemImage: "plus")
                    }
                    .disabled(entries == nil || choosing)
                }
            }
            if onChooseFolder != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(choosing)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if onChooseFolder != nil, !path.isEmpty {
                Button(choosing ? "Linking…" : "Use this folder") { Task { await chooseFolder() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(choosing || entries == nil)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(.regularMaterial)
            }
        }
        .interactiveDismissDisabled(choosing)
        .sheet(item: $newEntry) { kind in
            CreateWorkspaceEntryView(host: host, projectID: projectID, folder: path, kind: kind) { entry in
                if entry.kind == .directory {
                    folders.append(entry.name)
                } else {
                    Task { await load() }
                }
            }
        }
        .sheet(item: $fileMove) { source in
            if let projectID {
                FileMoveSheet(host: host, projectID: projectID, source: source) { result in
                    workspaceFileMoved?(source.path)
                    if let revision = result.revision {
                        do {
                            let library = PDFMarkupLibrary(namespace: host.inkOrigin, projectID: projectID)
                            try library.movedPDF(from: source.path, to: result.path, revision: revision)
                        } catch {
                            moveNotice = "The file moved, but BoardGPT couldn’t update its saved PDF link."
                        }
                    }
                    Task { await load() }
                }
            }
        }
        .alert("File moved", isPresented: Binding(
            get: { moveNotice != nil }, set: { if !$0 { moveNotice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(moveNotice ?? "")
        }
        .fullScreenCover(item: $preview, onDismiss: { Task { await load() } }) { file in
            if let projectID {
                if (file.name as NSString).pathExtension.lowercased() == "pdf" {
                    ProjectPDFPreview(host: host, projectID: projectID, path: file.id, name: file.name)
                } else {
                    RepositoryFilePreview(host: host, projectID: projectID, file: file)
                }
            }
        }
    }

    private func load() async {
        let folder = path
        entries = nil
        error = nil
        do {
            let result: [BridgeFileEntry]
            if let projectID {
                result = try await host.files(project: projectID, folder: folder)
            } else {
                result = try await host.sharedFolders(in: folder)
            }
            if !Task.isCancelled, folder == path { entries = result }
        } catch {
            if !Task.isCancelled, folder == path { self.error = error.localizedDescription }
        }
    }

    private func chooseFolder() async {
        guard let onChooseFolder, !choosing, !path.isEmpty else { return }
        choosing = true
        error = nil
        defer { choosing = false }
        do {
            let project = try await host.addFolderProject(path)
            dismiss()
            onChooseFolder(project)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct FileMoveSheet: View {
    struct Source: Identifiable {
        let path: String
        let folders: [String]
        let rename: Bool
        var id: String { path }
    }

    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let projectID: String
    let source: Source
    let onMove: (BridgeFileMove) -> Void

    @State private var folders: [String]
    @State private var name: String
    @State private var identity: String?
    @State private var directories: [BridgeFileEntry]?
    @State private var working = false
    @State private var error: String?

    init(host: ResOSBridge, projectID: String, source: Source, onMove: @escaping (BridgeFileMove) -> Void) {
        self.host = host
        self.projectID = projectID
        self.source = source
        self.onMove = onMove
        _folders = State(initialValue: source.folders)
        _name = State(initialValue: (source.path as NSString).lastPathComponent)
    }

    private var destination: String { (folders + [name]).joined(separator: "/") }
    private var validName: Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
            && name.rangeOfCharacter(from: .controlCharacters) == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if source.rename {
                    TextField("File name", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    if !folders.isEmpty {
                        Button("Parent folder", systemImage: "chevron.up") { folders.removeLast() }
                    }
                    ForEach(directories ?? []) { directory in
                        Button(directory.name, systemImage: "folder") { folders.append(directory.name) }
                    }
                    if directories == nil && error == nil { ProgressView() }
                }
                LabeledContent("Destination", value: destination)
                if let error { Text(error).foregroundStyle(.secondary) }
            }
            .disabled(working)
            .navigationTitle(source.rename ? "Rename file" : "Move file")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(working) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(source.rename ? "Rename" : "Move") { Task { await move() } }
                        .disabled(!validName || destination == source.path || identity == nil || working)
                }
            }
            .task {
                do { identity = try await host.fileIdentity(project: projectID, path: source.path) }
                catch { self.error = error.localizedDescription }
            }
            .task(id: folders) {
                guard !source.rename else { return }
                directories = nil
                do {
                    let entries = try await host.files(project: projectID, folder: folders.joined(separator: "/"))
                    try Task.checkCancellation()
                    directories = entries.filter { $0.kind == .directory }
                } catch {
                    if !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
        }
        .interactiveDismissDisabled(working)
    }

    private func move() async {
        guard let identity, validName, !working else { return }
        working = true
        defer { working = false }
        do {
            let result = try await host.moveFile(project: projectID, path: source.path, to: destination, identity: identity)
            onMove(result)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct CreateWorkspaceEntryView: View {
    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let projectID: String?
    let folder: String
    let kind: BridgeFileEntry.Kind
    let onCreate: (BridgeFileEntry) -> Void

    @State private var name = ""
    @State private var saving = false
    @State private var error: String?

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(saving)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(kind.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Creating…" : "Create") { Task { await create() } }
                        .disabled(saving || cleanName.isEmpty)
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func create() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            let entry = try await host.createEntry(cleanName, kind: kind, in: folder, project: projectID)
            dismiss()
            onCreate(entry)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct RepositoryFile: Identifiable {
    let name: String
    let id: String
    let compiledPDF: String?

    var fileExtension: String { (name as NSString).pathExtension.lowercased() }
    var isMarkdown: Bool { ["md", "markdown", "mdown"].contains(fileExtension) }
    var isImage: Bool { UTType(filenameExtension: fileExtension)?.conforms(to: .image) == true }
}

struct ProjectFileLink: Identifiable {
    let id: String
    let path: String
    let page: Int?
    let line: Int?

    var name: String { (path as NSString).lastPathComponent }

    init?(_ target: String) {
        guard target.utf8.count <= 4096, let url = URLComponents(string: target),
              url.scheme == nil, url.host == nil, url.query == nil,
              !url.path.hasPrefix("/"), !url.path.contains("\\"),
              url.path.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let path = url.path.hasPrefix("./") ? String(url.path.dropFirst(2)) : url.path
        guard !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: {
            $0.isEmpty || $0.hasPrefix(".")
        }) else { return nil }
        id = target
        self.path = path
        let fragment = url.fragment ?? ""
        page = fragment.hasPrefix("page=") ? Int(fragment.dropFirst(5)).flatMap { $0 > 0 ? $0 : nil } : nil
        line = fragment.hasPrefix("L") ? Int(fragment.dropFirst().split(separator: "-").first ?? "").flatMap {
            $0 > 0 ? $0 : nil
        } : nil
    }
}

struct RepositoryFilePreview: View {
    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let projectID: String
    let file: RepositoryFile
    var initialLine: Int?
    var close: (() -> Void)?

    @State private var text: String?
    @State private var revision: String?
    @State private var rendered = false
    @State private var showCompiled = false
    @State private var canDownload = false
    @State private var canEdit = false
    @State private var image: UIImage?
    @State private var transfer: ProjectFileTransfer?
    @State private var openIn: URL?
    @State private var downloading = false
    @State private var draft: String?
    @State private var saving = false
    @State private var confirmDiscard = false
    @State private var conflict = false
    @State private var latest: BridgeFileContents?
    @State private var showLatest = false
    @State private var operationError: String?
    @State private var selection: ComposerDocument?
    @State private var selectionLine: Int?
    @State private var error: String?
    @State private var attempt = 0
    @State private var finding = false
    @State private var query = ""
    @State private var match: NSRange?
    @State private var searchMessage: String?
    @State private var chatID = UUID().uuidString.lowercased()
    @State private var openingChat = false
    @State private var canLinkChatFile = false
    @State private var choosingChat = false
    @State private var chatAttachment: ComposerDocument?
    @State private var showChat = false

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ProjectImagePreview(image: image)
                } else if draft != nil {
                    VStack(spacing: 0) {
                        if conflict {
                            Button("Review Linux version", systemImage: "arrow.clockwise") {
                                Task { await reviewLatest() }
                            }
                            .padding()
                            .accessibilityHint("Your draft is still open.")
                        }
                        TextEditor(text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
                            .font(.body.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .padding(8)
                            .accessibilityIdentifier("project-text-draft")
                            .disabled(saving)
                    }
                } else if let text, rendered {
                    ProjectMarkdownPreview(text: text)
                } else if let text {
                    VStack(spacing: 0) {
                        if finding {
                            HStack {
                                TextField("Find in file", text: $query)
                                    .textFieldStyle(.roundedBorder)
                                    .submitLabel(.search)
                                    .onSubmit(find)
                                    .onChange(of: query) {
                                        match = nil
                                        searchMessage = nil
                                    }
                                Button("Find next", action: find).disabled(query.isEmpty)
                            }
                            .padding()
                            if let searchMessage {
                                Text(searchMessage).foregroundStyle(.secondary)
                            }
                        }
                        ProjectSourceReader(text: text, match: match) { range in
                            selection = excerpt(in: text, range: range)
                        }
                        .id(revision)
                    }
                } else if let error {
                    ContentUnavailableView {
                        Label(canDownload ? "File preview unavailable" : "Can’t open file", systemImage: "doc")
                    } description: {
                        Text(error)
                    } actions: {
                        if canDownload {
                            Button("Share", systemImage: "square.and.arrow.up") { Task { await prepareTransfer(forOpening: false) } }
                                .disabled(downloading)
                            Button("Open In", systemImage: "arrow.up.forward.app") { Task { await prepareTransfer(forOpening: true) } }
                                .disabled(downloading)
                        }
                        Button("Retry") { attempt += 1 }
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if draft != nil {
                        Button("Cancel") {
                            if draft == text { draft = nil }
                            else { confirmDiscard = true }
                        }
                        .disabled(saving)
                    } else {
                        Button("Done") {
                            if let close { close() } else { dismiss() }
                        }
                        .disabled(openingChat || downloading)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if draft != nil {
                        Button(saving ? "Saving…" : "Save") { Task { await save() } }
                            .disabled(saving || conflict || draft == text)
                    } else {
                        if file.isMarkdown, text != nil {
                            Button(rendered ? "Source" : "Preview", systemImage: rendered ? "chevron.left.forwardslash.chevron.right" : "doc.richtext") {
                                selection = nil
                                rendered.toggle()
                            }
                        }
                        if file.compiledPDF != nil {
                            Button("Open compiled PDF", systemImage: "doc.richtext") { showCompiled = true }
                        }
                        if text != nil, !rendered {
                            Button("Find in file", systemImage: "magnifyingglass") { finding.toggle() }
                        }
                        if canLinkChatFile, let text {
                            Menu("Discuss file", systemImage: "bubble.left") {
                                Button("Discuss file", systemImage: "plus.bubble") {
                                    Task { await ask(about: .selection(text, from: file.id)) }
                                }
                                Button("Add to existing chat", systemImage: "link") { choosingChat = true }
                            }
                            .disabled(openingChat)
                        }
                        if let selection, !rendered {
                            Button("Ask about selection", systemImage: "text.bubble") {
                                Task { await ask(about: selection) }
                            }
                            .disabled(openingChat)
                        }
                        if (canDownload && (image != nil || text != nil)) || (canEdit && revision != nil) {
                            Menu("File actions", systemImage: "ellipsis.circle") {
                                if canEdit, revision != nil, let text {
                                    Button("Edit", systemImage: "pencil") { draft = text }
                                }
                                if canDownload, image != nil || text != nil {
                                    Button("Share", systemImage: "square.and.arrow.up") {
                                        Task { await prepareTransfer(forOpening: false) }
                                    }
                                    Button("Open In", systemImage: "arrow.up.forward.app") {
                                        Task { await prepareTransfer(forOpening: true) }
                                    }
                                }
                            }
                            .disabled(downloading)
                        }
                    }
                }
            }
            .background(ProjectOpenIn(file: $openIn) {
                operationError = "No installed app can open this file. Try Share to save a copy."
            })
            .fullScreenCover(isPresented: $showCompiled) {
                if let path = file.compiledPDF {
                    ProjectPDFPreview(host: host, projectID: projectID, path: path, name: (path as NSString).lastPathComponent)
                }
            }
            .sheet(item: $transfer) { ProjectActivitySheet(file: $0.url) }
            .sheet(isPresented: $showLatest) {
                NavigationStack {
                    if let latest {
                        ProjectSourceReader(text: latest.text, match: nil, onSelection: { _ in })
                            .navigationTitle("Linux version")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Back to Draft") { showLatest = false }
                                }
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Use This Revision") {
                                        text = latest.text
                                        revision = latest.revision
                                        conflict = false
                                        showLatest = false
                                    }
                                    .disabled(latest.revision == nil)
                                }
                            }
                            .safeAreaInset(edge: .top) {
                                Text("Review this version before merging changes into your draft. Saving replaces this revision.")
                                    .font(.footnote)
                                    .padding()
                            }
                    }
                }
            }
            .confirmationDialog("Discard this draft?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard Draft", role: .destructive) {
                    if conflict { attempt += 1 }
                    draft = nil
                    conflict = false
                }
                Button("Keep Editing", role: .cancel) {}
            }
            .alert("File action failed", isPresented: Binding(
                get: { operationError != nil }, set: { if !$0 { operationError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(operationError ?? "")
            }
            .sheet(isPresented: $choosingChat, onDismiss: {
                if chatAttachment != nil { showChat = true }
            }) {
                FileChatPicker(host: host, projectID: projectID, file: chatReference) { chat in
                    chatID = chat.id
                    chatAttachment = selection ?? .selection(text ?? "", from: file.id)
                    choosingChat = false
                }
            }
            .onChange(of: showChat) { _, shown in
                if !shown {
                    chatAttachment = nil
                    chatID = UUID().uuidString.lowercased()
                }
            }
            .navigationDestination(isPresented: $showChat) {
                ConversationView(host: host, projectID: projectID, chatID: chatID, initialDocument: chatAttachment)
            }
            .alert("Can’t ask about selection", isPresented: Binding(
                get: { text != nil && error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
        .interactiveDismissDisabled(openingChat || draft != nil)
        .task {
            canEdit = (try? await host.projectFeatures(projectID).contains("workspaceEdit")) == true
        }
        .task(id: attempt) { await load() }
        .task { canLinkChatFile = (try? await host.features().contains("chatFiles")) == true }
    }

    private func load() async {
        error = nil
        if !canDownload {
            canDownload = (try? await host.features().contains("workspaceDownload")) == true
        }
        do {
            if file.isImage, canDownload {
                let data = try await host.downloadFile(project: projectID, path: file.id)
                try Task.checkCancellation()
                image = try await Task.detached(priority: .userInitiated) {
                    try ProjectImagePreview.decode(data)
                }.value
            } else {
                let contents = try await host.file(project: projectID, path: file.id)
                try Task.checkCancellation()
                text = contents.text
                revision = contents.revision
                if let initialLine {
                    let source = contents.text as NSString
                    var offset = 0
                    for _ in 1..<initialLine {
                        guard offset < source.length else { break }
                        offset = NSMaxRange(source.lineRange(for: NSRange(location: offset, length: 0)))
                    }
                    if offset < source.length { match = source.lineRange(for: NSRange(location: offset, length: 0)) }
                }
            }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func prepareTransfer(forOpening: Bool) async {
        guard !downloading else { return }
        downloading = true
        defer { downloading = false }
        do {
            let data = try await host.downloadFile(project: projectID, path: file.id)
            try Task.checkCancellation()
            let url = try ProjectFileTransfer.stage(data, name: file.name)
            if forOpening { openIn = url }
            else { transfer = ProjectFileTransfer(url: url) }
        } catch {
            operationError = error.localizedDescription
        }
    }

    private func save() async {
        guard let draft, let revision, !saving, !conflict else { return }
        saving = true
        defer { saving = false }
        do {
            self.revision = try await host.saveFile(project: projectID, path: file.id, revision: revision, text: draft)
            text = draft
            self.draft = nil
            selection = nil
            match = nil
            searchMessage = nil
        } catch BridgeError.rejected(409, _) {
            conflict = true
        } catch {
            operationError = error.localizedDescription
        }
    }

    private func reviewLatest() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            latest = try await host.file(project: projectID, path: file.id)
            showLatest = true
        } catch {
            operationError = error.localizedDescription
        }
    }

    private func find() {
        guard let text, !query.isEmpty else { return }
        let source = text as NSString
        let start = match.map(NSMaxRange) ?? 0
        let result = source.range(of: query, options: [.caseInsensitive],
                                  range: NSRange(location: start, length: source.length - start))
        let wrapped = result.location == NSNotFound ? source.range(of: query, options: [.caseInsensitive]) : result
        searchMessage = wrapped.location == NSNotFound ? "No matches" : nil
        match = wrapped.location == NSNotFound ? nil : wrapped
    }

    private func excerpt(in text: String, range: NSRange) -> ComposerDocument? {
        guard range.length > 0, let selected = Range(range, in: text) else { return nil }
        let excerpt = String(text[selected])
        guard !excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let firstLine = text[..<selected.lowerBound].count { $0.isNewline } + 1
        selectionLine = firstLine
        let lastLine = firstLine + excerpt.count { $0.isNewline } - (excerpt.last?.isNewline == true ? 1 : 0)
        let location = firstLine == lastLine ? "line \(firstLine)" : "lines \(firstLine)–\(lastLine)"
        return .selection(excerpt, from: "\(file.id), \(location)")
    }

    private var chatReference: BridgeChatFile {
        BridgeChatFile(path: file.id, line: selection == nil ? initialLine : selectionLine)
    }

    private func ask(about excerpt: ComposerDocument) async {
        guard !openingChat else { return }
        openingChat = true
        defer { openingChat = false }
        do {
            guard try await host.features().contains("createChat") else {
                error = "This ResOS connection doesn’t support creating a chat."
                return
            }
            let chat = try await host.createChat(id: chatID, project: projectID)
            guard chat.id == chatID else { throw BridgeError.invalidResponse }
            if canLinkChatFile { try await host.linkFile(chatReference, in: projectID, chat: chatID) }
            chatAttachment = excerpt
            showChat = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct FileChatPicker: View {
    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let projectID: String
    let file: BridgeChatFile
    let onLink: (BridgeChat) -> Void

    @State private var chats: [BridgeChat]?
    @State private var linking = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List(chats ?? []) { chat in
                Button(chat.title) { Task { await link(chat) } }
                    .disabled(linking)
            }
            .overlay {
                if chats?.isEmpty == true {
                    ContentUnavailableView("No chats in this project", systemImage: "bubble.left")
                } else if chats == nil && error == nil {
                    ProgressView()
                }
            }
            .navigationTitle("Add to existing chat")
            .toolbar { Button("Cancel") { dismiss() }.disabled(linking) }
            .alert("Can’t link file", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) { if chats == nil { dismiss() } }
            } message: {
                Text(error ?? "")
            }
            .task {
                do { chats = BridgeChat.orderedByActivity(try await host.chats(project: projectID)) }
                catch { self.error = error.localizedDescription }
            }
        }
        .interactiveDismissDisabled(linking)
    }

    private func link(_ chat: BridgeChat) async {
        guard !linking else { return }
        linking = true
        defer { linking = false }
        do {
            try await host.linkFile(file, in: projectID, chat: chat.id)
            onLink(chat)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ProjectSourceReader: UIViewRepresentable {
    let text: String
    let match: NSRange?
    let onSelection: (NSRange) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelection: onSelection) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.font = .monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular)
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        view.text = text
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelection = onSelection
        if coordinator.match != match {
            coordinator.match = match
            if let match {
                view.selectedRange = match
                view.scrollRangeToVisible(match)
                Task { @MainActor in
                    if coordinator.match == match { coordinator.onSelection(match) }
                }
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var onSelection: (NSRange) -> Void
        var match: NSRange?

        init(onSelection: @escaping (NSRange) -> Void) { self.onSelection = onSelection }

        func textViewDidChangeSelection(_ textView: UITextView) {
            Task { @MainActor [weak self, weak textView] in
                if let textView { self?.onSelection(textView.selectedRange) }
            }
        }
    }
}
