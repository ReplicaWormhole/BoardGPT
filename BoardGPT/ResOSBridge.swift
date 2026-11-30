import Foundation

struct BridgeProject: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
}

struct BridgeChat: Decodable, Hashable, Identifiable {
    let id: String
    let title: String
    let parentId: String?
    var lastActivity: Double? = nil

    static func validTitle(_ draft: String) -> String? {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let unsupported = CharacterSet.controlCharacters.union(.newlines)
        guard !title.isEmpty, title.utf16.count <= 120, title.rangeOfCharacter(from: unsupported) == nil else { return nil }
        return title
    }

    static func orderedByActivity(_ chats: [Self]) -> [Self] {
        let parents = Dictionary(chats.map { ($0.id, $0.parentId) }, uniquingKeysWith: { first, _ in first })
        var times: [String: Double] = [:]
        for chat in chats {
            guard let date = chat.lastActivity, date.isFinite else { continue }
            var ancestor: String? = chat.id
            var visited: Set<String> = []
            while let id = ancestor, visited.insert(id).inserted {
                times[id] = max(times[id] ?? -.infinity, date)
                ancestor = parents[id] ?? nil
            }
        }
        return chats.enumerated().sorted { lhs, rhs in
            let a = times[lhs.element.id] ?? -.infinity
            let b = times[rhs.element.id] ?? -.infinity
            return a == b ? lhs.offset < rhs.offset : a > b
        }.map(\.element)
    }
}

struct BridgeRecentAnswer: Decodable, Identifiable {
    let projectId: String
    let projectName: String
    let conversationId: String
    let conversationTitle: String
    let messageId: String
    let finishedAt: Date
    let preview: String

    var id: [String] { [projectId, conversationId, messageId] }
}

struct BridgeFileEntry: Decodable, Identifiable {
    enum Kind: String, Decodable, Identifiable {
        case directory, file

        var id: Self { self }
        var title: String { self == .directory ? "New folder" : "New file" }
    }

    let name: String
    let kind: Kind
    var id: String { name }
}

struct BridgeFileContents: Decodable {
    let text: String
    let revision: String?
}

struct BridgeFileMove: Decodable {
    let path: String
    let revision: String?
}

struct BridgeChatFile: Codable, Hashable, Identifiable {
    let path: String
    var page: Int? = nil
    var line: Int? = nil

    var id: Self { self }
    var link: ProjectFileLink? {
        var components = URLComponents()
        components.path = path
        components.fragment = page.map { "page=\($0)" } ?? line.map { "L\($0)" }
        return components.string.flatMap { ProjectFileLink($0) }
    }
}

struct BridgeConversation: Decodable {
    let id: String
    var title: String
    var messages: [BridgeMessage]
    var runs: [BridgeRun]
    var source: BridgeAnchor?
    var discussions: [BridgeDiscussion]?
    var pendingRequests: BridgePendingRequests?
    var files: [BridgeChatFile]? = nil
    var inkPDFRevision: String? = nil

    static func sample() throws -> Self {
        guard let url = Bundle.main.url(forResource: "BridgeFixture", withExtension: "json") else {
            throw BridgeError.invalidResponse
        }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}

struct BridgeMessage: Codable, Equatable, Identifiable {
    enum Role: String, Codable { case user, assistant }

    let id: String
    let revisionId: String
    let role: Role
    let source: String
    var imageId: String?
    var inkPage: BridgeInkPage? = nil

    static func sample(role: Role, source: String) -> Self {
        let id = UUID().uuidString
        return Self(id: id, revisionId: id, role: role, source: source)
    }
}

struct BridgeSelection: Codable, Hashable {
    let messageId: String
    let revisionId: String
    let startByte: Int
    let endByte: Int
}

struct BridgeAnchor: Codable, Hashable {
    let conversationId: String
    let messageId: String
    let revisionId: String
    let startByte: Int
    let endByte: Int
    let quote: String
}

struct BridgeDiscussion: Codable, Equatable, Identifiable {
    let id: String
    let title: String
    let source: BridgeAnchor
}

struct BridgeRun: Decodable, Identifiable {
    enum Status: String, Decodable {
        case queued, running, complete, interrupted, failed

        var isFinished: Bool {
            switch self {
            case .queued, .running: false
            case .complete, .interrupted, .failed: true
            }
        }
    }

    let id: String
    let requestId: String
    let status: Status
    let error: String?
    let activity: BridgeRunActivity?
    var projectWrite: Bool? = nil
    var canSteer: Bool? = nil
    var turnId: String? = nil
    var steering: [BridgeSteering]? = nil
    var queueNext: Bool? = nil
    var questionId: String? = nil
}

struct BridgeRunActivity: Decodable {
    struct Usage: Decodable {
        let input: Int
        let output: Int
        let reasoning: Int
    }

    let steps: [String]?
    let summary: String?
    let usage: Usage?
}

struct BridgeRunEvent: Decodable {
    let run: BridgeRun
    let questionId: String
    let reset: Bool
    let text: String
    var pendingRequests: BridgePendingRequests?
}

struct BridgeSteering: Decodable, Identifiable {
    let id: String
    let text: String
}

struct BridgePendingRequests: Decodable {
    struct Questions: Decodable, Identifiable {
        struct Question: Decodable, Identifiable {
            struct Option: Decodable {
                let label: String
                let description: String
            }

            let id: String
            let header: String
            let question: String
            let secret: Bool
            let allowOther: Bool
            let options: [Option]
        }

        let id: String
        let jobId: String
        let chatId: String
        let canAnswer: Bool
        let questions: [Question]
    }

    struct Approval: Decodable, Identifiable {
        let id: String
        let jobId: String
        let chatId: String
        let kind: String
        let detail: String?
        let canDecline: Bool
    }

    let questions: [Questions]
    let approvals: [Approval]
}

struct BridgeModel: Decodable, Identifiable {
    let id: String
    let label: String
    let efforts: [String]
    let defaultEffort: String?
    let isDefault: Bool
}

struct BridgePrompt: Encodable {
    private enum CodingKeys: String, CodingKey { case requestId, source, imageJPEG, model, effort, queueNext, inkPage }

    let requestId = UUID().uuidString.lowercased()
    let source: String
    var imageJPEG: Data?
    var projectWrite = false
    var model: String?
    var effort: String?
    var queueNext: Bool?
    var inkPage: BridgeInkPage? = nil
}

struct BridgeInkPage: Codable, Equatable {
    let revision: String
    let page: Int
}

struct BridgeSteerPrompt: Encodable, Equatable {
    let requestId = UUID().uuidString.lowercased()
    let expectedTurnId: String
    let source: String
}

enum BridgeError: LocalizedError {
    case invalidOrigin
    case invalidToken
    case invalidResponse
    case rejected(Int, String?)
    case disconnected

    var errorDescription: String? {
        switch self {
        case .invalidOrigin: "Enter an HTTPS origin, such as https://resos.example.net."
        case .invalidToken: "Enter the device token issued by ResOS."
        case .invalidResponse: "ResOS returned an unexpected bridge response."
        case .rejected(401, _): "ResOS declined the device token. If it was replaced, forget the pairing and connect with the current token."
        case .rejected(502, _), .rejected(503, _), .rejected(504, _): "The ResOS bridge is temporarily unavailable. Check that ResOS is running on Linux and try again."
        case .rejected(let code, let message): message ?? "ResOS returned HTTP \(code)."
        case .disconnected: "Stopped waiting for this run. Refresh its status to continue."
        }
    }

    static func isTemporaryConnectionFailure(_ error: Error) -> Bool {
        if case .rejected(let status, _) = error as? Self {
            return [502, 503, 504].contains(status)
        }
        guard let urlError = error as? URLError else { return false }
        return [.timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet]
            .contains(urlError.code)
    }
}

struct ResOSBridge {
    private let origin: URL
    private let token: String
    private let session: URLSession
    var inkOrigin: String { "\(origin.host ?? ""):\(origin.port ?? 443)" }

    init(origin: String, token: String) throws {
        let input = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: input),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.path.isEmpty || components.path == "/",
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              let url = components.url else {
            throw BridgeError.invalidOrigin
        }

        let credential = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !credential.isEmpty, credential.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw BridgeError.invalidToken
        }
        self.origin = url
        self.token = credential
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    func projects() async throws -> [BridgeProject] {
        try await load(["v1", "projects"])
    }

    func addProject(path: String) async throws -> BridgeProject {
        try await load(["v1", "projects"], body: JSONEncoder().encode(["path": path]))
    }

    func removeProject(_ project: String) async throws {
        struct Removed: Decodable { let id: String }
        let removed: Removed = try await load(["v1", "projects", project, "remove"], body: Data("{}".utf8))
        guard removed.id == project else { throw BridgeError.invalidResponse }
    }

    func chats(project: String) async throws -> [BridgeChat] {
        try await load(["v1", "projects", project, "conversations"])
    }

    func recentAnswers() async throws -> [BridgeRecentAnswer] {
        let (data, _) = try await request(["v1", "recent-answers"])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode([BridgeRecentAnswer].self, from: data)
    }

    func createChat(id: String, project: String) async throws -> BridgeChat {
        try await load(["v1", "projects", project, "conversations"], body: JSONEncoder().encode(["id": id]))
    }

    func linkFile(_ file: BridgeChatFile, in project: String, chat: String) async throws {
        let files: [BridgeChatFile] = try await load(["v1", "projects", project, "conversations", chat, "files"],
                                                    body: JSONEncoder().encode(file))
        guard files.contains(file) else { throw BridgeError.invalidResponse }
    }

    func publishInkPDF(_ pdf: Data, in project: String, chat: String) async throws -> String {
        guard pdf.count <= 32 * 1024 * 1024 else { throw PDFMarkupError.tooLarge }
        struct Revision: Decodable { let revision: String }
        let (data, _) = try await request(["v1", "projects", project, "conversations", chat, "ink-pdf"],
                                          body: pdf, contentType: "application/pdf")
        let result = try JSONDecoder().decode(Revision.self, from: data)
        guard result.revision.utf8.count == 64,
              result.revision.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw BridgeError.invalidResponse
        }
        return result.revision
    }

    func files(project: String, folder: String) async throws -> [BridgeFileEntry] {
        try await load(["v1", "projects", project, "workspace"], relativePath: folder)
    }

    func fileIdentity(project: String, path: String) async throws -> String {
        struct Response: Decodable { let identity: String }
        let response: Response = try await load(["v1", "projects", project, "workspace-file-identity"], relativePath: path)
        return response.identity
    }

    func moveFile(project: String, path: String, to destination: String, identity: String) async throws -> BridgeFileMove {
        let body = try JSONEncoder().encode(["destination": destination, "identity": identity])
        let result: BridgeFileMove = try await load(["v1", "projects", project, "workspace-move"], body: body, relativePath: path)
        guard result.path == destination else { throw BridgeError.invalidResponse }
        return result
    }

    func sharedFolders(in folder: String) async throws -> [BridgeFileEntry] {
        try await load(["v1", "folders"], relativePath: folder)
    }

    func addFolderProject(_ folder: String) async throws -> BridgeProject {
        try await load(["v1", "folders", "project"], body: JSONEncoder().encode(["path": folder]))
    }

    func createEntry(_ name: String, kind: BridgeFileEntry.Kind, in folder: String, project: String?) async throws -> BridgeFileEntry {
        let path = project.map { ["v1", "projects", $0, "workspace"] } ?? ["v1", "folders"]
        let body = try JSONEncoder().encode(["path": folder, "name": name, "kind": kind.rawValue])
        return try await load(path, body: body)
    }

    func file(project: String, path: String) async throws -> BridgeFileContents {
        try await load(["v1", "projects", project, "workspace-file"], relativePath: path)
    }

    func saveFile(project: String, path: String, revision: String, text: String) async throws -> String {
        struct Saved: Decodable { let revision: String }
        let body = try JSONEncoder().encode(["revision": revision, "text": text])
        let result: Saved = try await load(["v1", "projects", project, "workspace-file"],
                                           body: body, relativePath: path)
        return result.revision
    }

    func savePDF(project: String, path: String, data: Data) async throws {
        guard data.count <= PDFMarkupLibrary.maxBytes else { throw PDFMarkupError.tooLarge }
        let (response, _) = try await request(["v1", "projects", project, "workspace-pdf"],
                                               body: data, contentType: "application/pdf", relativePath: path)
        _ = try JSONDecoder().decode(BridgeFileEntry.self, from: response)
    }

    func downloadFile(project: String, path: String) async throws -> Data {
        guard let data = try await downloadWorkspaceFile(project: project, path: path, route: "workspace-download",
                                                          mimeType: "application/octet-stream") else {
            throw BridgeError.invalidResponse
        }
        return data
    }

    func pdf(project: String, path: String, knownRevision: String?) async throws -> Data? {
        try await downloadWorkspaceFile(project: project, path: path, route: "workspace-pdf",
                                        mimeType: "application/pdf", knownRevision: knownRevision)
    }

    private func downloadWorkspaceFile(project: String, path: String, route: String, mimeType: String,
                                       knownRevision: String? = nil) async throws -> Data? {
        var request = try makeRequest(["v1", "projects", project, route], accept: mimeType, relativePath: path)
        if let knownRevision { request.setValue("\"\(knownRevision)\"", forHTTPHeaderField: "If-None-Match") }
        let (url, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: url) }
        guard let http = response as? HTTPURLResponse else { throw BridgeError.invalidResponse }
        if http.statusCode == 304, let knownRevision, http.value(forHTTPHeaderField: "ETag") == "\"\(knownRevision)\"" {
            return nil
        }
        guard http.statusCode == 200 else {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let data = try file.read(upToCount: 4096) ?? Data()
            throw BridgeError.rejected(http.statusCode, (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error)
        }
        guard http.mimeType == mimeType else { throw BridgeError.invalidResponse }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: PDFMarkupLibrary.maxBytes + 1) ?? Data()
        guard data.count <= PDFMarkupLibrary.maxBytes else {
            throw BridgeError.rejected(413, "Files can be up to 32 MiB.")
        }
        return data
    }

    func models(project: String) async throws -> [BridgeModel] {
        struct Catalog: Decodable { let models: [BridgeModel] }
        let catalog: Catalog = try await load(["v1", "projects", project, "models"])
        return catalog.models
    }

    func conversation(project: String, chat: String, liveControls: Bool = false) async throws -> BridgeConversation {
        try await load(["v1", "projects", project, "conversations", chat], liveControls: liveControls)
    }

    func renameChat(_ chat: String, in project: String, title: String) async throws -> BridgeChat {
        struct Rename: Encodable { let title: String }
        let body = try JSONEncoder().encode(Rename(title: title))
        let renamed: BridgeChat = try await load(["v1", "projects", project, "conversations", chat, "rename"], body: body)
        guard renamed.id == chat, !renamed.title.isEmpty else { throw BridgeError.invalidResponse }
        return renamed
    }

    func deleteChat(_ chat: String, in project: String) async throws -> Set<String> {
        struct Deleted: Decodable { let deleted: Set<String> }
        let result: Deleted = try await load(["v1", "projects", project, "conversations", chat, "delete"],
                                             body: Data("{}".utf8))
        guard result.deleted.contains(chat) else { throw BridgeError.invalidResponse }
        return result.deleted
    }

    func features() async throws -> Set<String> {
        do {
            let capabilities: Capabilities = try await load(["v1", "capabilities"])
            return Set(capabilities.features)
        } catch BridgeError.rejected(404, _) {
            return []
        }
    }

    func allowsProjectWriting(_ project: String) async throws -> Bool {
        try await projectFeatures(project).contains("projectWriteRuns")
    }

    func projectFeatures(_ project: String) async throws -> Set<String> {
        let capabilities: Capabilities = try await load(["v1", "projects", project, "capabilities"])
        return Set(capabilities.features)
    }

    func startDiscussion(_ selection: BridgeSelection, project: String, chat: String) async throws -> BridgeConversation {
        let body = try JSONEncoder().encode(selection)
        return try await load(["v1", "projects", project, "conversations", chat, "discussions"], body: body)
    }

    func revision(for anchor: BridgeAnchor, project: String) async throws -> BridgeMessage {
        try await load([
            "v1", "projects", project, "conversations", anchor.conversationId,
            "messages", anchor.messageId, "revisions", anchor.revisionId
        ])
    }

    func send(_ prompt: BridgePrompt, project: String, chat: String) async throws -> BridgeRun {
        let body = try JSONEncoder().encode(prompt)
        let runs = ["v1", "projects", project, "conversations", chat, "runs"]
        return try await load(prompt.projectWrite ? runs + ["write"] : runs, body: body)
    }

    func stopWriteRun(_ run: String, project: String, chat: String) async throws {
        let _: StopResponse = try await load(
            ["v1", "projects", project, "conversations", chat, "runs", run, "stop"], body: Data("{}".utf8)
        )
    }

    func steer(_ prompt: BridgeSteerPrompt, run: String, project: String, chat: String) async throws {
        struct Acknowledgment: Decodable { let status: String }
        let body = try JSONEncoder().encode(prompt)
        let acknowledgment: Acknowledgment = try await load(
            ["v1", "projects", project, "conversations", chat, "runs", run, "steer"], body: body
        )
        guard acknowledgment.status == "accepted" else { throw BridgeError.invalidResponse }
    }

    func respond(to id: String, project: String, chat: String, answers: [String: String]?) async throws {
        struct Response: Encodable {
            let answers: [String: String]?
            func encode(to encoder: any Encoder) throws {
                var container = encoder.singleValueContainer()
                try container.encode(["answers": answers])
            }
        }
        try await respond(to: id, project: project, chat: chat, body: JSONEncoder().encode(Response(answers: answers)))
    }

    func decline(_ id: String, project: String, chat: String) async throws {
        try await respond(to: id, project: project, chat: chat, body: Data(#"{"accept":false}"#.utf8))
    }

    private func respond(to id: String, project: String, chat: String, body: Data) async throws {
        struct Response: Decodable { let answered: Bool }
        let result: Response = try await load(["v1", "projects", project, "conversations", chat, "requests", id], body: body)
        guard result.answered else { throw BridgeError.invalidResponse }
    }

    func streamRun(
        project: String, chat: String, run id: String, liveControls: Bool = false,
        onEvent: @MainActor (BridgeRunEvent) -> Void
    ) async throws {
        let request = try makeRequest(
            ["v1", "projects", project, "conversations", chat, "runs", id, "events"],
            accept: "text/event-stream", liveControls: liveControls
        )
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw BridgeError.invalidResponse }
        guard http.statusCode == 200 else { throw BridgeError.rejected(http.statusCode, nil) }
        guard http.mimeType == "text/event-stream" else { throw BridgeError.invalidResponse }
        let decoder = JSONDecoder()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data: ") else { continue }
            let event = try decoder.decode(BridgeRunEvent.self, from: Data(line.dropFirst(6).utf8))
            guard event.run.id == id else { throw BridgeError.invalidResponse }
            await onEvent(event)
            if event.run.status.isFinished { return }
        }
        throw BridgeError.disconnected
    }

    func image(project: String, chat: String, message: String) async throws -> Data {
        let (data, response) = try await request([
            "v1", "projects", project, "conversations", chat, "messages", message, "image"
        ], accept: "image/jpeg")
        guard response.mimeType == "image/jpeg", data.count <= 2 * 1024 * 1024 else {
            throw BridgeError.invalidResponse
        }
        return data
    }

    private func load<Value: Decodable>(
        _ path: [String], body: Data? = nil, relativePath: String? = nil, liveControls: Bool = false
    ) async throws -> Value {
        let (data, _) = try await request(path, body: body, relativePath: relativePath, liveControls: liveControls)
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private func request(
        _ path: [String], body: Data? = nil, accept: String = "application/json",
        contentType: String = "application/json", relativePath: String? = nil, liveControls: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        let request = try makeRequest(path, body: body, accept: accept, contentType: contentType,
                                      relativePath: relativePath, liveControls: liveControls)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw BridgeError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = try? JSONDecoder().decode(ErrorBody.self, from: data)
            throw BridgeError.rejected(http.statusCode, detail?.error)
        }
        return (data, http)
    }

    private func makeRequest(
        _ path: [String], body: Data? = nil, accept: String,
        contentType: String = "application/json", relativePath: String? = nil, liveControls: Bool = false
    ) throws -> URLRequest {
        guard path.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy(Self.isPathByte) }) else {
            throw BridgeError.invalidResponse
        }
        let endpoint = path.reduce(origin) { $0.appendingPathComponent($1) }
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        var queryItems: [URLQueryItem] = []
        if liveControls { queryItems.append(URLQueryItem(name: "liveControls", value: "1")) }
        if let relativePath { queryItems.append(URLQueryItem(name: "path", value: relativePath)) }
        if !queryItems.isEmpty {
            components?.queryItems = queryItems
            let query = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            components?.percentEncodedQuery = query
        }
        guard let url = components?.url else { throw BridgeError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private static func isPathByte(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
            || byte == 45 || byte == 95
    }

    private struct ErrorBody: Decodable { let error: String }
    private struct StopResponse: Decodable { let stopped: Bool }

    private struct Capabilities: Decodable { let features: [String] }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
