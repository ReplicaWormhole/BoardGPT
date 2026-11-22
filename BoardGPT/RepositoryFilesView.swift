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
        .sheet(item: $preview) { file in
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
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if let text {
                    ScrollView([.horizontal, .vertical]) {
                        Text(verbatim: text)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .padding()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if let error {
                    ContentUnavailableView("Can’t open file", systemImage: "doc", description: Text(error))
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .task {
            do {
                text = try await host.file(project: projectID, path: file.id).text
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
