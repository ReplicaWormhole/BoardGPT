import PDFKit
import PencilKit
import Testing
import WebKit
@testable import BoardGPT

@MainActor
struct PDFMarkupTests {
    @Test func chatInkMovePreviewsWithoutSavingAndCommitsBeforeReopen() throws {
        let store = ConversationInkStore(namespace: UUID().uuidString, projectID: nil, conversationID: "ink-move")
        let original = stroke()
        try store.save(original)
        let page = ChatPage(webView: WKWebView(), inkStore: store)
        page.frame = CGRect(x: 0, y: 0, width: 760, height: 420)
        page.layoutIfNeeded()
        let canvas = try #require(page.subviews.compactMap { $0 as? PencilInkCanvas }.first)
        canvas.configureSelection(.boxed)
        let undo = try #require(canvas.undoManager)
        undo.groupsByEvent = false

        canvas.beginInkMove(keeping: PKDrawing())
        #expect(canvas.drawing.strokes.isEmpty)
        #expect(try store.load().bounds == original.bounds)
        canvas.clearInkSelection()
        #expect(canvas.drawing.bounds == original.bounds)
        #expect(!undo.canUndo)

        canvas.beginInkMove(keeping: PKDrawing())
        let moved = original.transformed(using: CGAffineTransform(translationX: 50, y: 90))
        undo.beginUndoGrouping()
        canvas.finishInkMove(with: moved)
        undo.endUndoGrouping()
        #expect(canvas.drawing.bounds == moved.bounds)
        #expect(try store.load().bounds == moved.bounds)

        canvas.undoInk()
        #expect(canvas.drawing.bounds == original.bounds)
        #expect(try store.load().bounds == original.bounds)
    }

    @Test func chatPDFIncludesOffscreenTextAndInkWithoutMovingTheReader() async throws {
        let ink = ConversationInkStore(namespace: UUID().uuidString, projectID: nil, conversationID: "export")
        try ink.save(stroke().transformed(using: CGAffineTransform(translationX: 0, y: 1_075)))
        let webView = WKWebView()
        let page = ChatPage(webView: webView, inkStore: ink)
        page.frame = CGRect(x: 0, y: 0, width: 760, height: 420)
        page.layoutIfNeeded()
        webView.loadHTMLString("""
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <body style="margin: 0; height: 1450px">
            <div>First page marker</div>
            <div style="position: absolute; top: 1120px">Second page marker</div>
            </body>
            """, baseURL: nil)
        for _ in 0..<60 where webView.scrollView.contentSize.height < 1_400 {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(webView.scrollView.contentSize.height >= 1_400)
        page.refreshPages()
        webView.scrollView.contentOffset.y = 30
        let initialOffset = webView.scrollView.contentOffset
        let file = try await page.exportPDF(title: "Ink / text")
        defer { ProjectFileTransfer.remove(file) }
        let document = try #require(PDFDocument(url: file))
        #expect(file.lastPathComponent == "Ink - text.pdf")
        #expect(document.pageCount == 2)
        #expect(document.page(at: 0)?.string?.contains("First page marker") == true)
        let second = try #require(document.page(at: 1))
        #expect(second.string?.contains("Second page marker") == true)
        #expect(try redPixels(in: second.thumbnail(of: CGSize(width: 380, height: 540), for: .mediaBox)) > 20)
        #expect(webView.scrollView.contentOffset == initialOffset)
    }

    @Test func savesInkAndChatSeparatelyForEachProjectPDFRevision() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let library = PDFMarkupLibrary(namespace: "test host", projectID: "one", base: base)
        let bytes = fixture()
        let localURL = base.appendingPathComponent("Files copy.pdf")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try bytes.write(to: localURL)
        let imported = try library.importPDF(from: localURL)
        #expect(try Data(contentsOf: library.originalURL(imported)) == bytes)
        let path = "notes/paper + draft.pdf"
        let item = try library.add(bytes, name: "paper.pdf", projectPath: path)
        let ink = stroke()
        try library.save(ink, for: item, page: 2)
        try library.saveNote("Check this derivation", for: item, page: 2)
        var linked = item
        linked.hasChat = true
        linked.lastPage = 2
        try library.save(linked)

        let reopened = PDFMarkupLibrary(namespace: "test host", projectID: "one", base: base)
        #expect(try reopened.add(bytes, name: "paper.pdf", projectPath: path).id == item.id)
        #expect(try reopened.record(item.id)?.lastPage == 2)
        #expect(try reopened.record(item.id)?.chatID == item.chatID)
        #expect(try reopened.record(item.id)?.hasChat == true)
        #expect(try reopened.drawing(for: item, page: 1).strokes.isEmpty)
        #expect(try reopened.drawing(for: item, page: 2).strokes.count == 1)
        #expect(try reopened.note(for: item, page: 2) == "Check this derivation")
        #expect(try reopened.note(for: item, page: 1).isEmpty)
        #expect(try reopened.cachedPDF(at: path)?.id == item.id)
        #expect(try Data(contentsOf: reopened.originalURL(item)) == bytes)
        #expect(try Data(contentsOf: localURL) == bytes)

        let revision = try reopened.add(fixture(rotation: 90), name: "paper.pdf", projectPath: path)
        #expect(revision.id != item.id)
        #expect(try reopened.record(revision.id)?.lastPage == nil)
        #expect(try reopened.drawing(for: revision, page: 2).strokes.isEmpty)
        #expect(try reopened.record(item.id)?.hasChat == true)
        let other = PDFMarkupLibrary(namespace: "test host", projectID: "two", base: base)
        #expect(try other.record(item.id) == nil)
        #expect(throws: PDFMarkupError.self) {
            try reopened.add(Data("broken PDF".utf8), name: "paper.pdf")
        }
        #expect(try reopened.records().count == 3)
    }

    @Test func exportedPDFAndQuestionSnapshotIncludeInkOnlyOnTheDrawnPage() throws {
        let pdf = try MarkupPDF(data: fixture(rotation: 90))
        let page = try pdf.page(2)
        #expect(page.bounds.size == CGSize(width: 300, height: 200))
        let ink = stroke()
        let screenshot = try page.screenshot(with: ink, context: "Page 2 of paper.pdf")
        #expect(screenshot.context == "Page 2 of paper.pdf")
        #expect(screenshot.jpeg.count <= 2 * 1024 * 1024)
        #expect(try redPixels(in: screenshot.preview) > 100)

        let exported = try MarkupPDF(data: pdf.export { number in number == 2 ? ink : PKDrawing() })
        #expect(exported.pageCount == 2)
        #expect(try exported.page(2).bounds == page.bounds)
        #expect(try redPixels(in: exported.page(1).preview()) == 0)
        #expect(try redPixels(in: exported.page(2).preview()) > 100)
        #expect(try redPixels(in: page.preview()) == 0)

        let extracted = try MarkupPDF(data: pdf.export(pages: [2]) { _ in ink })
        #expect(extracted.pageCount == 1)
        #expect(try extracted.page(1).bounds == page.bounds)
        #expect(try redPixels(in: extracted.page(1).preview()) > 100)
        let reordered = try MarkupPDF(data: pdf.export(pages: [2, 1]) { $0 == 2 ? ink : .init() })
        #expect(try reordered.page(1).bounds == page.bounds)
        #expect(try redPixels(in: reordered.page(1).preview()) > 100)
        #expect(try redPixels(in: reordered.page(2).preview()) == 0)
        #expect(throws: PDFMarkupError.self) { try pdf.export(pages: []) { _ in .init() } }
    }

    @Test func croppedAndMovedPDFInkReopensAndExports() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let library = PDFMarkupLibrary(namespace: "test host", projectID: "one", base: base)
        let bytes = fixture()
        let item = try library.add(bytes, name: "paper.pdf")
        let ink = stroke()
        let clipped = try #require(ink.strokes[0].clipped(to: CGRect(x: 20, y: 65, width: 40, height: 60)))
        let edited = PKDrawing(strokes: [clipped]).transformed(using: CGAffineTransform(translationX: 85, y: 30))
        try library.save(edited, for: item, page: 2)

        let reopened = try library.drawing(for: item, page: 2)
        #expect(reopened.strokes.count == 1)
        #expect(reopened.bounds == edited.bounds)
        #expect(reopened.bounds.minX > ink.bounds.maxX)
        let pdf = try MarkupPDF(data: bytes)
        let exported = try MarkupPDF(data: pdf.export { try library.drawing(for: item, page: $0) })
        #expect(try redPixels(in: exported.page(1).preview()) == 0)
        #expect(try redPixels(in: exported.page(2).preview()) > 0)
    }

    private func fixture(rotation: Int = 0) -> Data {
        let size = CGRect(x: 0, y: 0, width: 200, height: 300)
        let data = UIGraphicsPDFRenderer(bounds: size).pdfData { output in
            for _ in 1...2 {
                output.beginPage()
                output.cgContext.setFillColor(UIColor.blue.cgColor)
                output.cgContext.fill(CGRect(x: 20, y: 25, width: 70, height: 40))
            }
        }
        guard rotation != 0, let pdf = PDFDocument(data: data), let page = pdf.page(at: 1) else { return data }
        page.rotation = rotation
        return pdf.dataRepresentation() ?? data
    }

    private func stroke() -> PKDrawing {
        let points = [CGPoint(x: 30, y: 80), CGPoint(x: 90, y: 110)].enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.1, size: CGSize(width: 12, height: 12),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date())
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .red), path: path)])
    }

    private func redPixels(in image: UIImage) throws -> Int {
        let source = try #require(image.cgImage)
        let context = try #require(CGContext(data: nil, width: source.width, height: source.height,
                                            bitsPerComponent: 8, bytesPerRow: source.width * 4,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return stride(from: 0, to: source.width * source.height * 4, by: 4).reduce(into: 0) { count, offset in
            if pixels[offset] > 150 && pixels[offset + 1] < 90 && pixels[offset + 2] < 90 { count += 1 }
        }
    }
}
