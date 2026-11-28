import SwiftUI

struct RepositoryFilesView: View {
    @Environment(\.dismiss) private var dismiss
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
                        preview = RepositoryFile(name: entry.name, id: (folders + [entry.name]).joined(separator: "/"))
                    }
                } label: {
                    Label(entry.name, systemImage: entry.kind == .directory ? "folder" : "doc.text")
                        .lineLimit(1)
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
                canCreate = (try? await host.projectFeatures(projectID).contains("workspaceCreate")) == true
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
        .fullScreenCover(item: $preview) { file in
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

private struct RepositoryFile: Identifiable {
    let name: String
    let id: String
}

private struct RepositoryFilePreview: View {
    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let projectID: String
    let file: RepositoryFile

    @State private var text: String?
    @State private var selection: ComposerDocument?
    @State private var error: String?
    @State private var attempt = 0
    @State private var finding = false
    @State private var query = ""
    @State private var match: NSRange?
    @State private var searchMessage: String?
    @State private var chatID = UUID().uuidString.lowercased()
    @State private var openingChat = false
    @State private var chatAttachment: ComposerDocument?
    @State private var showChat = false

    var body: some View {
        NavigationStack {
            Group {
                if let text {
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
                    }
                } else if let error {
                    ContentUnavailableView {
                        Label("Can’t open file", systemImage: "doc")
                    } description: {
                        Text(error)
                    } actions: {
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
                    Button("Done") { dismiss() }.disabled(openingChat)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if text != nil {
                        Button("Find in file", systemImage: "magnifyingglass") { finding.toggle() }
                    }
                    if let selection {
                        Button("Ask about selection", systemImage: "text.bubble") {
                            Task { await ask(about: selection) }
                        }
                        .disabled(openingChat)
                    }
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
        .interactiveDismissDisabled(openingChat)
        .task(id: attempt) {
            error = nil
            do {
                text = try await host.file(project: projectID, path: file.id).text
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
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
        let lastLine = firstLine + excerpt.count { $0.isNewline } - (excerpt.last?.isNewline == true ? 1 : 0)
        let location = firstLine == lastLine ? "line \(firstLine)" : "lines \(firstLine)–\(lastLine)"
        return .selection(excerpt, from: "\(file.id), \(location)")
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
            chatAttachment = excerpt
            showChat = true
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
