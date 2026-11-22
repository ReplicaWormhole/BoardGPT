import SwiftUI
import WebKit

struct ChatTimeline: UIViewRepresentable {
    struct Snapshot: Encodable, Equatable {
        let messages: [BridgeMessage]
        let discussions: [BridgeDiscussion]
        let canDiscuss: Bool
        let source: BridgeAnchor?
        let focus: BridgeAnchor?
        let focusRequest: UUID
        let archivedMessage: BridgeMessage?
    }

    let snapshot: Snapshot
    let onDiscussion: (String) -> Void
    let onSelection: (BridgeSelection) -> Void
    let onSource: (BridgeAnchor) -> Void
    let onRefresh: () async -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "boardGPT")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.keyboardDismissMode = .interactive
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.refresh(_:)), for: .valueChanged)
        view.scrollView.refreshControl = refresh
        if let page = Bundle.main.url(forResource: "chat-timeline", withExtension: "html") {
            view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onDiscussion = onDiscussion
        context.coordinator.onSelection = onSelection
        context.coordinator.onSource = onSource
        context.coordinator.onRefresh = onRefresh
        context.coordinator.snapshot = snapshot
        context.coordinator.render(in: view)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "boardGPT")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var snapshot: Snapshot?
        var onDiscussion: ((String) -> Void)?
        var onSelection: ((BridgeSelection) -> Void)?
        var onSource: ((BridgeAnchor) -> Void)?
        var onRefresh: (() async -> Void)?
        private var ready = false
        private var rendered: Snapshot?

        @objc func refresh(_ control: UIRefreshControl) {
            Task {
                await onRefresh?()
                control.endRefreshing()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            rendered = nil
            render(in: webView)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async
            -> WKNavigationActionPolicy {
            navigationAction.request.url?.isFileURL == true ? .allow : .cancel
        }

        func render(in view: WKWebView) {
            guard ready, let snapshot, snapshot != rendered,
                  let data = try? JSONEncoder().encode(snapshot),
                  let payload = try? JSONSerialization.jsonObject(with: data) else { return }
            rendered = snapshot
            view.callAsyncJavaScript(
                "window.renderTimeline(snapshot)",
                arguments: ["snapshot": payload],
                in: nil,
                in: .page
            ) { result in
                if case .failure = result, self.rendered == snapshot { self.rendered = nil }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
                  let snapshot, snapshot.canDiscuss else { return }
            if body["viewSource"] as? Bool == true, let source = snapshot.source {
                onSource?(source)
            } else if let id = body["discussionId"] as? String, snapshot.discussions.contains(where: { $0.id == id }) {
                onDiscussion?(id)
            } else if let selection = body["selection"],
                      JSONSerialization.isValidJSONObject(selection),
                      let data = try? JSONSerialization.data(withJSONObject: selection),
                      let range = try? JSONDecoder().decode(BridgeSelection.self, from: data),
                      snapshot.messages.contains(where: { $0.id == range.messageId && $0.revisionId == range.revisionId }) {
                onSelection?(range)
            }
        }
    }
}
