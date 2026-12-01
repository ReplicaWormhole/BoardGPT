import PDFKit
import PencilKit
import SwiftUI
import UniformTypeIdentifiers

struct WorkspacePDFsView: View {
    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let projectID: String
    let library: PDFMarkupLibrary

    @State private var items: [PDFMarkup] = []
    @State private var importing = false
    @State private var selected: PDFMarkup?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List(items) { item in
                NavigationLink {
                    PDFMarkupView(host: host, projectID: projectID, library: library, item: item)
                } label: {
                    Label(item.name, systemImage: "doc.richtext")
                }
            }
            .overlay {
                if items.isEmpty && error == nil {
                    ContentUnavailableView("No PDFs", systemImage: "doc.richtext",
                                           description: Text("Import a PDF from Files or open one from the project file browser."))
                }
            }
            .navigationTitle("PDF Library")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Import PDF", systemImage: "plus") { importing = true }
                }
            }
            .navigationDestination(item: $selected) { item in
                PDFMarkupView(host: host, projectID: projectID, library: library, item: item)
            }
            .task { reload() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
                do {
                    let item = try library.importPDF(from: result.get())
                    reload()
                    selected = item
                } catch {
                    self.error = error.localizedDescription
                }
            }
            .alert("Can’t open PDFs", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
    }

    private func reload() {
        do { items = try library.records() }
        catch { self.error = error.localizedDescription }
    }
}

struct ProjectPDFPreview: View {
    @Environment(\.dismiss) private var dismiss
    let host: ResOSBridge
    let projectID: String
    let path: String
    let name: String
    var initialPage: Int?
    var close: (() -> Void)?

    @State private var item: PDFMarkup?
    @State private var error: String?
    @State private var attempt = 0

    private var library: PDFMarkupLibrary { .init(namespace: host.inkOrigin, projectID: projectID) }

    var body: some View {
        NavigationStack {
            Group {
                if let item {
                    PDFMarkupView(host: host, projectID: projectID, library: library, item: item,
                                  initialPage: initialPage, close: closePreview)
                } else if let error {
                    ContentUnavailableView {
                        Label("Can’t open PDF", systemImage: "doc")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Retry") { errorRetry() }
                    }
                } else {
                    ProgressView("Opening PDF")
                }
            }
            .toolbar {
                if item == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Done", action: closePreview) }
                }
            }
        }
        .task(id: attempt) {
            do {
                let library = self.library
                let cached = try await Task.detached(priority: .userInitiated) { try library.cachedPDF(at: path) }.value
                let data = try await host.pdf(project: projectID, path: path, knownRevision: cached?.revision)
                try Task.checkCancellation()
                if let data {
                    item = try await Task.detached(priority: .userInitiated) {
                        try library.add(data, name: name, projectPath: path)
                    }.value
                } else {
                    item = cached
                }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func errorRetry() {
        error = nil
        attempt += 1
    }

    private func closePreview() {
        if let close { close() } else { dismiss() }
    }
}

struct PDFMarkupView: View {
    let host: ResOSBridge
    let projectID: String
    let library: PDFMarkupLibrary
    let item: PDFMarkup
    var initialPage: Int? = nil
    var close: (() -> Void)?
    var attachToOpenChat: ((Screenshot) -> Void)?
    var attachSelectionToOpenChat: ((ComposerDocument) -> Void)?
    var insideLinkedChat = false

    @AppStorage("chatInkTool") private var tool = ChatInkTool.pen
    @AppStorage("chatInkSelectionMode") private var selectionMode = ChatSelectionMode.boxed
    @AppStorage("chatLastDrawingTool") private var lastDrawingTool = ChatInkTool.pen
    @AppStorage("chatInkTip") private var tip = ChatInkTip.variable
    @AppStorage("chatInkSize") private var size = ChatInkSize.medium
    @AppStorage("chatInkOpacity") private var opacity = 1.0
    @AppStorage("chatEraserMode") private var eraserMode = ChatEraserMode.whole
    @AppStorage("chatEraserSize") private var eraserSize = ChatEraserSize.medium
    @AppStorage("chatInkColor") private var color = ChatInkStyle.automaticColor
    @State private var fingerInk = false
    @State private var drawingEnabled = false
    @State private var readerDocument: PDFDocument?
    @State private var selection: ComposerDocument?
    @State private var selectedMatch: PDFSelection?
    @State private var showingPages = false
    @State private var showingSearch = false
    @State private var showingNote = false
    @State private var noteDraft = ""
    @State private var noteError: String?
    @State private var selectionAttachment: ComposerDocument?
    @State private var undoRequest = UUID()
    @State private var canUndo = false
    @State private var pdf: MarkupPDF?
    @State private var pageNumber = 1
    @State private var page: MarkupPDFPage?
    @State private var drawing = PKDrawing()
    @State private var failedSave = false
    @State private var error: String?
    @State private var openingChat = false
    @State private var attachment: Screenshot?
    @State private var hasChat = false
    @State private var showChat = false
    @State private var openedChatID: String?
    @State private var canLinkChatFile = false
    @State private var choosingChat = false
    @State private var export: AnnotatedPDFExport?
    @State private var exporting = false
    @State private var canSaveProjectPDF = false
    @State private var savingProjectPDF = false
    @State private var savedProjectPath: String?

    var body: some View {
        Group {
            if !drawingEnabled, let readerDocument, page != nil {
                PDFReadingView(document: readerDocument, library: library, item: item,
                               pageNumber: pageNumber, match: selectedMatch,
                               onPage: { number in
                                   if !drawingEnabled, number != pageNumber { selectPage(number) }
                               },
                               onSelection: { selection = $0 })
            } else if let page {
                let displayedPage = pageNumber
                let pageInkColor = color == ChatInkStyle.automaticColor ? 0x000000 : color
                PDFDrawingPage(
                    page: page, drawing: drawing,
                    style: ChatInkStyle(tool: tool, tip: tip, size: size, color: pageInkColor, opacity: opacity,
                                         eraserMode: eraserMode, eraserSize: eraserSize, selectionMode: selectionMode),
                    enabled: drawingEnabled, fingerInk: fingerInk, undoRequest: undoRequest,
                    onPencilTap: { tool = tool == .eraser ? lastDrawingTool : .eraser },
                    onDrawing: { updated in
                        guard pageNumber == displayedPage else { return }
                        drawing = updated
                        saveDrawing()
                    },
                    onUndoAvailability: { canUndo = $0 }
                )
                .id(pageNumber)
                .overlay {
                    if drawingEnabled {
                        ChatInkToolbar(tool: $tool, tip: $tip, size: $size, color: $color, opacity: $opacity,
                                       fingerInk: $fingerInk, eraserMode: $eraserMode, eraserSize: $eraserSize,
                                       selectionMode: $selectionMode,
                                       canUndo: canUndo, onUndo: { undoRequest = UUID() }, automaticInkColor: .black)
                    }
                }
            } else if error == nil {
                ProgressView()
            } else {
                ContentUnavailableView("Can’t open PDF", systemImage: "doc", description: Text(error ?? ""))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let close {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: close).disabled(failedSave || openingChat)
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Toggle(isOn: $drawingEnabled) { Label("Draw", systemImage: "pencil.tip") }
                    .toggleStyle(.button)
                    .disabled(page == nil)
                if !drawingEnabled {
                    Button("Pages", systemImage: "square.grid.2x2") { showingPages = true }
                        .disabled(readerDocument == nil)
                    Button("Find in PDF", systemImage: "magnifyingglass") { showingSearch = true }
                        .disabled(readerDocument == nil)
                }
                if let selection, !drawingEnabled, !insideLinkedChat || attachSelectionToOpenChat != nil {
                    Button("Ask about selection", systemImage: "text.bubble") {
                        Task { await openChat(includingPage: false, selection: selection) }
                    }
                    .disabled(openingChat || failedSave)
                }
                if !insideLinkedChat || attachToOpenChat != nil {
                    Button("Ask about this page", systemImage: "bubble.left") {
                        Task { await openChat(includingPage: true) }
                    }
                    .disabled(page == nil || openingChat || failedSave)
                }
                Menu("PDF actions", systemImage: "ellipsis.circle") {
                    if !insideLinkedChat {
                        Button(hasChat ? "Open linked chat" : "Discuss document", systemImage: "link") {
                            Task { await openChat(includingPage: false) }
                        }
                        .disabled(page == nil || openingChat || failedSave)
                    }
                    if canLinkChatFile, item.projectPath != nil {
                        Button("Add to existing chat", systemImage: "link") { choosingChat = true }
                    }
                    Button("Page notes", systemImage: "note.text") {
                        do {
                            noteDraft = try library.note(for: item, page: pageNumber)
                            noteError = nil
                            showingNote = true
                        } catch { self.error = error.localizedDescription }
                    }
                    .disabled(page == nil)
                    Button("Export annotated PDF", systemImage: "square.and.arrow.up", action: exportPDF)
                    if canSaveProjectPDF {
                        Button("Save annotated PDF to project", systemImage: "doc.badge.plus") {
                            savingProjectPDF = true
                        }
                    }
                }
                .disabled(page == nil || openingChat || failedSave)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let pdf, page != nil {
                HStack {
                    if failedSave { Button("Retry saving") { saveDrawing() } }
                    Button { selectPage(pageNumber - 1) } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Previous page")
                    .disabled(pageNumber == 1)
                    Text("Page \(pageNumber) of \(pdf.pageCount)").monospacedDigit()
                        .accessibilityIdentifier("pdf-page-number")
                    Button { selectPage(pageNumber + 1) } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Next page")
                    .disabled(pageNumber == pdf.pageCount)
                }
                .buttonStyle(.borderless)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
        }
        .task {
            guard pdf == nil else { return }
            do {
                let record = try library.record(item.id) ?? item
                hasChat = record.hasChat
                guard let reader = PDFDocument(url: library.originalURL(item)),
                      !reader.isLocked else { throw PDFMarkupError.locked }
                guard let document = reader.documentRef else { throw PDFMarkupError.invalid }
                let markup = try MarkupPDF(document: document)
                readerDocument = reader
                pdf = markup
                selectPage(min(max(initialPage ?? record.lastPage ?? 1, 1), markup.pageCount))
            } catch {
                self.error = error.localizedDescription
            }
        }
        .sheet(isPresented: $showingPages) {
            if let readerDocument {
                PDFPagePicker(document: readerDocument, arrange: { reordered in
                    PDFPageArrangement(pageCount: readerDocument.pageCount, reorder: reordered, name: item.name,
                                       export: { try annotatedPDF(pages: $0) },
                                       saveToProject: canSaveProjectPDF ? { pages, path in
                        try await host.savePDF(project: projectID, path: path, data: annotatedPDF(pages: pages))
                    } : nil)
                }) { number in
                    selectPage(number)
                    showingPages = false
                }
            }
        }
        .sheet(isPresented: $showingSearch) {
            if let readerDocument {
                PDFSearchView(document: readerDocument) { match in
                    guard let foundPage = match.pages.first else { return }
                    selectPage(readerDocument.index(for: foundPage) + 1)
                    selectedMatch = match
                    showingSearch = false
                }
            }
        }
        .sheet(isPresented: $showingNote) {
            NavigationStack {
                VStack {
                    TextEditor(text: $noteDraft)
                    if let noteError { Text(noteError).foregroundStyle(.red) }
                }
                    .padding()
                    .navigationTitle("Notes for page \(pageNumber)")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showingNote = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                do {
                                    try library.saveNote(noteDraft, for: item, page: pageNumber)
                                    showingNote = false
                                } catch { noteError = error.localizedDescription }
                            }
                        }
                    }
            }
            .interactiveDismissDisabled()
        }
        .onChange(of: drawingEnabled) {
            selection = nil
            selectedMatch = nil
        }
        .onChange(of: tool) { previous, value in
            if value == .eraser, previous != .eraser, lastDrawingTool != previous {
                lastDrawingTool = previous
            }
        }
        .sheet(isPresented: $choosingChat, onDismiss: {
            if openedChatID != nil { showChat = true }
        }) {
            if let path = item.projectPath {
                FileChatPicker(host: host, projectID: projectID, file: BridgeChatFile(path: path, page: pageNumber)) { chat in
                    openedChatID = chat.id
                    attachment = selection == nil ? try? page?.screenshot(with: drawing, context: "Page \(pageNumber) of \(item.name)") : nil
                    selectionAttachment = selection ?? .selection("Project PDF, page \(pageNumber)", from: path)
                    choosingChat = false
                }
            }
        }
        .onChange(of: showChat) { _, shown in
            if !shown { openedChatID = nil }
        }
        .navigationDestination(isPresented: $showChat) {
            ConversationView(host: host, projectID: projectID, chatID: openedChatID ?? item.chatID,
                             initialScreenshot: attachment, initialDocument: selectionAttachment)
        }
        .task { canLinkChatFile = (try? await host.features().contains("chatFiles")) == true }
        .task {
            canSaveProjectPDF = (try? await host.projectFeatures(projectID).contains("workspaceSavePDF")) == true
        }
        .sheet(isPresented: $savingProjectPDF) {
            SaveProjectPDFSheet(path: suggestedProjectPDFPath) { path in
                let data = try annotatedPDF()
                try await host.savePDF(project: projectID, path: path, data: data)
                savedProjectPath = path
            }
        }
        .alert("PDF saved to project", isPresented: Binding(
            get: { savedProjectPath != nil }, set: { if !$0 { savedProjectPath = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(savedProjectPath ?? "")
        }
        .fileExporter(isPresented: $exporting, document: export, contentType: .pdf,
                      defaultFilename: (item.name as NSString).deletingPathExtension + " annotated") { result in
            if case .failure(let error) = result { self.error = error.localizedDescription }
            export = nil
        }
        .alert("PDF markup", isPresented: Binding(
            get: { page != nil && error != nil }, set: { if !$0 { error = nil } }
        )) {
            if failedSave { Button("Retry saving") { saveDrawing() } }
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
        .navigationBarBackButtonHidden(failedSave || openingChat)
        .interactiveDismissDisabled(failedSave || openingChat)
    }

    private func selectPage(_ number: Int) {
        guard !failedSave else { saveDrawing(); return }
        do {
            let selected = try pdf?.page(number)
            let drawing = try library.drawing(for: item, page: number)
            pageNumber = number
            page = selected
            self.drawing = drawing
            canUndo = false
            error = nil
            if var record = try library.record(item.id), record.lastPage != number {
                record.lastPage = number
                try library.save(record)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveDrawing() {
        do {
            try library.save(drawing, for: item, page: pageNumber)
            if failedSave { error = nil }
            failedSave = false
        } catch {
            failedSave = true
            self.error = "BoardGPT couldn’t save the drawing. Try saving again before leaving this page."
        }
    }

    private func exportPDF() {
        guard !failedSave else { saveDrawing(); return }
        do {
            export = try AnnotatedPDFExport(data: annotatedPDF())
            exporting = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private var suggestedProjectPDFPath: String {
        let parent = (item.projectPath as NSString?)?.deletingLastPathComponent ?? ""
        let name = (item.name as NSString).deletingPathExtension + " annotated.pdf"
        return parent.isEmpty ? name : parent + "/" + name
    }

    private func annotatedPDF(pages: [Int]? = nil) throws -> Data {
        guard let pdf, !failedSave else { throw PDFMarkupError.invalid }
        return try pdf.export(pages: pages) { try library.drawing(for: item, page: $0) }
    }

    private func openChat(includingPage: Bool, selection: ComposerDocument? = nil) async {
        guard let page, !openingChat, !failedSave else { return }
        openingChat = true
        defer { openingChat = false }
        do {
            if let selection, let attachSelectionToOpenChat {
                attachSelectionToOpenChat(selection)
                return
            }
            let screenshot = try includingPage
                ? page.screenshot(with: drawing, context: "Page \(pageNumber) of \(item.name)") : nil
            if let screenshot, let attachToOpenChat {
                attachToOpenChat(screenshot)
                return
            }
            let features = try await host.features()
            guard !includingPage || features.contains("images") else {
                error = "This ResOS connection doesn’t support image prompts."
                return
            }
            var record = try library.record(item.id) ?? item
            if !record.hasChat {
                guard features.contains("createChat") else {
                    error = "This ResOS connection doesn’t support creating a linked chat."
                    return
                }
                let chat = try await host.createChat(id: item.chatID, project: projectID)
                guard chat.id == item.chatID else { throw BridgeError.invalidResponse }
                record = try library.record(item.id) ?? record
                record.hasChat = true
                try library.save(record)
            }
            hasChat = true
            if features.contains("chatFiles"), let path = item.projectPath {
                let reference = BridgeChatFile(path: path, page: includingPage || selection != nil ? pageNumber : nil)
                try await host.linkFile(reference, in: projectID, chat: item.chatID)
            }
            attachment = screenshot
            if !includingPage, selection == nil {
                let url = library.originalURL(item)
                let imported = try? await Task.detached(priority: .userInitiated) { try ComposerDocument.read(url) }.value
                if case .document(let excerpt) = imported {
                    selectionAttachment = .selection(excerpt.text, from: item.projectPath ?? item.name)
                } else {
                    selectionAttachment = .selection("PDF document: \(item.name)", from: item.projectPath ?? item.name)
                }
            } else {
                selectionAttachment = selection
            }
            showChat = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SaveProjectPDFSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var path: String
    let savePDF: (String) async throws -> Void
    @State private var saving = false
    @State private var error: String?

    private var cleanPath: String { path.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Project-relative PDF path", text: $path)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .disabled(saving)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Save PDF to Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }
                        .disabled(saving || !cleanPath.lowercased().hasSuffix(".pdf"))
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try await savePDF(cleanPath)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PDFDrawingPage: UIViewRepresentable {
    let page: MarkupPDFPage
    let drawing: PKDrawing
    let style: ChatInkStyle
    let enabled: Bool
    let fingerInk: Bool
    let undoRequest: UUID
    let onPencilTap: () -> Void
    let onDrawing: (PKDrawing) -> Void
    let onUndoAvailability: (Bool) -> Void

    func makeUIView(context: Context) -> PDFPageScrollView {
        PDFPageScrollView(page: page, drawing: drawing)
    }

    func updateUIView(_ view: PDFPageScrollView, context: Context) {
        view.onDrawing = onDrawing
        view.onUndoAvailability = onUndoAvailability
        view.configure(style: style, enabled: enabled, fingerInk: fingerInk,
                       undoRequest: undoRequest, onPencilTap: onPencilTap)
    }
}

private final class PDFPageScrollView: UIScrollView, UIScrollViewDelegate, PKCanvasViewDelegate {
    private let paper: UIImageView
    private let canvas = PencilInkCanvas()
    private var viewport = CGSize.zero
    private var style: ChatInkStyle?
    private var undoRequest: UUID?
    var onDrawing: ((PKDrawing) -> Void)?
    var onUndoAvailability: ((Bool) -> Void)?

    init(page: MarkupPDFPage, drawing: PKDrawing) {
        paper = UIImageView(image: page.preview())
        super.init(frame: .zero)
        paper.frame = page.bounds
        paper.isUserInteractionEnabled = true
        paper.clipsToBounds = true
        backgroundColor = .secondarySystemBackground
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        delegate = self
        panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addSubview(paper)
        contentSize = paper.bounds.size
        canvas.frame = paper.bounds
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawing = drawing
        canvas.delegate = self
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = "PDF drawing canvas"
        canvas.accessibilityIdentifier = "pdf-drawing-canvas"
        canvas.accessibilityValue = "\(drawing.strokes.count) strokes"
        paper.addSubview(canvas)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(page:drawing:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if viewport != bounds.size, bounds.width > 0, bounds.height > 0 {
            let atFit = viewport == .zero || zoomScale <= minimumZoomScale + 0.001
            viewport = bounds.size
            let fit = min((bounds.width - 24) / paper.bounds.width, (bounds.height - 24) / paper.bounds.height)
            maximumZoomScale = max(1, fit) * 3
            minimumZoomScale = max(0.001, fit)
            if atFit { zoomScale = minimumZoomScale }
        }
        centerPage()
    }

    func configure(style: ChatInkStyle, enabled: Bool, fingerInk: Bool, undoRequest: UUID, onPencilTap: @escaping () -> Void) {
        canvas.isUserInteractionEnabled = enabled
        canvas.accessibilityElementsHidden = !enabled
        canvas.onPencilTap = enabled ? onPencilTap : nil
        canvas.drawingPolicy = fingerInk ? .anyInput : .pencilOnly
        let selecting = enabled && style.tool == .select
        canvas.configureSelection(selecting ? style.selectionMode : nil)
        panGestureRecognizer.minimumNumberOfTouches = enabled && (fingerInk || selecting) ? 2 : 1
        if self.style != style {
            self.style = style
            canvas.apply(style)
        }
        if let previous = self.undoRequest, previous != undoRequest {
            DispatchQueue.main.async { [weak self] in self?.canvas.undoInk() }
        }
        self.undoRequest = undoRequest
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { paper }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerPage() }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard canvas.drawingBeforeMove == nil else { return }
        let drawing = canvasView.drawing
        canvas.accessibilityValue = "\(drawing.strokes.count) strokes"
        onDrawing?(drawing)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            onUndoAvailability?(canvas.undoManager?.canUndo == true)
        }
    }

    private func centerPage() {
        paper.center = CGPoint(x: max(contentSize.width, bounds.width) / 2,
                               y: max(contentSize.height, bounds.height) / 2)
    }
}
