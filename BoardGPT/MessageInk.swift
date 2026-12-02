import CryptoKit
import PencilKit
import SwiftUI

struct InkDocument: Codable {
    let background: Data
    let width: CGFloat
    let height: CGFloat
    let darkPaper: Bool
    var drawing: Data
    var preview: Data?

    func renderPreview(for drawing: PKDrawing) -> Data? {
        guard !drawing.strokes.isEmpty, let source = UIImage(data: background) else { return nil }
        let bottom = min(height + 260, max(height, drawing.bounds.maxY + 16))
        let rect = CGRect(x: 0, y: 0, width: width, height: bottom)
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(1.5, 1050 / max(width, bottom))
        format.opaque = true
        let ink = drawing.image(from: rect, scale: format.scale)
        return UIGraphicsImageRenderer(size: rect.size, format: format).image { context in
            (darkPaper ? UIColor(white: 0.12, alpha: 1) : .white).setFill()
            context.fill(rect)
            source.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            ink.draw(in: rect)
        }.jpegData(compressionQuality: 0.8)
    }
}

struct InkNotebook {
    let namespace: String
    let conversationID: String

    func contains(_ message: BridgeMessage) -> Bool {
        FileManager.default.fileExists(atPath: path(for: message).path)
    }

    func load(_ message: BridgeMessage) throws -> InkDocument {
        try JSONDecoder().decode(InkDocument.self, from: Data(contentsOf: path(for: message)))
    }

    func save(_ document: InkDocument, for message: BridgeMessage) throws {
        let destination = path(for: message)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(document).write(to: destination, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private func path(for message: BridgeMessage) -> URL {
        let components = [namespace, conversationID, message.id, message.revisionId]
        let input = components.map { "\($0.utf8.count):\($0)" }.joined()
        let key = SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory
            .appendingPathComponent("MessageInk", isDirectory: true)
            .appendingPathComponent(key + ".json")
    }
}

struct InkEditor: View {
    let document: InkDocument
    let onSave: (InkDocument) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var drawing: PKDrawing
    @State private var erasing = false
    @State private var fingerDrawing = false
    @State private var error: String?

    init(document: InkDocument, onSave: @escaping (InkDocument) throws -> Void) {
        self.document = document
        self.onSave = onSave
        _drawing = State(initialValue: (try? PKDrawing(data: document.drawing)) ?? PKDrawing())
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let width = max(1, min(geometry.size.width - 32, document.width))
                let scale = width / document.width
                ScrollView {
                    ZStack(alignment: .top) {
                        Rectangle().fill(document.darkPaper ? Color(white: 0.12) : .white)
                        if let image = UIImage(data: document.background) {
                            Image(uiImage: image)
                                .resizable()
                                .frame(width: width, height: document.height * scale)
                                .accessibilityLabel("Saved message")
                        }
                        MessageCanvas(
                            drawing: $drawing,
                            scale: scale,
                            erasing: $erasing,
                            fingerDrawing: fingerDrawing,
                            darkPaper: document.darkPaper
                        )
                    }
                    .frame(width: width, height: (document.height + 260) * scale)
                    .border(.quaternary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                    if let error { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Message ink")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button("Pen", systemImage: "pencil.tip") { erasing = false }
                        .tint(erasing ? .secondary : .accentColor)
                    Button("Eraser", systemImage: "eraser") { erasing = true }
                        .tint(erasing ? .accentColor : .secondary)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Toggle(isOn: $fingerDrawing) {
                        Label("Draw with finger", systemImage: "hand.point.up")
                    }
                    .toggleStyle(.button)
                    Button("Done") { save() }
                        .fontWeight(.semibold)
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private func save() {
        var edited = document
        edited.drawing = drawing.dataRepresentation()
        edited.preview = document.renderPreview(for: drawing)
        do {
            try onSave(edited)
            dismiss()
        } catch {
            self.error = "BoardGPT couldn’t save this drawing."
        }
    }
}

private struct MessageCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    let scale: CGFloat
    @Binding var erasing: Bool
    let fingerDrawing: Bool
    let darkPaper: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PencilInkCanvas {
        let canvas = PencilInkCanvas()
        canvas.delegate = context.coordinator
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = "Drawing canvas"
        canvas.accessibilityIdentifier = "message-ink-canvas"
        return canvas
    }

    func updateUIView(_ canvas: PencilInkCanvas, context: Context) {
        let coordinator = context.coordinator
        coordinator.onDrawing = { drawing = $0 }
        canvas.onPencilTap = { erasing.toggle() }
        if coordinator.scale != scale {
            coordinator.updating = true
            coordinator.scale = scale
            canvas.drawing = drawing.transformed(using: CGAffineTransform(scaleX: scale, y: scale))
            coordinator.updating = false
        }
        canvas.drawingPolicy = fingerDrawing ? .anyInput : .pencilOnly
        canvas.accessibilityValue = "\(drawing.strokes.count) strokes"
        if coordinator.erasing != erasing {
            coordinator.erasing = erasing
            canvas.tool = erasing
                ? PKEraserTool(.vector)
                : PKInkingTool(.pen, color: darkPaper ? .white : .black, width: 4)
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var onDrawing: ((PKDrawing) -> Void)?
        var scale: CGFloat = 0
        var erasing: Bool?
        var updating = false

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !updating, scale > 0 else { return }
            let inverse = 1 / scale
            onDrawing?(canvasView.drawing.transformed(using: CGAffineTransform(scaleX: inverse, y: inverse)))
        }
    }
}

final class PencilInkCanvas: PKCanvasView, UIPencilInteractionDelegate {
    var onAskAboutInk: ((CGRect) -> Void)?
    private let inkUndoManager = UndoManager()
    private(set) var drawingBeforeMove: PKDrawing?
    private lazy var selection = InkSelection(canvas: self)
    private let pencilInteraction = UIPencilInteraction()
    private let cursorOutline = CAShapeLayer()
    private let cursorEdge = CAShapeLayer()
    private var cursorWidth: CGFloat?
    private var cursorPoint: CGPoint?
    var onPencilTap: (() -> Void)? {
        didSet {
            let enabled = onPencilTap != nil
            if pencilInteraction.isEnabled != enabled { pencilInteraction.isEnabled = enabled }
            if !enabled, cursorPoint != nil { showCursor(at: nil) }
        }
    }

    init() {
        super.init(frame: .zero)
        pencilInteraction.delegate = self
        pencilInteraction.isEnabled = false
        addInteraction(pencilInteraction)

        for (cursor, weight) in [(cursorOutline, 3.0), (cursorEdge, 1.25)] {
            cursor.fillColor = UIColor.clear.cgColor
            cursor.lineWidth = weight
            cursor.isHidden = true
            cursor.zPosition = 100
            layer.addSublayer(cursor)
        }
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(pencilHover(_:)))
        hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        addGestureRecognizer(hover)

        let contact = InkContactObserver()
        contact.onTouch = { [weak self] touch in
            guard let self else { return }
            let showsCursor = touch?.type == .pencil || (touch?.type == .direct && drawingPolicy == .anyInput)
            showCursor(at: showsCursor ? touch?.location(in: self) : nil)
        }
        addGestureRecognizer(contact)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init()") }

    override var undoManager: UndoManager? { inkUndoManager }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !isDrawingEnabled { selection.layoutHint() }
    }

    func configureSelection(_ mode: ChatSelectionMode?) {
        if let mode { selection.mode = mode }
        let drawingEnabled = mode == nil
        guard isDrawingEnabled != drawingEnabled else { return }
        isDrawingEnabled = drawingEnabled
        selection.setEnabled(!drawingEnabled)
    }

    func clearInkSelection() {
        if !isDrawingEnabled { selection.clear() }
    }

    func undoInk() {
        clearInkSelection()
        inkUndoManager.undo()
    }

    func replaceInk(with updated: PKDrawing) {
        let previous = drawing
        drawing = updated
        registerInkEdit(previous: previous)
    }

    func beginInkMove(keeping stationaryInk: PKDrawing) {
        drawingBeforeMove = drawing
        drawing = stationaryInk
    }

    func finishInkMove(with updated: PKDrawing? = nil) {
        guard let original = drawingBeforeMove else { return }
        drawing = updated ?? original
        drawingBeforeMove = nil
        if updated != nil { registerInkEdit(previous: original) }
    }

    private func registerInkEdit(previous: PKDrawing) {
        inkUndoManager.registerUndo(withTarget: self) { canvas in
            canvas.clearInkSelection()
            canvas.replaceInk(with: previous)
        }
        delegate?.canvasViewDrawingDidChange?(self)
    }

    func apply(_ style: ChatInkStyle) {
        let updated = style.makeTool()
        tool = updated
        cursorWidth = (updated as? PKEraserTool).map { $0.eraserType == .vector ? 14 : $0.width }
        showCursor(at: cursorPoint)
    }

    @objc private func pencilHover(_ gesture: UIHoverGestureRecognizer) {
        let active = gesture.state == .began || gesture.state == .changed
        showCursor(at: active ? gesture.location(in: self) : nil)
    }

    private func showCursor(at point: CGPoint?) {
        if cursorPoint == nil && (cursorWidth == nil || point == nil) { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard isUserInteractionEnabled, let width = cursorWidth, width > 0, let point else {
            cursorPoint = nil
            cursorOutline.isHidden = true
            cursorEdge.isHidden = true
            return
        }
        cursorPoint = point
        let path = UIBezierPath(ovalIn: CGRect(x: point.x - width / 2, y: point.y - width / 2,
                                               width: width, height: width)).cgPath
        cursorOutline.strokeColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
        cursorEdge.strokeColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
        cursorOutline.path = path
        cursorEdge.path = path
        cursorOutline.isHidden = false
        cursorEdge.isHidden = false
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        guard UIPencilInteraction.preferredTapAction != .ignore else { return }
        onPencilTap?()
    }
}

// Observe the contact without claiming it from PencilKit or the scroll view.
private final class InkContactObserver: UIGestureRecognizer {
    var onTouch: ((UITouch?) -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard event.touches(for: self)?.count == 1 else {
            onTouch?(nil)
            state = .failed
            return
        }
        onTouch?(touches.first)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?(touches.first)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?(nil)
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?(nil)
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

enum ChatInkTool: String, CaseIterable {
    case pen, pencil, highlighter, crayon, eraser, select

    var title: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .pen: "pencil.tip"
        case .pencil: "pencil"
        case .highlighter: "highlighter"
        case .crayon: "paintbrush.pointed"
        case .eraser: "eraser"
        case .select: "square.dashed"
        }
    }
}

enum ChatSelectionMode: String, CaseIterable {
    case freeform, boxed

    var title: String { rawValue.capitalized }
    var icon: String { self == .freeform ? "lasso" : "rectangle.dashed" }
}

enum ChatInkTip: String, CaseIterable {
    case round, variable, fountain

    var title: String {
        switch self {
        case .round: "Round tip"
        case .variable: "Pressure-sensitive tip"
        case .fountain: "Fountain nib"
        }
    }

    var inkType: PKInkingTool.InkType {
        switch self {
        case .round: .monoline
        case .variable: .pen
        case .fountain: .fountainPen
        }
    }
}

enum ChatInkSize: Int, CaseIterable {
    case extraFine, fine, medium, broad, extraBroad

    var title: String {
        switch self {
        case .extraFine: "Extra fine"
        case .fine: "Fine"
        case .medium: "Medium"
        case .broad: "Broad"
        case .extraBroad: "Extra broad"
        }
    }

    func width(for inkType: PKInkingTool.InkType) -> CGFloat {
        let range = inkType.validWidthRange
        let standard = inkType.defaultWidth
        switch self {
        case .extraFine: return range.lowerBound
        case .fine: return (range.lowerBound + standard) / 2
        case .medium: return standard
        case .broad: return (standard + range.upperBound) / 2
        case .extraBroad: return range.upperBound
        }
    }
}

enum ChatEraserMode: String, CaseIterable {
    case whole, partial

    var title: String { self == .whole ? "Whole stroke" : "Partial" }
}

enum ChatEraserSize: Int, CaseIterable {
    case small, medium, large

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }

    var width: CGFloat {
        let range = PKEraserTool.EraserType.fixedWidthBitmap.validWidthRange
        let largest = min(range.upperBound, max(range.lowerBound * 3, range.lowerBound + 24))
        return range.lowerBound + (largest - range.lowerBound) * CGFloat(rawValue) / 2
    }
}

struct ChatInkStyle: Equatable {
    static let automaticColor = -1

    let tool: ChatInkTool
    let tip: ChatInkTip
    let size: ChatInkSize
    let color: Int
    let opacity: Double
    var eraserMode = ChatEraserMode.whole
    var eraserSize = ChatEraserSize.medium
    var selectionMode = ChatSelectionMode.boxed

    static func clampedOpacity(_ opacity: Double) -> Double {
        guard opacity.isFinite else { return 1 }
        return min(1, max(0.1, opacity))
    }

    func makeTool() -> PKTool {
        let inkType: PKInkingTool.InkType
        switch tool {
        case .pen, .select: inkType = tip.inkType
        case .pencil: inkType = .pencil
        case .highlighter: inkType = .marker
        case .crayon: inkType = .crayon
        case .eraser:
            return eraserMode == .whole ? PKEraserTool(.vector) : PKEraserTool(.fixedWidthBitmap, width: eraserSize.width)
        }
        let ink = Self.uiColor(color).withAlphaComponent(Self.clampedOpacity(opacity))
        return PKInkingTool(inkType, color: ink, width: size.width(for: inkType))
    }

    static func uiColor(_ value: Int) -> UIColor {
        if value == automaticColor { return .label }
        return UIColor(
            red: CGFloat((value >> 16) & 255) / 255,
            green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1
        )
    }

    static func rgbValue(_ color: Color) -> Int? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        return (byte(red) << 16) | (byte(green) << 8) | byte(blue)
    }
}

enum ChatPaperPattern: String, CaseIterable {
    case plain, ruled, grid

    var title: String { rawValue.capitalized }
}

struct ChatPaperStyle: Equatable {
    static let spacingRange = 16.0...72.0
    var pattern: ChatPaperPattern
    var spacing: Double

    var lineSpacing: Double {
        guard spacing.isFinite else { return 32 }
        return min(Self.spacingRange.upperBound, max(Self.spacingRange.lowerBound, spacing))
    }
}

private enum InkToolbarEdge: String, CaseIterable {
    case top, bottom, left, right

    var vertical: Bool { self == .left || self == .right }

    func position(in bounds: CGRect) -> CGPoint {
        switch self {
        case .top: CGPoint(x: bounds.midX, y: bounds.minY)
        case .bottom: CGPoint(x: bounds.midX, y: bounds.maxY)
        case .left: CGPoint(x: bounds.minX, y: bounds.midY)
        case .right: CGPoint(x: bounds.maxX, y: bounds.midY)
        }
    }

    static func near(_ point: CGPoint, in viewport: CGSize) -> Self? {
        let distances: [(Self, CGFloat)] = [
            (.top, point.y), (.bottom, viewport.height - point.y),
            (.left, point.x), (.right, viewport.width - point.x),
        ]
        guard let (edge, distance) = distances.min(by: { $0.1 < $1.1 }), distance <= 56 else { return nil }
        return edge
    }
}

private struct InkToolbarGrip: UIViewRepresentable {
    var onDrag: (CGSize, CGPoint, UIGestureRecognizer.State) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Move drawing toolbar"
        view.accessibilityIdentifier = "ink-toolbar-handle"
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.dragged(_:)))
        pan.maximumNumberOfTouches = 1
        pan.allowedTouchTypes = [UITouch.TouchType.direct, .pencil, .indirectPointer].map {
            NSNumber(value: $0.rawValue)
        }
        view.addGestureRecognizer(pan)
        return view
    }

    func makeCoordinator() -> Coordinator { Coordinator(onDrag: onDrag) }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onDrag = onDrag
    }

    final class Coordinator: NSObject {
        var onDrag: (CGSize, CGPoint, UIGestureRecognizer.State) -> Void

        init(onDrag: @escaping (CGSize, CGPoint, UIGestureRecognizer.State) -> Void) {
            self.onDrag = onDrag
        }

        @objc func dragged(_ pan: UIPanGestureRecognizer) {
            guard let window = pan.view?.window else { return }
            let translation = pan.translation(in: window)
            onDrag(CGSize(width: translation.x, height: translation.y), pan.location(in: window), pan.state)
        }
    }
}

struct ChatInkToolbar: View {
    @Binding var tool: ChatInkTool
    @Binding var tip: ChatInkTip
    @Binding var size: ChatInkSize
    @Binding var color: Int
    @Binding var opacity: Double
    @Binding var fingerInk: Bool
    @Binding var eraserMode: ChatEraserMode
    @Binding var eraserSize: ChatEraserSize
    @Binding var selectionMode: ChatSelectionMode
    let canUndo: Bool
    let onUndo: () -> Void
    var automaticInkColor: UIColor = .label
    var paper: Binding<ChatPaperStyle>?
    var textTool: Binding<Bool>?

    @State private var showingSettings = false
    @State private var showingPaper = false
    @State private var optionsVisible = false
    @State private var selectionOptionsVisible = true
    @State private var drag: CGSize?
    @State private var dragLocation: CGPoint?
    @State private var viewport = CGRect.zero
    @AppStorage("inkToolbarDock") private var dock = ""
    @AppStorage("inkToolbarHorizontalPosition") private var horizontalPosition = 0.5
    @AppStorage("inkToolbarVerticalPosition") private var verticalPosition = 0.0

    private let palette = [
        ("Automatic ink", ChatInkStyle.automaticColor),
        ("Blue ink", 0x2477DB),
        ("Red ink", 0xD44D58),
        ("Green ink", 0x138765),
        ("Yellow ink", 0xE8A924),
    ]

    private let inset: CGFloat = 8

    var body: some View {
        let edge = InkToolbarEdge(rawValue: dock)
        let target = dragLocation.flatMap { InkToolbarEdge.near($0, in: viewport.size) }
        let vertical = (target ?? edge)?.vertical == true
        let fullLength: CGFloat = (paper == nil ? 414 : 458) + (textTool == nil ? 0 : 44)
        let homeSize = barSize(vertical: edge?.vertical == true, fullLength: fullLength)
        let size = barSize(vertical: vertical, fullLength: fullLength)
        let bounds = movementBounds(for: size)
        let home = barCenter(for: edge, in: movementBounds(for: homeSize))
        // Keep the grip under the pointer as the tools switch between a row and a column.
        let x = home.x + (drag?.width ?? 0) + (size.width - homeSize.width) / 2
        let y = home.y + (drag?.height ?? 0) + (size.height - homeSize.height) / 2
        let center = CGPoint(x: clamped(x, from: bounds.minX, to: bounds.maxX),
                             y: clamped(y, from: bounds.minY, to: bounds.maxY))

        let selection = tool
        let showOptions = drag == nil && textTool?.wrappedValue != true
            && (selection == .select ? selectionOptionsVisible : optionsVisible)
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))

        ZStack {
            if drag != nil {
                let guides = CGRect(origin: .zero, size: viewport.size).insetBy(dx: 8, dy: 8)
                ForEach(InkToolbarEdge.allCases, id: \.self) { guide in
                    Capsule()
                        .fill(guide == target ? BoardPalette.accent : BoardPalette.control.opacity(0.4))
                        .frame(width: guide.vertical ? 8 : 72, height: guide.vertical ? 72 : 8)
                        .position(guide.position(in: guides))
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            if showOptions {
                optionsPanel(for: selection, in: viewport.size, beside: center, barSize: size, edge: edge)
            }
            layout {
                Image(systemName: "line.3.horizontal")
                    .rotationEffect(.degrees(vertical ? 90 : 0))
                    .foregroundStyle(.secondary)
                    .frame(width: vertical ? 44 : 40, height: vertical ? 40 : 44)
                    .boardPanel(in: Capsule())
                    .accessibilityHidden(true)
                    .overlay {
                        InkToolbarGrip { translation, location, state in
                            updateDrag(translation, location: location, state: state, home: home, fullLength: fullLength)
                        }
                    }
                if (vertical ? size.height : size.width) == fullLength {
                    toolGroup(vertical: vertical, selection: selection)
                } else {
                    ScrollView(vertical ? .vertical : .horizontal) { toolGroup(vertical: vertical, selection: selection) }
                        .scrollIndicators(.hidden)
                }
            }
            .buttonStyle(.plain)
            .frame(width: size.width, height: size.height)
            .position(center)
            .animation(.easeInOut(duration: 0.15), value: vertical)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            viewport = frame
        }
        .onChange(of: tool) { _, tool in
            if tool == .select { selectionOptionsVisible = true }
        }
    }

    private func updateDrag(_ translation: CGSize, location: CGPoint, state: UIGestureRecognizer.State,
                            home: CGPoint, fullLength: CGFloat) {
        switch state {
        case .began, .changed:
            drag = translation
            dragLocation = CGPoint(x: location.x - viewport.minX, y: location.y - viewport.minY)
        case .ended:
            let point = CGPoint(x: location.x - viewport.minX, y: location.y - viewport.minY)
            let edge = InkToolbarEdge.near(point, in: viewport.size)
            if edge == nil {
                // A side dock becomes horizontal when dropped back into the page.
                let width = min(max(1, viewport.width - 2 * inset), fullLength)
                let spanX = max(0, viewport.width - width - 2 * inset)
                let spanY = max(0, viewport.height - 44 - 2 * inset)
                if spanX > 0 {
                    horizontalPosition = clamped(home.x + translation.width - inset - width / 2,
                                                 from: 0, to: spanX) / spanX
                }
                if spanY > 0 {
                    verticalPosition = clamped(home.y + translation.height - inset - 22,
                                               from: 0, to: spanY) / spanY
                }
            }
            withAnimation(.easeOut(duration: 0.2)) {
                dock = edge?.rawValue ?? ""
                drag = nil
                dragLocation = nil
            }
        case .cancelled, .failed:
            drag = nil
            dragLocation = nil
        default:
            break
        }
    }

    private func barCenter(for edge: InkToolbarEdge?, in bounds: CGRect) -> CGPoint {
        edge?.position(in: bounds) ?? CGPoint(x: bounds.minX + bounds.width * horizontalPosition,
                                             y: bounds.minY + bounds.height * verticalPosition)
    }

    private func barSize(vertical: Bool, fullLength: CGFloat) -> CGSize {
        let available = vertical ? viewport.height : viewport.width
        let length = min(max(1, available - 2 * inset), fullLength)
        return CGSize(width: vertical ? 44 : length, height: vertical ? length : 44)
    }

    private func movementBounds(for size: CGSize) -> CGRect {
        CGRect(x: inset + size.width / 2, y: inset + size.height / 2,
               width: max(0, viewport.width - size.width - 2 * inset),
               height: max(0, viewport.height - size.height - 2 * inset))
    }

    private func clamped(_ value: CGFloat, from lower: CGFloat, to upper: CGFloat) -> CGFloat {
        min(max(lower, upper), max(lower, value))
    }

    private func optionsPanel(for selection: ChatInkTool, in viewport: CGSize, beside bar: CGPoint,
                              barSize: CGSize, edge: InkToolbarEdge?) -> some View {
        let vertical = edge?.vertical == true
        let gap: CGFloat = 5
        let eraserLength: CGFloat = if vertical {
            eraserMode == .partial ? 232 : 100
        } else {
            eraserMode == .partial ? 318 : 178
        }
        let fullLength: CGFloat = switch selection {
        case .select: vertical ? 94 : 236
        case .eraser: eraserLength
        default: 546
        }
        let available = (vertical ? viewport.height : viewport.width) - 2 * inset
        let length = min(max(1, available), fullLength)
        let stacked = !vertical && selection != .eraser && selection != .select && length < fullLength
        let width: CGFloat = vertical ? (selection == .select ? 124 : 44) : length
        let height: CGFloat = vertical ? length : stacked ? 93 : 44
        let x = switch edge {
        case .left: bar.x + barSize.width / 2 + gap + width / 2
        case .right: bar.x - barSize.width / 2 - gap - width / 2
        default: clamped(bar.x, from: inset + width / 2, to: viewport.width - inset - width / 2)
        }
        let separation = (barSize.height + height) / 2 + gap
        let opensBelow = edge != .bottom && bar.y + separation + height / 2 <= viewport.height - inset
        let y = vertical ? clamped(bar.y, from: inset + height / 2, to: viewport.height - inset - height / 2)
                     : bar.y + (opensBelow ? separation : -separation)

        return Group {
            if selection == .select {
                selectionButtons(vertical: vertical)
            } else if selection == .eraser {
                if length < fullLength {
                    ScrollView(vertical ? .vertical : .horizontal) { eraserButtons(vertical: vertical) }
                        .scrollIndicators(.hidden)
                } else {
                    eraserButtons(vertical: vertical)
                }
            } else if vertical {
                if length < fullLength {
                    ScrollView(.vertical) { strokeOptions(vertical: true) }.scrollIndicators(.hidden)
                } else {
                    strokeOptions(vertical: true)
                }
            } else if stacked {
                VStack(spacing: gap) {
                    if width < 270 {
                        ScrollView(.horizontal) { colorButtons(vertical: false) }.scrollIndicators(.hidden)
                        ScrollView(.horizontal) { widthButtons(vertical: false) }.scrollIndicators(.hidden)
                    } else {
                        colorButtons(vertical: false)
                        widthButtons(vertical: false)
                    }
                }
            } else {
                strokeOptions(vertical: false)
            }
        }
        .buttonStyle(.plain)
        .frame(width: width, height: height, alignment: .leading)
        .position(x: x, y: y)
    }

    private func toolGroup(vertical: Bool, selection: ChatInkTool) -> some View {
        let groups = vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        let controls = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let textSelected = textTool?.wrappedValue == true
        return groups {
            controls {
                ForEach(ChatInkTool.allCases, id: \.self) { kind in
                    let selected = !textSelected && selection == kind
                    Button {
                        textTool?.wrappedValue = false
                        if tool == kind && !textSelected {
                            if kind == .select { selectionOptionsVisible.toggle() }
                            else { optionsVisible.toggle() }
                        } else {
                            tool = kind
                        }
                    } label: {
                        Image(systemName: kind.icon)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(selected ? BoardPalette.accent : BoardPalette.control)
                            .frame(width: 44, height: 44)
                            .background(selected ? BoardPalette.selected : .clear, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(kind.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityHint(selected ? "Tap to show or hide tool options." : "")
                }
                if let textTool {
                    Button {
                        textTool.wrappedValue.toggle()
                    } label: {
                        Image(systemName: "textformat")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(textSelected ? BoardPalette.accent : BoardPalette.control)
                            .frame(width: 44, height: 44)
                            .background(textSelected ? BoardPalette.selected : .clear, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Text")
                    .accessibilityHint("Tap the canvas to place a note.")
                    .accessibilityAddTraits(textSelected ? .isSelected : [])
                }
            }
            .padding(vertical ? .vertical : .horizontal, 3)
            .boardPanel(in: Capsule())

            controls {
                Button("Undo stroke", systemImage: "arrow.uturn.backward", action: onUndo)
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .disabled(!canUndo)
                Button {
                    fingerInk.toggle()
                } label: {
                    Image(systemName: "hand.draw")
                        .frame(width: 44, height: 44)
                        .background(fingerInk ? BoardPalette.selected : .clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Draw with finger")
                .accessibilityAddTraits(fingerInk ? .isSelected : [])
                .accessibilityHint("Use two fingers to scroll while finger drawing is on.")
                if let paper {
                    Button {
                        showingPaper = true
                    } label: {
                        Image(systemName: "square.grid.2x2").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Paper")
                    .popover(isPresented: $showingPaper) {
                        paperSettings(paper)
                            .presentationCompactAdaptation(.popover)
                    }
                }
            }
            .padding(vertical ? .vertical : .horizontal, 3)
            .boardPanel(in: Capsule())
        }
    }

    private func selectionButtons(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(ChatSelectionMode.allCases, id: \.self) { mode in
                Button {
                    selectionMode = mode
                } label: {
                    Label(mode.title, systemImage: mode.icon)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selectionMode == mode ? BoardPalette.selected : .clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selectionMode == mode ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .boardPanel(in: RoundedRectangle(cornerRadius: vertical ? 14 : 22))
    }

    private func strokeOptions(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            colorButtons(vertical: vertical)
            widthButtons(vertical: vertical)
        }
    }

    private func eraserButtons(vertical: Bool) -> some View {
        let groups = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        let sizes = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return groups {
            if eraserMode == .partial {
                sizes {
                    ForEach(ChatEraserSize.allCases, id: \.self) { size in
                        Button {
                            eraserSize = size
                        } label: {
                            Circle()
                                .strokeBorder(.primary, lineWidth: 1.5)
                                .frame(width: 8 + CGFloat(size.rawValue) * 6, height: 8 + CGFloat(size.rawValue) * 6)
                                .frame(width: 44, height: 44)
                                .background(eraserSize == size ? BoardPalette.selected : .clear, in: Capsule())
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("\(size.title) eraser")
                        .accessibilityAddTraits(eraserSize == size ? .isSelected : [])
                    }
                }
            }
            if vertical {
                ForEach(ChatEraserMode.allCases, id: \.self) { mode in
                    Button {
                        eraserMode = mode
                    } label: {
                        Image(systemName: mode == .whole ? "eraser.fill" : "eraser")
                            .frame(width: 44, height: 44)
                            .background(eraserMode == mode ? BoardPalette.selected : .clear, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(mode.title)
                    .accessibilityAddTraits(eraserMode == mode ? .isSelected : [])
                }
            } else {
                Picker("Eraser mode", selection: $eraserMode) {
                    ForEach(ChatEraserMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 166)
            }
        }
        .padding(vertical ? .vertical : .horizontal, 6)
        .boardPanel(in: Capsule())
    }

    private func colorButtons(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(palette, id: \.1) { name, value in
                Button {
                    color = value
                } label: {
                    Circle()
                        .fill(swatch(for: value))
                        .overlay { Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 1) }
                        .frame(width: 20, height: 20)
                        .padding(4)
                        .overlay { Circle().strokeBorder(color == value ? Color.accentColor : .clear, lineWidth: 2) }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(name)
                .accessibilityAddTraits(color == value ? .isSelected : [])
            }
            ColorPicker("Custom ink color", selection: customColor, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 44, height: 44)
        }
        .padding(vertical ? .vertical : .horizontal, 3)
        .boardPanel(in: Capsule())
        .disabled(tool == .eraser)
    }

    private func widthButtons(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(ChatInkSize.allCases, id: \.self) { width in
                Button {
                    size = width
                } label: {
                    Capsule()
                        .fill(swatch(for: color).opacity(strokeOpacity))
                        .frame(width: 19, height: 2 + CGFloat(width.rawValue) * 2)
                        .frame(width: 44, height: 44)
                        .background(size == width ? BoardPalette.selected : .clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(width.title)
                .accessibilityIdentifier("ink-width-\(width.rawValue)")
                .accessibilityAddTraits(size == width ? .isSelected : [])
            }
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Stroke settings")
            .accessibilityValue("\(tip.title), \(opacityPercent)")
            .popover(isPresented: $showingSettings) {
                strokeSettings
                    .presentationCompactAdaptation(.popover)
            }
        }
        .padding(vertical ? .vertical : .horizontal, 3)
        .boardPanel(in: Capsule())
        .disabled(tool == .eraser)
    }

    private var strokeSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Stroke settings").font(.headline)
                Spacer()
                Button("Done") { showingSettings = false }
            }
            if tool == .pen {
                ForEach(ChatInkTip.allCases, id: \.self) { choice in
                    Button {
                        tip = choice
                    } label: {
                        HStack {
                            Text(choice.title)
                            Spacer()
                            if tip == choice { Image(systemName: "checkmark") }
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(tip == choice ? .isSelected : [])
                }
                Divider()
            }
            LabeledContent("Opacity", value: opacityPercent)
                .monospacedDigit()
            Slider(value: Binding(get: { strokeOpacity }, set: { opacity = $0 }), in: 0.1...1, step: 0.05) {
                Text("Opacity")
            }
            .accessibilityValue(opacityPercent)
            Capsule()
                .fill(swatch(for: color).opacity(strokeOpacity))
                .frame(height: 2 + CGFloat(size.rawValue) * 2)
                .frame(height: 18)
                .accessibilityHidden(true)
        }
        .padding(16)
        .frame(width: 255)
    }

    private func paperSettings(_ paper: Binding<ChatPaperStyle>) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Paper").font(.headline)
                Spacer()
                Button("Done") { showingPaper = false }
            }
            Picker("Paper pattern", selection: paper.pattern) {
                ForEach(ChatPaperPattern.allCases, id: \.self) { pattern in
                    Text(pattern.title).tag(pattern)
                }
            }
            .pickerStyle(.segmented)
            if paper.wrappedValue.pattern != .plain {
                LabeledContent("Spacing", value: "\(Int(paper.wrappedValue.lineSpacing)) pt")
                    .monospacedDigit()
                Slider(value: Binding(get: { paper.wrappedValue.lineSpacing }, set: { paper.spacing.wrappedValue = $0 }),
                       in: ChatPaperStyle.spacingRange, step: 4) {
                    Text("Paper spacing")
                }
            }
        }
        .padding(16)
        .frame(width: 255)
    }

    private var strokeOpacity: Double {
        ChatInkStyle.clampedOpacity(opacity)
    }

    private var opacityPercent: String {
        strokeOpacity.formatted(.percent.precision(.fractionLength(0)))
    }

    private func swatch(for value: Int) -> Color {
        Color(uiColor: value == ChatInkStyle.automaticColor ? automaticInkColor : ChatInkStyle.uiColor(value))
    }

    private var customColor: Binding<Color> {
        Binding(
            get: { swatch(for: color) },
            set: { if let value = ChatInkStyle.rgbValue($0) { color = value } }
        )
    }
}

struct ConversationCanvas: Codable {
    struct Note: Codable {
        let id: UUID
        let source: String
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
    }

    struct MessagePlacement: Codable {
        let minimumTop: CGFloat
        let dx: CGFloat
        let dy: CGFloat
    }

    var notes: [Note] = []
    var placements: [String: MessagePlacement] = [:]
    var lastMessageID: String?

    private enum CodingKeys: String, CodingKey {
        case notes, lastMessageID
        case placements = "replies"
    }
}

struct ConversationInkStore {
    let namespace: String
    let projectID: String?
    let conversationID: String

    var hasSavedDrawing: Bool { FileManager.default.fileExists(atPath: path.path) }

    func loadCanvas() throws -> ConversationCanvas {
        do {
            return try JSONDecoder().decode(ConversationCanvas.self, from: Data(contentsOf: canvasPath))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return ConversationCanvas()
        }
    }

    func saveCanvas(_ canvas: ConversationCanvas) throws {
        try FileManager.default.createDirectory(at: canvasPath.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(canvas).write(to: canvasPath, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private var canvasPath: URL { path.deletingPathExtension().appendingPathExtension("canvas.json") }

    func load() throws -> PKDrawing {
        do {
            return try PKDrawing(data: Data(contentsOf: path))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return PKDrawing()
        }
    }

    func save(_ drawing: PKDrawing) throws {
        let destination = path
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try drawing.dataRepresentation().write(to: destination, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    func loadPaperHeight() -> CGFloat {
        let metadata = path.deletingPathExtension().appendingPathExtension("paper")
        guard let data = try? Data(contentsOf: metadata),
              let height = try? JSONDecoder().decode(CGFloat.self, from: data),
              height.isFinite, height > 0 else { return 0 }
        return height
    }

    func savePaperHeight(_ height: CGFloat) throws {
        let metadata = path.deletingPathExtension().appendingPathExtension("paper")
        try FileManager.default.createDirectory(at: metadata.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(height).write(to: metadata, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private var path: URL {
        let parts = [namespace, projectID ?? "", conversationID]
        let input = parts.map { "\($0.utf8.count):\($0)" }.joined()
        let key = SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory
            .appendingPathComponent("ConversationInk-v1", isDirectory: true)
            .appendingPathComponent(key + ".drawing")
    }
}
