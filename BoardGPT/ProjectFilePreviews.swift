import ImageIO
import SwiftUI
import WebKit

struct ProjectMarkdownPreview: UIViewRepresentable {
    let text: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        context.coordinator.text = text
        if let page = Bundle.main.url(forResource: "chat-timeline", withExtension: "html") {
            context.coordinator.page = page
            view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.text = text
        context.coordinator.render(view)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var page: URL?
        var text = ""
        private var renderedText: String?
        private var ready = false

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.request.url == page && action.targetFrame?.isMainFrame == true ? .allow : .cancel
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            render(view)
        }

        func render(_ view: WKWebView) {
            guard ready, renderedText != text else { return }
            renderedText = text
            view.callAsyncJavaScript("""
                document.querySelector("main").replaceChildren(window.BoardGPTRichText.renderRichText(source).root);
                """, arguments: ["source": text], in: nil, in: .page)
        }
    }
}

struct ProjectImagePreview: UIViewRepresentable {
    let image: UIImage

    static func decode(_ data: Data) throws -> UIImage {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let thumbnail = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let frame = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail) else {
            throw BridgeError.rejected(415, "This image format can’t be previewed.")
        }
        return UIImage(cgImage: frame)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        let content = context.coordinator.content
        content.image = image
        content.contentMode = .scaleAspectFit
        content.translatesAutoresizingMaskIntoConstraints = false
        content.isAccessibilityElement = true
        content.accessibilityTraits = .image
        content.accessibilityLabel = "Image preview"
        content.accessibilityHint = "Pinch to zoom."
        scroll.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 8
        scroll.delegate = context.coordinator
        return scroll
    }

    func updateUIView(_ view: UIScrollView, context: Context) {
        if context.coordinator.content.image !== image {
            view.setZoomScale(1, animated: false)
            context.coordinator.content.image = image
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let content = UIImageView()

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
    }
}

struct ProjectFileTransfer: Identifiable {
    let url: URL
    var id: URL { url }

    static func stage(_ data: Data, name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let safeName = (name as NSString).lastPathComponent
        guard !safeName.isEmpty, safeName != ".", safeName != "..", !safeName.contains("/") else {
            throw BridgeError.invalidResponse
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let url = directory.appendingPathComponent(safeName)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch {
            remove(url)
            throw error
        }
    }

    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

struct ProjectActivitySheet: UIViewControllerRepresentable {
    let file: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in ProjectFileTransfer.remove(file) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ProjectOpenIn: UIViewControllerRepresentable {
    @Binding var file: URL?
    let unavailable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        guard let file, context.coordinator.document == nil else { return }
        let document = UIDocumentInteractionController(url: file)
        let coordinator = context.coordinator
        coordinator.document = document
        document.delegate = coordinator
        Task { @MainActor in
            self.file = nil
            guard controller.view.window != nil,
                  document.presentOpenInMenu(from: controller.view.bounds, in: controller.view, animated: true) else {
                coordinator.finish(document)
                unavailable()
                return
            }
        }
    }

    final class Coordinator: NSObject, UIDocumentInteractionControllerDelegate {
        var document: UIDocumentInteractionController?
        private var sending = false

        func documentInteractionController(_ controller: UIDocumentInteractionController, willBeginSendingToApplication application: String?) {
            sending = true
        }

        func documentInteractionController(_ controller: UIDocumentInteractionController, didEndSendingToApplication application: String?) {
            finish(controller)
        }

        func documentInteractionControllerDidDismissOpenInMenu(_ controller: UIDocumentInteractionController) {
            if !sending { finish(controller) }
        }

        func finish(_ controller: UIDocumentInteractionController) {
            if let url = controller.url { ProjectFileTransfer.remove(url) }
            sending = false
            document = nil
        }
    }
}
