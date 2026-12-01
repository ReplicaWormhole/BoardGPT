import PencilKit
import UniformTypeIdentifiers

extension PKStroke {
    func clipped(to rect: CGRect) -> PKStroke? {
        guard rect.intersects(renderBounds) else { return nil }
        if rect.contains(renderBounds) { return self }
        return clipped(to: CGPath(rect: rect, transform: nil))
    }

    func clipped(to region: CGPath) -> PKStroke? {
        let bounds = region.boundingBoxOfPath
        guard !bounds.isEmpty, bounds.intersects(renderBounds) else { return nil }
        var inverse = transform.inverted()
        guard let crop = region.copy(using: &inverse) else { return nil }
        let path = mask.map { crop.intersection($0.cgPath, using: $0.usesEvenOddFillRule ? .evenOdd : .winding) } ?? crop
        guard !path.isEmpty else { return nil }
        let clipped = PKStroke(ink: ink, path: self.path, transform: transform,
                               mask: UIBezierPath(cgPath: path), randomSeed: randomSeed)
        // A diagonal or curved stroke can have bounds inside the box without rendering there.
        let visibleBounds = clipped.renderBounds.intersection(bounds)
        guard !visibleBounds.isEmpty else { return nil }
        let region = visibleBounds.integral
        let scale = min(1, 512 / max(region.width, region.height))
        let rgba = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let image = PKDrawing(strokes: [clipped]).image(from: region, scale: scale).cgImage,
              let bitmap = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: rgba),
              let pixels = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        for row in 0..<image.height {
            let start = pixels.advanced(by: row * bitmap.bytesPerRow)
            if stride(from: 3, to: image.width * 4, by: 4).contains(where: { start[$0] != 0 }) { return clipped }
        }
        return nil
    }
}

private final class InkSelectionDrag: UIPanGestureRecognizer {
    private(set) var origin: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if origin == nil { origin = touches.first?.location(in: view) }
        super.touchesBegan(touches, with: event)
    }

    override func reset() {
        super.reset()
        origin = nil
    }
}

final class InkSelection: NSObject, UIGestureRecognizerDelegate, UIEditMenuInteractionDelegate {
    private static var copiedInk: (drawing: PKDrawing, changeCount: Int)?

    private weak var canvas: PencilInkCanvas?
    private let outline = CAShapeLayer()
    private let movePreview = CALayer()
    private let cropHint = UILabel()
    private lazy var menu = UIEditMenuInteraction(delegate: self)
    private lazy var drag = InkSelectionDrag(target: self, action: #selector(dragged(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
    private lazy var hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
    private var selected = IndexSet()
    private var selectionBounds = CGRect.null
    private var start: CGPoint?
    private var lasso: CGMutablePath?
    private var moving = false
    private var cropping = false
    var mode = ChatSelectionMode.boxed {
        didSet { if oldValue != mode { clear() } }
    }

    private var page: CGRect {
        guard let canvas else { return .zero }
        return CGRect(origin: .zero, size: canvas.isScrollEnabled ? canvas.contentSize : canvas.bounds.size)
    }

    init(canvas: PencilInkCanvas) {
        self.canvas = canvas
        super.init()
        drag.maximumNumberOfTouches = 1
        tap.require(toFail: hold)
        for gesture in [drag, tap, hold] {
            gesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue),
                                         NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            gesture.isEnabled = false
            gesture.delegate = self
            canvas.addGestureRecognizer(gesture)
        }
        canvas.addInteraction(menu)

        movePreview.zPosition = 100
        canvas.layer.addSublayer(movePreview)
        outline.strokeColor = UIColor.systemBlue.cgColor
        outline.fillColor = UIColor.systemBlue.withAlphaComponent(0.08).cgColor
        outline.lineWidth = 1.5
        outline.lineDashPattern = [5, 3]
        outline.zPosition = 101
        canvas.layer.addSublayer(outline)

        cropHint.text = "Draw a box around the ink to keep"
        cropHint.font = .preferredFont(forTextStyle: .subheadline)
        cropHint.textAlignment = .center
        cropHint.textColor = .label
        cropHint.backgroundColor = .secondarySystemBackground
        cropHint.layer.cornerRadius = 8
        cropHint.layer.masksToBounds = true
        cropHint.layer.zPosition = 102
        cropHint.isHidden = true
        canvas.addSubview(cropHint)
    }

    func setEnabled(_ enabled: Bool) {
        guard drag.isEnabled != enabled else { return }
        drag.isEnabled = enabled
        tap.isEnabled = enabled
        hold.isEnabled = enabled
        if !enabled { clear() }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard let canvas, let view = other.view, view === canvas || view.isDescendant(of: canvas),
              other !== tap, other !== hold else { return false }
        // PencilKit has its own edit menu for taps on the canvas.
        return other is UITapGestureRecognizer || other is UILongPressGestureRecognizer
    }

    func layoutHint() {
        guard let canvas, !cropHint.isHidden else { return }
        let visible = canvas.bounds.insetBy(dx: 8, dy: 8)
        let size = cropHint.intrinsicContentSize
        let width = max(0, min(visible.width, size.width + 20))
        let height = size.height + 12
        let top = max(visible.minY, min(visible.minY + 50, visible.maxY - height))
        cropHint.frame = CGRect(x: visible.midX - width / 2, y: top, width: width, height: height)
    }

    func clear() {
        canvas?.finishInkMove()
        selected.removeAll()
        selectionBounds = .null
        start = nil
        lasso = nil
        moving = false
        setCropping(false)
        movePreview.contents = nil
        showOutline(selectionBounds)
        menu.dismissMenu()
    }

    private func setCropping(_ active: Bool) {
        cropping = active
        cropHint.isHidden = !active
        if active {
            layoutHint()
            UIAccessibility.post(notification: .announcement, argument: cropHint.text)
        }
    }

    private func showOutline(_ rect: CGRect, crop: Bool = false) {
        showOutline(rect.isNull ? nil : CGPath(rect: rect, transform: nil), crop: crop)
    }

    private func showOutline(_ path: CGPath?, crop: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let color: UIColor = crop ? .systemOrange : .systemBlue
        outline.strokeColor = color.cgColor
        outline.fillColor = color.withAlphaComponent(0.08).cgColor
        outline.path = path
        CATransaction.commit()
    }

    @objc private func dragged(_ gesture: InkSelectionDrag) {
        guard let canvas else { return }
        let point = gesture.location(in: canvas)
        if gesture.state == .began {
            menu.dismissMenu()
            guard let origin = gesture.origin else { return }
            start = origin
            moving = !cropping && selectionBounds.contains(origin)
            if !moving, !cropping, mode == .freeform {
                let path = CGMutablePath()
                path.move(to: origin)
                lasso = path
            }
            if moving {
                let drawing = canvas.drawing
                guard let image = image(of: selectedDrawing(in: drawing))?.cgImage else {
                    moving = false
                    start = nil
                    return
                }
                movePreview.contents = image
                let stationary = drawing.strokes.enumerated().compactMap { selected.contains($0.offset) ? nil : $0.element }
                canvas.beginInkMove(keeping: PKDrawing(strokes: stationary))
            }
        }
        guard let start else { return }
        if gesture.state == .began || gesture.state == .changed || gesture.state == .ended {
            lasso?.addLine(to: point)
        }
        let box = CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                         width: abs(point.x - start.x), height: abs(point.y - start.y)).intersection(page)
        let inkBounds = selectionBounds.insetBy(dx: 6, dy: 6)
        let translation = CGPoint(x: point.x - start.x, y: point.y - start.y)
        let offset = moving ? boundedMove(translation, for: inkBounds, in: page) : .zero
        switch gesture.state {
        case .began, .changed:
            if moving {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                movePreview.frame = inkBounds.offsetBy(dx: offset.x, dy: offset.y)
                CATransaction.commit()
                showOutline(selectionBounds.offsetBy(dx: offset.x, dy: offset.y))
            } else if let lasso {
                showOutline(lasso.copy())
            } else {
                showOutline(box, crop: cropping)
            }
        case .ended:
            let drawing = canvas.drawing
            if moving, let original = canvas.drawingBeforeMove {
                if offset == .zero {
                    canvas.finishInkMove()
                } else {
                    let transform = CGAffineTransform(translationX: offset.x, y: offset.y)
                    let moved = selectedDrawing(in: original).transformed(using: transform)
                    var strokes = original.strokes
                    for (index, stroke) in zip(selected, moved.strokes) { strokes[index] = stroke }
                    canvas.finishInkMove(with: PKDrawing(strokes: strokes))
                }
            } else if cropping {
                crop(to: box, in: drawing)
                setCropping(false)
            } else {
                let strokes = drawing.strokes
                if let lasso {
                    lasso.closeSubpath()
                    selected = IndexSet(strokes.indices.filter { strokes[$0].clipped(to: lasso) != nil })
                } else {
                    selected = IndexSet(strokes.indices.filter { strokes[$0].clipped(to: box) != nil })
                }
            }
            updateBounds(in: canvas.drawing)
            fallthrough
        case .cancelled, .failed:
            canvas.finishInkMove()
            self.start = nil
            lasso = nil
            moving = false
            movePreview.contents = nil
            showOutline(selectionBounds, crop: cropping)
        default:
            break
        }
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard let canvas else { return }
        let point = gesture.location(in: canvas)
        if cropping {
            setCropping(false)
            showOutline(selectionBounds)
        } else if selectionBounds.contains(point) {
            menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
        } else {
            clear()
        }
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, !cropping, let canvas else { return }
        let point = gesture.location(in: canvas)
        if selectionBounds.contains(point) || Self.copiedInk?.changeCount == UIPasteboard.general.changeCount {
            menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
        }
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        if selectionBounds.contains(configuration.sourcePoint) {
            var actions = [
                UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.copy() },
                UIAction(title: "Crop", image: UIImage(systemName: "crop")) { [weak self] _ in
                    self?.setCropping(true)
                    if let self { showOutline(selectionBounds, crop: true) }
                },
            ]
            if let ask = canvas?.onAskAboutInk {
                let bounds = selectionBounds
                actions.append(UIAction(title: "Ask about this drawing", image: UIImage(systemName: "text.bubble")) { _ in
                    ask(bounds)
                })
            }
            return UIMenu(children: actions)
        }
        return UIMenu(children: [
            UIAction(title: "Paste", image: UIImage(systemName: "clipboard")) { [weak self] _ in
                self?.paste(at: configuration.sourcePoint)
            },
        ])
    }

    private func selectedDrawing(in drawing: PKDrawing) -> PKDrawing {
        let strokes = drawing.strokes
        return PKDrawing(strokes: selected.map { strokes[$0] })
    }

    private func crop(to box: CGRect, in drawing: PKDrawing) {
        guard !box.isEmpty else { return }
        var cropped: [PKStroke] = []
        var kept = IndexSet()
        var changed = false
        for (index, stroke) in drawing.strokes.enumerated() {
            if selected.contains(index) {
                changed = changed || !box.contains(stroke.renderBounds)
                guard let clipped = stroke.clipped(to: box) else { continue }
                kept.insert(cropped.count)
                cropped.append(clipped)
            } else {
                cropped.append(stroke)
            }
        }
        guard changed, !kept.isEmpty else { return }
        selected = kept
        canvas?.replaceInk(with: PKDrawing(strokes: cropped))
    }

    private func updateBounds(in drawing: PKDrawing) {
        let bounds = selectedDrawing(in: drawing).bounds
        selectionBounds = bounds.isNull ? .null : bounds.insetBy(dx: -6, dy: -6)
        showOutline(selectionBounds)
    }

    private func copy() {
        guard let canvas, !selected.isEmpty else { return }
        let drawing = selectedDrawing(in: canvas.drawing)
        let pasteboard = UIPasteboard.general
        guard let data = image(of: drawing)?.pngData() else { return }
        // The device clipboard gets only the visible ink. Editable strokes can retain masked geometry.
        pasteboard.setItems([[UTType.png.identifier: data]], options: [.localOnly: true])
        Self.copiedInk = (drawing, pasteboard.changeCount)
    }

    private func paste(at point: CGPoint) {
        guard let canvas, let copy = Self.copiedInk, copy.changeCount == UIPasteboard.general.changeCount else { return }
        let copied = copy.drawing
        guard !page.isEmpty else { return }
        let scale = min(1, page.width / copied.bounds.width, page.height / copied.bounds.height)
        let fitted = copied.transformed(using: CGAffineTransform(scaleX: scale, y: scale))
        let bounds = fitted.bounds
        let x = min(max(point.x - bounds.width / 2, page.minX), page.maxX - bounds.width)
        let y = min(max(point.y - bounds.height / 2, page.minY), page.maxY - bounds.height)
        let pasted = fitted.transformed(using: CGAffineTransform(translationX: x - bounds.minX, y: y - bounds.minY))
        let strokes = canvas.drawing.strokes
        canvas.replaceInk(with: PKDrawing(strokes: strokes + pasted.strokes))
        selected = IndexSet(strokes.count..<(strokes.count + pasted.strokes.count))
        updateBounds(in: canvas.drawing)
    }

    private func image(of drawing: PKDrawing) -> UIImage? {
        let rect = drawing.bounds
        guard !rect.isEmpty else { return nil }
        return drawing.image(from: rect, scale: min(2, 2048 / max(rect.width, rect.height)))
    }

    private func boundedMove(_ offset: CGPoint, for rect: CGRect, in page: CGRect) -> CGPoint {
        CGPoint(x: min(max(offset.x, min(0, page.minX - rect.minX)), max(0, page.maxX - rect.maxX)),
                y: min(max(offset.y, min(0, page.minY - rect.minY)), max(0, page.maxY - rect.maxY)))
    }
}
