import PencilKit
import SwiftUI
import WebKit

struct ChatTimeline: UIViewRepresentable {
    struct AnswerFocus: Encodable, Equatable {
        let messageID: String
        let request = UUID()
    }

    struct Snapshot: Encodable, Equatable {
        let messages: [BridgeMessage]
        let discussions: [BridgeDiscussion]
        let canDiscuss: Bool
        let canAddQuote: Bool
        let canOpenFiles: Bool
        let source: BridgeAnchor?
        let focus: BridgeAnchor?
        let focusRequest: UUID
        let answerFocus: AnswerFocus?
        let archivedMessage: BridgeMessage?
        let activeMessageIDs: [String]
        let legacyReplySpacingIDs: [String]
        let latexTypography: Bool
    }

    let snapshot: Snapshot
    let inkStore: ConversationInkStore
    let paper: ChatPaperStyle
    let inkEnabled: Bool
    let textTool: Bool
    let inkStyle: ChatInkStyle
    let fingerInk: Bool
    let undoInkRequest: UUID
    let addPaperRequest: UUID?
    let onInkUndoAvailability: (Bool) -> Void
    let onInkError: (String) -> Void
    let onInkSaved: () -> Void
    let onAskAboutInk: ((CGRect) -> Void)?
    let onPencilTap: () -> Void
    let onDiscussion: (String) -> Void
    let onStartDiscussion: (BridgeSelection) -> Void
    let onQuote: (String) -> Void
    let onAskAboutNote: (String) -> Void
    let onNotebookEditing: (Bool) -> Void
    let clearSelectionRequest: UUID
    let onSource: (BridgeAnchor) -> Void
    let onRefresh: () async -> Void
    let onImage: (String) -> Void
    let onFile: (ProjectFileLink) -> Void
    let pages: ChatPages
    let composerClearance: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ChatPage {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "boardGPT")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.underPageBackgroundColor = .clear
        view.scrollView.keyboardDismissMode = .interactive
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.refresh(_:)), for: .valueChanged)
        view.scrollView.refreshControl = refresh
        if let page = Bundle.main.url(forResource: "chat-timeline", withExtension: "html") {
            view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        let page = ChatPage(webView: view, inkStore: inkStore)
        page.pages = pages
        pages.page = page
        context.coordinator.page = page
        return page
    }

    func updateUIView(_ page: ChatPage, context: Context) {
        page.onUndoAvailability = onInkUndoAvailability
        page.onInkError = onInkError
        page.onInkSaved = onInkSaved
        page.onAskAboutInk = onAskAboutInk
        page.configurePaper(paper)
        page.configureComposerClearance(composerClearance)
        page.configureDrawing(enabled: inkEnabled && !textTool, style: inkStyle, fingerInk: fingerInk, undoRequest: undoInkRequest,
                              onPencilTap: onPencilTap)
        context.coordinator.configureCanvasMode(!inkEnabled ? "read" : textTool ? "text" : inkStyle.tool == .select ? "select" : "draw")
        context.coordinator.onDiscussion = onDiscussion
        context.coordinator.onStartDiscussion = onStartDiscussion
        context.coordinator.onQuote = onQuote
        context.coordinator.onAskAboutNote = onAskAboutNote
        context.coordinator.onNotebookEditing = onNotebookEditing
        context.coordinator.onSource = onSource
        context.coordinator.onRefresh = onRefresh
        context.coordinator.onImage = onImage
        context.coordinator.onFile = onFile
        context.coordinator.snapshot = snapshot
        context.coordinator.render(in: page.webView)
        if let addPaperRequest, context.coordinator.addPaperRequest != addPaperRequest {
            context.coordinator.addPaperRequest = addPaperRequest
            page.addPaper()
        }
        context.coordinator.clearSelection(on: clearSelectionRequest, in: page.webView)
    }

    static func dismantleUIView(_ page: ChatPage, coordinator: Coordinator) {
        page.webView.configuration.userContentController.removeScriptMessageHandler(forName: "boardGPT")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        weak var page: ChatPage?
        var addPaperRequest: UUID?
        var snapshot: Snapshot?
        var onDiscussion: ((String) -> Void)?
        var onStartDiscussion: ((BridgeSelection) -> Void)?
        var onQuote: ((String) -> Void)?
        var onAskAboutNote: ((String) -> Void)?
        var onNotebookEditing: ((Bool) -> Void)?
        private var clearedSelectionRequest: UUID?
        var onSource: ((BridgeAnchor) -> Void)?
        var onRefresh: (() async -> Void)?
        var onImage: ((String) -> Void)?
        var onFile: ((ProjectFileLink) -> Void)?
        private var ready = false
        private var rendered: Snapshot?
        private var canvasMode = "read"

        func configureCanvasMode(_ mode: String) {
            guard canvasMode != mode else { return }
            canvasMode = mode
            if ready { updateCanvasMode() }
        }

        private func updateCanvasMode() {
            page?.canvasSelectionEnabled = canvasMode == "select"
            page?.webView.callAsyncJavaScript("window.setNotebookMode(mode)", arguments: ["mode": canvasMode],
                                               in: nil, in: .page, completionHandler: nil)
        }

        @objc func refresh(_ control: UIRefreshControl) {
            Task {
                await onRefresh?()
                control.endRefreshing()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            rendered = nil
            page?.initializeNotebook()
            page?.showPaper()
            page?.syncComposerClearance()
            updateCanvasMode()
            render(in: webView)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async
            -> WKNavigationActionPolicy {
            navigationAction.request.url?.isFileURL == true ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, willPresentEditMenuWithAnimator animator: any UIEditMenuInteractionAnimating) {
            webView.evaluateJavaScript("window.setSystemEditMenuVisible(true)")
            animator.addCompletion { [weak webView] in
                webView?.evaluateJavaScript("window.hasTimelineSelectionMenu()") { [weak webView] result, _ in
                    guard result as? Bool == true, let webView else { return }
                    Self.dismissEditMenus(in: webView.scrollView)
                }
            }
        }

        func webView(_ webView: WKWebView, willDismissEditMenuWithAnimator animator: any UIEditMenuInteractionAnimating) {
            animator.addCompletion { [weak webView] in
                webView?.evaluateJavaScript("window.setSystemEditMenuVisible(false)")
            }
        }

        private static func dismissEditMenus(in view: UIView) {
            for case let interaction as UIEditMenuInteraction in view.interactions { interaction.dismissMenu() }
            for child in view.subviews { dismissEditMenus(in: child) }
        }

        func render(in view: WKWebView) {
            guard ready, let snapshot, snapshot != rendered,
                  let data = try? JSONEncoder().encode(snapshot),
                  let payload = try? JSONSerialization.jsonObject(with: data) else { return }
            rendered = snapshot
            view.callAsyncJavaScript(
                "await window.renderTimeline(snapshot, paperWidth)",
                arguments: ["snapshot": payload, "paperWidth": ChatPage.paperWidth],
                in: nil,
                in: .page
            ) { result in
                guard self.rendered == snapshot else { return }
                switch result {
                case .success(let value):
                    self.page?.refreshPages()
                    if let offset = value as? NSNumber { self.page?.revealMessageBottom(at: CGFloat(offset.doubleValue)) }
                case .failure: self.rendered = nil
                }
            }
        }

        func clearSelection(on request: UUID, in view: WKWebView) {
            defer { clearedSelectionRequest = request }
            if ready, let previous = clearedSelectionRequest, previous != request {
                view.evaluateJavaScript("window.clearTimelineSelection()")
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
                  let snapshot else { return }
            if let change = body["notebookChange"] as? [String: Any] {
                page?.applyNotebookChange(change, messages: snapshot.messages)
            } else if let targets = body["notebookHitTargets"] as? [[String: Any]] {
                page?.setNotebookHitTargets(targets)
            } else if let editing = body["notebookEditing"] as? Bool {
                page?.notebookEditing = editing
                onNotebookEditing?(editing)
            } else if snapshot.canAddQuote, let id = (body["askAboutNote"] as? String).flatMap(UUID.init(uuidString:)),
                      let note = page?.notebook?.notes.first(where: { $0.id == id }), !note.source.isEmpty {
                onAskAboutNote?(note.source)
            } else if let id = body["image"] as? String,
               snapshot.messages.contains(where: { $0.id == id && $0.imageId != nil }) {
                onImage?(id)
            } else if snapshot.canOpenFiles, let target = body["projectFile"] as? String, let link = ProjectFileLink(target) {
                onFile?(link)
            } else if let text = body["copy"] as? String, !text.isEmpty {
                UIPasteboard.general.string = text
            } else if snapshot.canAddQuote, let quote = body["quote"] as? String, !quote.isEmpty {
                onQuote?(quote)
            } else if !snapshot.canDiscuss {
                return
            } else if body["viewSource"] as? Bool == true, let source = snapshot.source {
                onSource?(source)
            } else if let id = body["discussionId"] as? String, snapshot.discussions.contains(where: { $0.id == id }) {
                onDiscussion?(id)
            } else if let selection = body["startDiscussion"],
                      JSONSerialization.isValidJSONObject(selection),
                      let data = try? JSONSerialization.data(withJSONObject: selection),
                      let range = try? JSONDecoder().decode(BridgeSelection.self, from: data),
                      snapshot.messages.contains(where: { $0.id == range.messageId && $0.revisionId == range.revisionId }) {
                onStartDiscussion?(range)
            }
        }
    }
}

@MainActor
final class ChatPage: UIView, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
    // The web page and the drawing share these coordinates, scaled to fit a narrower window.
    nonisolated static let paperWidth: CGFloat = 760

    let webView: WKWebView
    var onUndoAvailability: ((Bool) -> Void)?
    var onInkError: ((String) -> Void)?
    var onInkSaved: (() -> Void)?
    var onAskAboutInk: ((CGRect) -> Void)? {
        didSet { canvas.onAskAboutInk = onAskAboutInk }
    }

    private let canvas = PencilInkCanvas()
    private let paperView = ChatPaperView()
    private struct NoteHitTarget {
        let rect: CGRect
        let noteID: String?
        let resize: Bool
    }

    private let noteDragSurface = UIView()
    private let inkStore: ConversationInkStore
    private(set) var notebook: ConversationCanvas?
    private var notebookHitTargets: [NoteHitTarget] = []
    private var draggedNote: NoteHitTarget?
    var notebookEditing = false
    var canvasSelectionEnabled = false
    private var pageCaptures = 0
    weak var pages: ChatPages?
    private var pagesReady = false
    private var drawing = PKDrawing()
    private var drawingTransform: CGAffineTransform?
    private var scrollObservations: [NSKeyValueObservation] = []
    private var synchronizingScroll = false
    private var applyingDrawing = false
    private var drawingLoaded = false
    private var reportedLoadError = false
    private var activeStyle: ChatInkStyle?
    private var undoRequest: UUID?
    private var paperHeight: CGFloat = 0
    private var composerClearance: CGFloat = 0
    private var zoom: CGFloat = 1
    private var pinchStart: (scale: CGFloat, anchor: CGPoint)?
    private var pendingZoom: (scale: CGFloat, offset: CGPoint)?
    private var applyingZoom = false

    init(webView: WKWebView, inkStore: ConversationInkStore) {
        self.webView = webView
        self.inkStore = inkStore
        super.init(frame: .zero)
        backgroundColor = BoardPalette.canvasUI
        clipsToBounds = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // Route only note drags here so neither the web scroll view nor PencilKit can take over mid-stroke.
        noteDragSurface.accessibilityElementsHidden = true
        addSubview(noteDragSurface)
        let moveNote = UIPanGestureRecognizer(target: self, action: #selector(dragNotebookNote(_:)))
        moveNote.delegate = self
        moveNote.maximumNumberOfTouches = 1
        moveNote.allowedTouchTypes = [UITouch.TouchType.direct, .pencil, .indirectPointer].map { NSNumber(value: $0.rawValue) }
        noteDragSurface.addGestureRecognizer(moveNote)
        addSubview(webView)
        // Keep paper visible over WebKit's backing surface, including during zoom and refresh.
        addSubview(paperView)

        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.drawingPolicy = .pencilOnly
        canvas.bounces = false
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.isUserInteractionEnabled = false
        canvas.isAccessibilityElement = false
        canvas.accessibilityLabel = "Chat drawing canvas"
        canvas.accessibilityIdentifier = "chat-ink-canvas"
        canvas.delegate = self
        addSubview(canvas)

        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        canvas.pinchGestureRecognizer?.isEnabled = false
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinchPage(_:)))
        pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addGestureRecognizer(pinch)

        do {
            drawing = try inkStore.load()
            drawingLoaded = true
        } catch {
            // A failed read must not overwrite the saved drawing.
        }
        paperHeight = max(inkStore.loadPaperHeight(), drawing.bounds.isNull ? 0 : drawing.bounds.maxY)
        notebook = try? inkStore.loadCanvas()
        updateCanvasAccessibility()
        scrollObservations = [
            webView.scrollView.observe(\.contentSize) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.followTimeline() }
            },
            webView.scrollView.observe(\.contentOffset) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.followTimeline() }
            },
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("ChatPage requires a web view and ink store") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard canvasSelectionEnabled, let hit, hit === canvas || hit.isDescendant(of: canvas) else { return hit }
        if !notebookEditing {
            guard let target = notebookHitTarget(at: point) else { return hit }
            if target.noteID != nil { return noteDragSurface }
        }
        return webView.hitTest(convert(point, to: webView), with: event) ?? hit
    }

    private func notebookHitTarget(at point: CGPoint) -> NoteHitTarget? {
        let offset = webView.scrollView.contentOffset
        let documentPoint = CGPoint(x: point.x + offset.x, y: point.y + offset.y)
        return notebookHitTargets.first(where: { $0.rect.contains(documentPoint) })
    }

    func setNotebookHitTargets(_ targets: [[String: Any]]) {
        notebookHitTargets = targets.compactMap { target in
            guard let values = target["rect"] as? [CGFloat], values.count == 4, values.allSatisfy(\.isFinite),
                  values[2] > 0, values[3] > 0 else { return nil }
            let rect = CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
            return NoteHitTarget(rect: rect, noteID: target["noteID"] as? String, resize: target["resize"] as? Bool == true)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard canvasSelectionEnabled, gestureRecognizer.numberOfTouches == 0 else { return false }
        draggedNote = notebookHitTarget(at: touch.location(in: self))
        return draggedNote?.noteID != nil
    }

    @objc private func dragNotebookNote(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: self)
        let phase: String
        switch gesture.state {
        case .began: phase = "begin"
        case .changed: phase = "move"
        case .ended: phase = "end"
        case .cancelled, .failed: phase = "cancel"
        default: return
        }
        guard let target = draggedNote, let id = target.noteID else { return }
        if phase == "end" || phase == "cancel" { draggedNote = nil }
        webView.callAsyncJavaScript("window.dragNotebookNote(id, resize, phase, dx, dy)",
                                    arguments: ["id": id, "resize": target.resize, "phase": phase,
                                                "dx": translation.x, "dy": translation.y],
                                    in: nil, in: .page, completionHandler: nil)
    }

    func initializeNotebook() {
        guard let notebook, let data = try? JSONEncoder().encode(notebook),
              let payload = try? JSONSerialization.jsonObject(with: data) else {
            onInkError?("BoardGPT couldn’t open the saved notebook notes and message positions.")
            return
        }
        webView.callAsyncJavaScript("window.loadNotebook(notebook)", arguments: ["notebook": payload],
                                    in: nil, in: .page, completionHandler: nil)
    }

    func applyNotebookChange(_ change: [String: Any], messages: [BridgeMessage]) {
        guard var notebook else { return }
        var affectsPaper = true
        if let source = change["note"], let data = try? JSONSerialization.data(withJSONObject: source, options: [.fragmentsAllowed]),
           let note = try? JSONDecoder().decode(ConversationCanvas.Note.self, from: data),
           note.source.utf16.count <= 20_000, (-100_000...100_000).contains(note.x),
           (0...1_000_000).contains(note.y), (120...760).contains(note.width) {
            if let index = notebook.notes.firstIndex(where: { $0.id == note.id }) {
                notebook.notes[index] = note
            } else {
                notebook.notes.append(note)
            }
        } else if let id = (change["deleteNote"] as? String).flatMap(UUID.init(uuidString:)) {
            guard let index = notebook.notes.firstIndex(where: { $0.id == id }) else { return }
            notebook.notes.remove(at: index)
        } else if let id = change["messageID"] as? String,
                  let source = change["placement"], let data = try? JSONSerialization.data(withJSONObject: source, options: [.fragmentsAllowed]),
                  let placement = try? JSONDecoder().decode(ConversationCanvas.MessagePlacement.self, from: data),
                  messages.contains(where: { $0.id == id && ($0.role == .assistant || (placement.dx == 0 && placement.dy == 0)) }),
                  (0...1_000_000).contains(placement.minimumTop), abs(placement.dx) <= 100_000, abs(placement.dy) <= 1_000_000 {
            notebook.placements[id] = placement
        } else if let id = change["lastMessageID"] as? String, messages.contains(where: { $0.id == id }) {
            guard notebook.lastMessageID != id else { return }
            notebook.lastMessageID = id
            affectsPaper = false
        } else {
            return
        }
        self.notebook = notebook
        do {
            try inkStore.saveCanvas(notebook)
            if affectsPaper { onInkSaved?() }
        } catch {
            onInkError?("BoardGPT couldn’t save the notebook changes.")
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        synchronizingScroll = true
        paperView.frame = bounds
        webView.frame = bounds
        noteDragSurface.frame = bounds
        layoutCanvas()
        synchronizingScroll = false

        let scale = min(1, bounds.width / Self.paperWidth)
        if scale > 0 {
            let origin = max(0, (bounds.width - Self.paperWidth) / 2)
            let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: origin, ty: 0)
            if drawingTransform != transform {
                applyingDrawing = true
                canvas.clearInkSelection()
                canvas.drawing = drawing.transformed(using: transform)
                drawingTransform = transform
                applyingDrawing = false
            }
        }
        followTimeline()
    }

    func configurePaper(_ style: ChatPaperStyle) {
        guard paperView.style != style else { return }
        paperView.style = style
        updatePaperPosition()
    }

    func configureComposerClearance(_ height: CGFloat) {
        let height = ceil(max(0, height))
        guard composerClearance != height else { return }
        let scroll = webView.scrollView
        let previousBottom = max(0, scroll.contentSize.height - scroll.bounds.height + composerClearance)
        let wasAtBottom = previousBottom > 0 && abs(previousBottom - scroll.contentOffset.y) < 2
        composerClearance = height
        scroll.contentInset.bottom = height
        syncComposerClearance()
        followTimeline()
        if wasAtBottom { revealMessageBottom(at: scroll.contentSize.height) }
    }

    func syncComposerClearance() {
        webView.evaluateJavaScript("window.setComposerClearance?.(\(composerClearance))")
    }

    func revealMessageBottom(at offset: CGFloat) {
        let scroll = webView.scrollView
        let limit = max(0, scroll.contentSize.height - scroll.bounds.height + composerClearance)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: min(max(0, offset), limit)), animated: false)
    }

    func addPaper() {
        let scroll = webView.scrollView
        let scale = (drawingTransform?.a ?? 1) * zoom
        let start = ceil(max(paperHeight, scroll.contentSize.height / scale, bounds.height / scale))
        let height = start + max(760, bounds.height / scale)
        do {
            try inkStore.savePaperHeight(height)
            paperHeight = height
            showPaper(revealFrom: start)
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.onInkError?("BoardGPT couldn’t add paper to this chat.")
            }
        }
    }

    func showPaper(revealFrom: CGFloat? = nil) {
        let ink = drawing.bounds
        let width = ink.isNull || ink.maxX <= Self.paperWidth ? 0 : ink.maxX + 16
        let bottom = ink.isNull ? 0 : max(0, ink.maxY)
        webView.callAsyncJavaScript("window.setBoardPaperHeight(height, revealFrom, right, bottom)",
                                    arguments: ["height": paperHeight, "revealFrom": revealFrom.map { $0 as Any } ?? NSNull(),
                                                "right": width, "bottom": bottom],
                                    in: nil, in: .page, completionHandler: nil)
    }

    @objc private func pinchPage(_ gesture: UIPinchGestureRecognizer) {
        let location = gesture.location(in: self)
        switch gesture.state {
        case .began:
            let offset = webView.scrollView.contentOffset
            pinchStart = (zoom, CGPoint(x: (offset.x + location.x) / zoom, y: (offset.y + location.y) / zoom))
        case .changed, .ended:
            guard let start = pinchStart else { return }
            let scale = min(3, max(0.45, start.scale * gesture.scale))
            let offset = CGPoint(x: start.anchor.x * scale - location.x, y: start.anchor.y * scale - location.y)
            pendingZoom = (scale, offset)
            applyPendingZoom()
            if gesture.state == .ended { pinchStart = nil }
        case .cancelled, .failed:
            pinchStart = nil
        default:
            break
        }
    }

    private func applyPendingZoom() {
        guard !applyingZoom, let request = pendingZoom else { return }
        pendingZoom = nil
        applyingZoom = true
        webView.callAsyncJavaScript("window.setBoardZoom(scale, x, y)",
                                    arguments: ["scale": request.scale, "x": request.offset.x, "y": request.offset.y],
                                    in: nil, in: .page) { [weak self] result in
            guard let self else { return }
            applyingZoom = false
            if case .success = result {
                zoom = request.scale
                synchronizingScroll = true
                layoutCanvas()
                synchronizingScroll = false
                followTimeline()
            }
            applyPendingZoom()
        }
    }

    private func layoutCanvas() {
        canvas.bounds.size = CGSize(width: bounds.width / zoom, height: bounds.height / zoom)
        canvas.center = CGPoint(x: bounds.midX, y: bounds.midY)
        canvas.transform = CGAffineTransform(scaleX: zoom, y: zoom)
    }

    func configureDrawing(enabled: Bool, style: ChatInkStyle, fingerInk: Bool, undoRequest: UUID, onPencilTap: @escaping () -> Void) {
        canvas.isUserInteractionEnabled = enabled && drawingLoaded
        canvas.onPencilTap = canvas.isUserInteractionEnabled ? onPencilTap : nil
        canvas.isAccessibilityElement = canvas.isUserInteractionEnabled
        canvas.accessibilityElementsHidden = !canvas.isUserInteractionEnabled
        let selecting = canvas.isUserInteractionEnabled && style.tool == .select
        canvas.configureSelection(selecting ? style.selectionMode : nil)
        if canvas.isUserInteractionEnabled {
            canvas.drawingPolicy = fingerInk ? .anyInput : .pencilOnly
            canvas.panGestureRecognizer.minimumNumberOfTouches = fingerInk || selecting ? 2 : 1
            if activeStyle != style {
                activeStyle = style
                canvas.apply(style)
            }
        }
        if let previous = self.undoRequest, undoRequest != previous {
            DispatchQueue.main.async { [weak self] in
                self?.canvas.undoInk()
                self?.reportUndoAvailability()
            }
        }
        self.undoRequest = undoRequest
        if enabled && !drawingLoaded && !reportedLoadError {
            reportedLoadError = true
            DispatchQueue.main.async { [weak self] in
                self?.onInkError?("BoardGPT couldn’t open the saved chat drawing.")
            }
        }
    }

    private func followTimeline() {
        guard !synchronizingScroll else { return }
        synchronizingScroll = true
        defer { synchronizingScroll = false }
        let timeline = webView.scrollView
        let size = CGSize(width: max(bounds.width, timeline.contentSize.width) / zoom,
                          height: max(bounds.height, timeline.contentSize.height) / zoom)
        if canvas.contentSize != size { canvas.contentSize = size }
        let clearance = composerClearance / zoom
        if canvas.contentInset.bottom != clearance { canvas.contentInset.bottom = clearance }

        // Match the web view during pull-to-refresh without extending the drawing area.
        let top = timeline.contentOffset.y / zoom
        let clampedTop = min(max(0, top), max(0, size.height - canvas.bounds.height + clearance))
        let left = timeline.contentOffset.x / zoom
        let clampedLeft = min(max(0, left), max(0, size.width - canvas.bounds.width))
        let offset = CGPoint(x: clampedLeft, y: clampedTop)
        if canvas.contentOffset != offset { canvas.contentOffset = offset }
        canvas.transform = CGAffineTransform(scaleX: zoom, y: zoom)
            .translatedBy(x: clampedLeft - left, y: clampedTop - top)
        updatePaperPosition()
        publishPagePosition()
    }

    private func updatePaperPosition() {
        let transform = drawingTransform ?? .identity
        let scroll = webView.scrollView
        paperView.updatePosition(scale: transform.a * zoom,
                                 x: transform.tx * zoom - scroll.contentOffset.x, y: -scroll.contentOffset.y)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard canvas.isUserInteractionEnabled, !synchronizingScroll else { return }
        let timeline = webView.scrollView
        let offset = CGPoint(x: scrollView.contentOffset.x * zoom, y: scrollView.contentOffset.y * zoom)
        guard timeline.contentOffset != offset else { return }
        synchronizingScroll = true
        timeline.contentOffset = offset
        synchronizingScroll = false
        updatePaperPosition()
        publishPagePosition()
    }

    func refreshPages() {
        pagesReady = true
        publishPagePosition()
    }

    func publishPagePosition() {
        guard pagesReady, let layout = pageLayout, let pages else { return }
        let scroll = webView.scrollView
        let offset = max(0, scroll.contentOffset.y)
        let bottom = max(0, scroll.contentSize.height - scroll.bounds.height)
        let current = bottom > 1 && offset >= bottom - 1
            ? layout.count - 1 : min(layout.count - 1, Int(offset / layout.pageHeight))
        pages.update(count: layout.count, current: current, from: self)
    }

    private var pageLayout: ChatPageLayout? {
        let size = webView.scrollView.contentSize
        guard size.width > 0, size.height > 0, let transform = drawingTransform else { return nil }
        return ChatPageLayout(size: size, zoom: zoom, paperScale: transform.a * zoom,
                              paperOrigin: transform.tx * zoom)
    }

    func jumpToPage(_ index: Int) {
        guard let layout = pageLayout, let rect = layout.rect(for: index) else { return }
        let scroll = webView.scrollView
        let y = min(rect.minY, max(0, scroll.contentSize.height - scroll.bounds.height))
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: false)
    }

    func pageThumbnail(_ index: Int) async throws -> UIImage? {
        guard let layout = pageLayout, let rect = layout.rect(for: index) else { return nil }
        let artwork = try await capturePage(rect)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        let thumbnail = CGSize(width: 120, height: 120 * rect.height / rect.width)
        let drawing = self.drawing
        return UIGraphicsImageRenderer(size: thumbnail, format: format).image { renderer in
            let context = renderer.cgContext
            context.scaleBy(x: thumbnail.width / rect.width, y: thumbnail.height / rect.height)
            drawPage(artwork, ink: drawing, rect: rect, layout: layout, in: context)
        }
    }

    func exportPDF(title: String) async throws -> URL {
        let data = try await renderPDF(title: title)
        let separators = CharacterSet(charactersIn: "/:").union(.controlCharacters)
        let name = title.components(separatedBy: separators).joined(separator: "-")
        let safeName = String(decoding: name.utf8.prefix(200), as: UTF8.self)
        return try ProjectFileTransfer.stage(data, name: "\(safeName.isEmpty ? "Chat" : safeName).pdf")
    }

    func inkReference(for selection: CGRect) -> (page: Int, region: CGRect?)? {
        guard let layout = pageLayout, layout.count > 0 else { return nil }
        let index = min(layout.count - 1, max(0, Int(selection.midY * zoom / layout.pageHeight)))
        guard let page = layout.rect(for: index) else { return nil }
        let fullHeight = layout.pageHeight / zoom
        let origin = page.minY / zoom
        let region = selection.offsetBy(dx: 0, dy: -origin).insetBy(dx: -24, dy: -24)
        return (index + 1, region.minY >= 0 && region.maxY <= fullHeight ? region : nil)
    }

    func renderPDF(title: String) async throws -> Data {
        guard pagesReady, drawingLoaded, let layout = pageLayout else { throw ChatPDFError.unavailable }
        let ink = drawing
        var artwork: [CGPDFPage] = []
        for index in 0..<layout.count {
            try Task.checkCancellation()
            guard let rect = layout.rect(for: index), pageLayout == layout else { throw ChatPDFError.unavailable }
            artwork.append(try await capturePage(rect))
        }
        guard pageLayout == layout else { throw ChatPDFError.unavailable }
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title]
        let size = CGSize(width: layout.size.width / layout.zoom, height: layout.pageHeight / layout.zoom)
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size), format: format).pdfData { renderer in
            for (index, page) in artwork.enumerated() {
                guard let rect = layout.rect(for: index) else { continue }
                autoreleasepool {
                    renderer.beginPage()
                    let context = renderer.cgContext
                    context.saveGState()
                    context.scaleBy(x: 1 / layout.zoom, y: 1 / layout.zoom)
                    drawPage(page, ink: ink, rect: rect, layout: layout, height: layout.pageHeight, in: context)
                    context.restoreGState()
                }
            }
        }
    }

    private func capturePage(_ rect: CGRect) async throws -> CGPDFPage {
        pageCaptures += 1
        defer {
            pageCaptures -= 1
            if pageCaptures == 0 { webView.evaluateJavaScript("window.setNotebookCapture?.(false)") }
        }
        _ = try await webView.evaluateJavaScript("window.setNotebookCapture?.(true); true")
        let configuration = WKPDFConfiguration()
        configuration.rect = rect
        configuration.allowTransparentBackground = true
        let data = try await webView.pdf(configuration: configuration)
        guard let provider = CGDataProvider(data: data as CFData),
              let page = CGPDFDocument(provider)?.page(at: 1) else { throw ChatPDFError.unavailable }
        return page
    }

    private func drawPage(_ page: CGPDFPage, ink: PKDrawing, rect: CGRect, layout: ChatPageLayout,
                          height: CGFloat? = nil, in context: CGContext) {
        let bounds = CGRect(x: 0, y: 0, width: rect.width, height: height ?? rect.height)
        context.setFillColor(BoardPalette.canvasUI.resolvedColor(with: traitCollection).cgColor)
        context.fill(bounds)
        paperView.drawLines(in: context, bounds: bounds, scale: layout.paperScale,
                            phase: CGPoint(x: layout.paperOrigin, y: -rect.minY))
        context.saveGState()
        context.translateBy(x: 0, y: rect.height)
        context.scaleBy(x: 1, y: -1)
        context.concatenate(page.getDrawingTransform(.mediaBox, rect: CGRect(origin: .zero, size: rect.size),
                                                      rotate: 0, preserveAspectRatio: false))
        context.drawPDFPage(page)
        context.restoreGState()

        let transform = CGAffineTransform(a: layout.paperScale, b: 0, c: 0, d: layout.paperScale,
                                          tx: layout.paperOrigin, ty: 0)
        let inkRect = rect.applying(transform.inverted())
        if ink.bounds.intersects(inkRect) {
            let image = ink.image(from: inkRect, scale: min(2, 2_048 / max(inkRect.width, inkRect.height)))
            image.draw(in: CGRect(origin: .zero, size: rect.size))
        }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !applyingDrawing, drawingLoaded, canvas.drawingBeforeMove == nil, let transform = drawingTransform else { return }
        let updated = canvasView.drawing.transformed(using: transform.inverted())
        guard updated != drawing else { return }
        let oldBounds = drawing.bounds
        drawing = updated
        updateCanvasAccessibility()
        do {
            try inkStore.save(updated)
            if oldBounds != updated.bounds { showPaper() }
            onInkSaved?()
        } catch {
            onInkError?("BoardGPT couldn’t save the chat drawing.")
        }
        reportUndoAvailability()
    }

    private func updateCanvasAccessibility() {
        canvas.accessibilityValue = "\(drawing.strokes.count) strokes"
    }

    private func reportUndoAvailability() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            onUndoAvailability?(canvas.undoManager?.canUndo == true)
        }
    }
}

private final class ChatPaperView: UIView {
    var style = ChatPaperStyle(pattern: .plain, spacing: 32) {
        didSet {
            isHidden = style.pattern == .plain
            setNeedsDisplay()
        }
    }
    private var scale: CGFloat = 1
    private var phase = CGPoint.zero

    init() {
        super.init(frame: .zero)
        isHidden = true
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (paper: ChatPaperView, _) in
            paper.setNeedsDisplay()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init()") }

    func updatePosition(scale: CGFloat, x: CGFloat, y: CGFloat) {
        let phase = CGPoint(x: x, y: y)
        guard self.scale != scale || self.phase != phase else { return }
        self.scale = scale
        self.phase = phase
        if !isHidden { setNeedsDisplay() }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        drawLines(in: context, bounds: bounds, scale: scale, phase: phase)
    }

    func drawLines(in context: CGContext, bounds: CGRect, scale: CGFloat, phase: CGPoint) {
        guard style.pattern != .plain else { return }
        let spacing = max(4, style.lineSpacing * scale)
        context.setStrokeColor(BoardPalette.paperLineUI.resolvedColor(with: traitCollection).cgColor)
        context.setLineWidth(1 / max(1, contentScaleFactor))
        for y in stride(from: phase.y.truncatingRemainder(dividingBy: spacing), to: bounds.height, by: spacing) {
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: bounds.width, y: y))
        }
        if style.pattern == .grid {
            for x in stride(from: phase.x.truncatingRemainder(dividingBy: spacing), to: bounds.width, by: spacing) {
                context.move(to: CGPoint(x: x, y: 0))
                context.addLine(to: CGPoint(x: x, y: bounds.height))
            }
        }
        context.strokePath()
    }
}
