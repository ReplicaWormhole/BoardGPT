import Foundation
import PDFKit
import UniformTypeIdentifiers

struct ComposerDocument: Sendable {
    static let promptLimit = 12_000
    private static let excerptLimit = 8_000

    let name: String
    let text: String
    let isExcerpt: Bool

    var context: String {
        "Attached file: \(name)\(isExcerpt ? " (excerpt)" : "")\n\(text)"
    }

    enum Imported: Sendable {
        case image(Data, name: String)
        case document(ComposerDocument)
    }

    enum ImportError: LocalizedError {
        case unsupported, tooLarge, noText

        var errorDescription: String? {
            switch self {
            case .unsupported: "Choose a UTF-8 text file, PDF, or image."
            case .tooLarge: "Choose a file up to 16 MiB."
            case .noText: "This PDF has no readable text in its first 50 pages. Open it in PDF markup to ask about a page image."
            }
        }
    }

    static func read(_ url: URL) throws -> Imported {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        let limit = 16 * 1024 * 1024
        let type = try url.resourceValues(forKeys: [.contentTypeKey]).contentType
            ?? UTType(filenameExtension: url.pathExtension)
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ImportError.tooLarge }
        let name = url.lastPathComponent.components(separatedBy: .controlCharacters).joined(separator: " ")
        if type?.conforms(to: .image) == true { return .image(data, name: name) }
        if type?.conforms(to: .pdf) == true {
            guard let pdf = PDFDocument(data: data), !pdf.isLocked else { throw ImportError.noText }
            var text = ""
            let pageLimit = min(50, pdf.pageCount)
            for index in 0..<pageLimit {
                if let page = pdf.page(at: index)?.string, !page.isEmpty {
                    if !text.isEmpty { text += "\n\n" }
                    text += String(decoding: page.utf16.prefix(excerptLimit + 1), as: UTF16.self)
                    if text.utf16.count > excerptLimit { break }
                }
            }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ImportError.noText }
            return .document(excerpt(name: name, text: text, partial: pageLimit < pdf.pageCount))
        }
        guard let text = String(data: data, encoding: .utf8), !text.contains("\0"),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ImportError.unsupported }
        return .document(excerpt(name: name, text: text, partial: false))
    }

    static func selection(_ text: String, from source: String) -> Self {
        let label = source.components(separatedBy: .controlCharacters).joined(separator: " ")
        return excerpt(name: label, text: text, partial: true)
    }

    private static func excerpt(name: String, text: String, partial: Bool) -> Self {
        Self(name: name, text: String(decoding: text.utf16.prefix(excerptLimit), as: UTF16.self),
             isExcerpt: partial || text.utf16.count > excerptLimit)
    }
}
