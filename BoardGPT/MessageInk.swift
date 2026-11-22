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
                            erasing: erasing,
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
    let erasing: Bool
    let fingerDrawing: Bool
    let darkPaper: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.delegate = context.coordinator
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = "Drawing canvas"
        canvas.accessibilityIdentifier = "message-ink-canvas"
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onDrawing = { drawing = $0 }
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

enum ChatInkTool: String, CaseIterable {
    case pen, pencil, highlighter, eraser

    var title: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .pen: "pencil.tip"
        case .pencil: "pencil"
        case .highlighter: "highlighter"
        case .eraser: "eraser"
        }
    }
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

struct ChatInkStyle: Equatable {
    static let automaticColor = -1

    let tool: ChatInkTool
    let tip: ChatInkTip
    let size: ChatInkSize
    let color: Int

    func makeTool() -> PKTool {
        let inkType: PKInkingTool.InkType
        switch tool {
        case .pen: inkType = tip.inkType
        case .pencil: inkType = .pencil
        case .highlighter: inkType = .marker
        case .eraser: return PKEraserTool(.vector)
        }
        return PKInkingTool(inkType, color: Self.uiColor(color), width: size.width(for: inkType))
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

struct ChatInkToolbar: View {
    @Binding var tool: ChatInkTool
    @Binding var tip: ChatInkTip
    @Binding var size: ChatInkSize
    @Binding var color: Int
    @Binding var fingerInk: Bool
    let canUndo: Bool
    let onUndo: () -> Void

    private let palette = [
        ("Automatic ink", ChatInkStyle.automaticColor),
        ("Blue ink", 0x2477DB),
        ("Red ink", 0xD44D58),
        ("Green ink", 0x138765),
        ("Yellow ink", 0xE8A924),
    ]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            controls
            ScrollView(.horizontal) { controls }
                .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var controls: some View {
        HStack(spacing: 4) {
            ForEach(ChatInkTool.allCases, id: \.self) { kind in
                Button {
                    tool = kind
                } label: {
                    Image(systemName: kind.icon)
                        .frame(width: 44, height: 44)
                        .background(tool == kind ? Color.accentColor.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 9))
                }
                .accessibilityLabel(kind.title)
                .accessibilityAddTraits(tool == kind ? .isSelected : [])
            }

            Divider().frame(height: 24)
            Menu {
                if tool == .pen {
                    Picker("Tip shape", selection: $tip) {
                        ForEach(ChatInkTip.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Picker("Stroke size", selection: $size) {
                    ForEach(ChatInkSize.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } label: {
                Image(systemName: "lineweight")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Tip and size")
            .accessibilityValue(tool == .pen ? "\(tip.title), \(size.title)" : size.title)
            .disabled(tool == .eraser)

            HStack(spacing: 0) {
                ForEach(palette, id: \.1) { name, value in
                    Button {
                        color = value
                    } label: {
                        Circle()
                            .fill(Color(uiColor: ChatInkStyle.uiColor(value)))
                            .frame(width: 20, height: 20)
                            .padding(4)
                            .overlay { Circle().strokeBorder(color == value ? Color.accentColor : .clear, lineWidth: 2) }
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(color == value ? .isSelected : [])
                }
                ColorPicker("Custom ink color", selection: customColor, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 44, height: 44)
            }
            .disabled(tool == .eraser)

            Divider().frame(height: 24)
            Button("Undo stroke", systemImage: "arrow.uturn.backward", action: onUndo)
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .disabled(!canUndo)
            Button {
                fingerInk.toggle()
            } label: {
                Image(systemName: "hand.draw")
                    .frame(width: 44, height: 44)
                    .background(fingerInk ? Color.accentColor.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("Draw with finger")
            .accessibilityAddTraits(fingerInk ? .isSelected : [])
            .accessibilityHint("Use two fingers to scroll while finger drawing is on.")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    private var customColor: Binding<Color> {
        Binding(
            get: { Color(uiColor: ChatInkStyle.uiColor(color)) },
            set: { if let value = ChatInkStyle.rgbValue($0) { color = value } }
        )
    }
}

struct ConversationInkStore {
    let namespace: String
    let projectID: String?
    let conversationID: String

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

    private var path: URL {
        let parts = [namespace, projectID ?? "", conversationID]
        let input = parts.map { "\($0.utf8.count):\($0)" }.joined()
        let key = SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory
            .appendingPathComponent("ConversationInk-v1", isDirectory: true)
            .appendingPathComponent(key + ".drawing")
    }
}
