import PDFKit
import SwiftUI

struct PDFReadingView: UIViewRepresentable {
    let document: PDFDocument
    let library: PDFMarkupLibrary
    let item: PDFMarkup
    let pageNumber: Int
    let match: PDFSelection?
    let onPage: (Int) -> Void
    let onSelection: (ComposerDocument?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PDFReaderSurface {
        let view = PDFReaderSurface()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displayBox = .cropBox
        view.autoScales = true
        view.pageOverlayViewProvider = context.coordinator
        view.document = document
        view.pageToRestore = document.page(at: pageNumber - 1)
        context.coordinator.observe(view)
        return view
    }

    func updateUIView(_ view: PDFReaderSurface, context: Context) {
        let coordinator = context.coordinator
        if coordinator.reader.pageNumber != pageNumber,
           let page = document.page(at: pageNumber - 1) {
            if view.pageToRestore != nil {
                view.pageToRestore = page
            } else if view.currentPage !== page {
                view.go(to: page)
            }
        }
        if coordinator.reader.match !== match, let match {
            view.setCurrentSelection(match, animate: false)
            view.go(to: match)
        }
        coordinator.reader = self
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency PDFPageOverlayViewProvider {
        var reader: PDFReadingView

        init(_ reader: PDFReadingView) { self.reader = reader }

        func observe(_ view: PDFView) {
            NotificationCenter.default.addObserver(self, selector: #selector(pageChanged),
                                                   name: .PDFViewPageChanged, object: view)
            NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged),
                                                   name: .PDFViewSelectionChanged, object: view)
        }

        @objc private func pageChanged(_ notification: Notification) {
            guard let view = notification.object as? PDFReaderSurface,
                  view.pageToRestore == nil, let page = view.currentPage else { return }
            Task { @MainActor [weak self, weak view] in
                guard let self, view?.currentPage === page else { return }
                reader.onPage(reader.document.index(for: page) + 1)
            }
        }

        @objc private func selectionChanged(_ notification: Notification) {
            guard let view = notification.object as? PDFView else { return }
            Task { @MainActor [weak self, weak view] in
                guard let self else { return }
                guard let selection = view?.currentSelection, let text = selection.string,
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      let first = selection.pages.first, let last = selection.pages.last else {
                    reader.onSelection(nil)
                    return
                }
                let start = reader.document.index(for: first) + 1
                let end = reader.document.index(for: last) + 1
                let range = start == end ? "page \(start)" : "pages \(start)–\(end)"
                let source = reader.item.projectPath ?? reader.item.name
                reader.onSelection(.selection(text, from: "\(source), \(range)"))
            }
        }

        func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
            let number = reader.document.index(for: page) + 1
            guard let drawing = try? reader.library.drawing(for: reader.item, page: number),
                  !drawing.strokes.isEmpty, let reference = page.pageRef,
                  let markup = try? MarkupPDFPage(reference) else { return nil }
            let overlay = UIImageView(image: drawing.image(from: markup.bounds, scale: min(2, 2000 / markup.longEdge)))
            overlay.contentMode = .scaleToFill
            overlay.isUserInteractionEnabled = false
            return overlay
        }
    }
}

final class PDFReaderSurface: PDFView {
    var pageToRestore: PDFPage?
    private var scheduledRestore = false

    override func layoutSubviews() {
        super.layoutSubviews()
        guard pageToRestore != nil, !scheduledRestore, window != nil, !bounds.isEmpty else { return }
        scheduledRestore = true
        DispatchQueue.main.async { [weak self] in
            guard let self, let page = pageToRestore else { return }
            pageToRestore = nil
            go(to: page)
        }
    }
}

struct PDFPagePicker: View {
    @Environment(\.dismiss) private var dismiss
    let document: PDFDocument
    let choose: (Int) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112))], spacing: 20) {
                    ForEach(1...document.pageCount, id: \.self) { number in
                        Button {
                            choose(number)
                        } label: {
                            VStack {
                                if let page = document.page(at: number - 1) {
                                    Image(uiImage: page.thumbnail(of: CGSize(width: 104, height: 140), for: .cropBox))
                                        .accessibilityHidden(true)
                                }
                                Text("Page \(number)")
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationTitle("Pages")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct PDFSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let document: PDFDocument
    let choose: (PDFSelection) -> Void
    @State private var query = ""
    @State private var searched = false
    @State private var matches: [PDFSelection] = []

    var body: some View {
        NavigationStack {
            List {
                TextField("Find in PDF", text: $query)
                    .submitLabel(.search)
                    .onSubmit(search)
                if searched && matches.isEmpty {
                    Text("No matches").foregroundStyle(.secondary)
                }
                ForEach(matches.indices, id: \.self) { index in
                    let match = matches[index]
                    if let page = match.pages.first {
                        Button {
                            choose(match)
                        } label: {
                            let context = match.copy() as? PDFSelection
                            Text(contextLabel(context ?? match, page: page))
                                .lineLimit(2)
                        }
                    }
                }
            }
            .navigationTitle("Find in PDF")
            .toolbar {
                Button("Done") { dismiss() }
                Button("Find", action: search).disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        matches = document.findString(text, withOptions: [.caseInsensitive])
        searched = true
    }

    private func contextLabel(_ selection: PDFSelection, page: PDFPage) -> String {
        selection.extendForLineBoundaries()
        return "Page \(document.index(for: page) + 1) · \(selection.string ?? "")"
    }
}
