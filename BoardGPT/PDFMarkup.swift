import CryptoKit
import PencilKit
import SwiftUI
import UniformTypeIdentifiers

struct PDFMarkup: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var projectPath: String?
    let revision: String?
    var hasChat = false
    var lastPage: Int?

    var chatID: String { id.uuidString.lowercased() }
}

struct PDFMarkupLibrary {
    static let maxBytes = 32 * 1024 * 1024
    let root: URL

    init(namespace: String, projectID: String, base: URL = .applicationSupportDirectory) {
        let scope = "\(namespace.utf8.count):\(namespace)\(projectID)"
        let key = Self.digest(Data(scope.utf8))
        root = base.appendingPathComponent("PDFMarkup-v1", isDirectory: true)
            .appendingPathComponent(key, isDirectory: true)
    }

    func records() throws -> [PDFMarkup] {
        do {
            return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                .compactMap { folder in
                    guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
                    return try record(id)
                }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    func record(_ id: UUID) throws -> PDFMarkup? {
        do {
            let data = try Data(contentsOf: directory(id).appendingPathComponent("document.json"))
            let item = try JSONDecoder().decode(PDFMarkup.self, from: data)
            guard item.id == id else { throw PDFMarkupError.invalid }
            return item
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func importPDF(from url: URL) throws -> PDFMarkup {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: Self.maxBytes + 1) ?? Data()
        return try add(data, name: url.lastPathComponent)
    }

    func add(_ data: Data, name: String, projectPath: String? = nil) throws -> PDFMarkup {
        guard data.count <= Self.maxBytes else { throw PDFMarkupError.tooLarge }
        let revision = projectPath.map { _ in Self.digest(data) }
        if let projectPath, let existing = try records().first(where: {
            $0.projectPath == projectPath && $0.revision == revision
        }) {
            return existing
        }
        _ = try MarkupPDF(data: data)
        let item = PDFMarkup(id: UUID(), name: name, projectPath: projectPath, revision: revision)
        let folder = directory(item.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try data.write(to: originalURL(item), options: Self.writeOptions)
            try save(item)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return item
    }

    func originalURL(_ item: PDFMarkup) -> URL {
        directory(item.id).appendingPathComponent("original.pdf")
    }

    func cachedPDF(at path: String) throws -> PDFMarkup? {
        try records().compactMap { item -> (PDFMarkup, Date)? in
            guard item.projectPath == path, item.revision != nil,
                  let date = try? originalURL(item).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else {
                return nil
            }
            return (item, date)
        }.max { $0.1 < $1.1 }?.0
    }

    func movedPDF(from source: String, to destination: String, revision: String) throws {
        for var item in try records() where item.projectPath == source && item.revision == revision {
            item.projectPath = destination
            item.name = (destination as NSString).lastPathComponent
            try save(item)
        }
    }

    func note(for item: PDFMarkup, page: Int) throws -> String {
        do {
            return try String(contentsOf: directory(item.id).appendingPathComponent("page-\(page).txt"), encoding: .utf8)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return ""
        }
    }

    func saveNote(_ text: String, for item: PDFMarkup, page: Int) throws {
        try Data(text.utf8).write(to: directory(item.id).appendingPathComponent("page-\(page).txt"),
                                 options: Self.writeOptions)
    }

    func save(_ item: PDFMarkup) throws {
        try JSONEncoder().encode(item).write(
            to: directory(item.id).appendingPathComponent("document.json"), options: Self.writeOptions
        )
    }

    func drawing(for item: PDFMarkup, page: Int) throws -> PKDrawing {
        do {
            return try PKDrawing(data: Data(contentsOf: inkURL(item, page: page)))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return PKDrawing()
        }
    }

    func save(_ drawing: PKDrawing, for item: PDFMarkup, page: Int) throws {
        try drawing.dataRepresentation().write(to: inkURL(item, page: page), options: Self.writeOptions)
    }

    private func inkURL(_ item: PDFMarkup, page: Int) -> URL {
        directory(item.id).appendingPathComponent("page-\(page).drawing")
    }

    private func directory(_ id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
    }

    private static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUnlessOpen]

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

enum PDFMarkupError: LocalizedError {
    case invalid, locked, tooLarge

    var errorDescription: String? {
        switch self {
        case .invalid: "Choose a readable PDF with valid page dimensions."
        case .locked: "This PDF is locked. Open an unlocked copy to annotate it."
        case .tooLarge: "BoardGPT can open PDFs up to 32 MiB."
        }
    }
}

struct MarkupPDF {
    let document: CGPDFDocument

    init(data: Data) throws {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider) else { throw PDFMarkupError.invalid }
        try self.init(document: document)
    }

    init(document: CGPDFDocument) throws {
        guard document.isUnlocked else { throw PDFMarkupError.locked }
        guard document.numberOfPages > 0 else { throw PDFMarkupError.invalid }
        self.document = document
    }

    var pageCount: Int { document.numberOfPages }

    func page(_ number: Int) throws -> MarkupPDFPage {
        guard let page = document.page(at: number) else { throw PDFMarkupError.invalid }
        return try MarkupPDFPage(page)
    }

    func export(pages: [Int]? = nil, drawings: (Int) throws -> PKDrawing) throws -> Data {
        let pages = pages ?? Array(1...pageCount)
        guard let first = pages.first, Set(pages).count == pages.count else { throw PDFMarkupError.invalid }
        let renderer = UIGraphicsPDFRenderer(bounds: try page(first).bounds)
        var exportError: Error?
        let data = renderer.pdfData { output in
            do {
                for number in pages {
                    try autoreleasepool {
                        let page = try page(number)
                        let drawing = try drawings(number)
                        output.beginPage(withBounds: page.bounds, pageInfo: [:])
                        page.draw(in: output.cgContext)
                        page.drawInk(drawing, scale: min(2, 2400 / page.longEdge))
                    }
                }
            } catch {
                exportError = error
            }
        }
        if let exportError { throw exportError }
        return data
    }
}

struct MarkupPDFPage {
    let page: CGPDFPage
    let bounds: CGRect

    init(_ page: CGPDFPage) throws {
        self.page = page
        let crop = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
        let size = page.rotationAngle % 180 == 0
            ? crop.size : CGSize(width: crop.height, height: crop.width)
        let longestEdge = max(size.width, size.height)
        let shortestEdge = min(size.width, size.height)
        guard size.width.isFinite, size.height.isFinite,
              shortestEdge >= 1, longestEdge <= 14_400,
              longestEdge / shortestEdge <= 2_000 else { throw PDFMarkupError.invalid }
        bounds = CGRect(origin: .zero, size: size)
    }

    var longEdge: CGFloat { max(bounds.width, bounds.height) }

    func draw(in context: CGContext) {
        context.saveGState()
        context.setFillColor(UIColor.white.cgColor)
        context.fill(bounds)
        context.clip(to: bounds)
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        context.restoreGState()
    }

    func drawInk(_ ink: PKDrawing, scale: CGFloat) {
        guard !ink.strokes.isEmpty else { return }
        ink.image(from: bounds, scale: scale).draw(in: bounds)
    }

    func preview(with ink: PKDrawing = PKDrawing(), region: CGRect? = nil) -> UIImage {
        let area = region.map { $0.intersection(bounds) }.flatMap { $0.isNull || $0.isEmpty ? nil : $0 } ?? bounds
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = min(3, 2000 / max(area.width, area.height))
        return UIGraphicsImageRenderer(size: area.size, format: format).image { output in
            output.cgContext.translateBy(x: -area.minX, y: -area.minY)
            draw(in: output.cgContext)
            drawInk(ink, scale: format.scale)
        }
    }

    func screenshot(with ink: PKDrawing, context: String, region: CGRect? = nil) throws -> Screenshot {
        guard let data = preview(with: ink, region: region).jpegData(compressionQuality: 0.92) else { throw PDFMarkupError.invalid }
        return try Screenshot.prepare(data, context: context)
    }
}

struct AnnotatedPDFExport: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw PDFMarkupError.invalid }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
